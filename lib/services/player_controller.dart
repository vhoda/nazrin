import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../data/history_repository.dart';
import '../data/playback_session_store.dart';
import '../data/server_repository.dart';
import '../models/playback_event.dart';
import '../models/track_item.dart';
import '../services/audio_extensions.dart';
import 'cover_art_service.dart';
import 'ftp_range_proxy.dart';
import 'media_uri_builder.dart';
import 'module_transcoder.dart';
import 'queue_prefetch_service.dart';

typedef PlayerErrorCallback = void Function(String message);

class PlayerController extends ChangeNotifier {
  PlayerController({
    ServerRepository? servers,
    HistoryRepository? history,
    FtpRangeProxy? proxy,
    QueuePrefetchService? prefetch,
    CoverArtService? covers,
    PlaybackSessionStore? sessions,
  })  : _servers = servers ?? ServerRepository(),
        _history = history ?? HistoryRepository(),
        _proxy = proxy ?? FtpRangeProxy(),
        _prefetch = prefetch ?? QueuePrefetchService(),
        _covers = covers ?? CoverArtService.instance,
        _sessions = sessions ?? PlaybackSessionStore() {
    _uriBuilder = MediaUriBuilder(_proxy);
  }

  final ServerRepository _servers;
  final HistoryRepository _history;
  final FtpRangeProxy _proxy;
  final QueuePrefetchService _prefetch;
  final CoverArtService _covers;
  final PlaybackSessionStore _sessions;
  late final MediaUriBuilder _uriBuilder;
  Timer? _sessionPersist;

  Player? _player;
  final List<StreamSubscription<dynamic>> _subs = [];
  PlayerErrorCallback? onUserError;
  int _playGeneration = 0;

  List<TrackItem> queue = [];
  int index = -1;
  bool playing = false;
  bool buffering = false;
  bool switchingTrack = false;
  bool shuffle = false;
  Loop loop = Loop.off;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Uint8List? coverBytes;
  Uint8List? previousCoverBytes;
  String? errorMessage;
  Map<String, String> metadata = {};
  String? fileFormat;
  double? audioBitrate;
  int? sampleRate;
  TrackItem? lastPlayed;

  double? _stableBitrate;
  Timer? _bitrateSettle;

  TrackItem? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;

  TrackItem? get footerTrack => current ?? lastPlayed;

  bool get showFooter => footerTrack != null;

  Future<void> initialize() async {
    if (_player != null) return;
    await _proxy.ensureStarted();
    unawaited(ModuleTranscoder.clearEphemeral());
    unawaited(ModuleTranscoder.ensureReady());
    _player = Player();
    _player!.setLogLevel(LogLevel.warn);
    await _player!.setMediaSession(const MediaSession());
    await _player!.setPrefetchPlaylist(true);
    await _player!.setCache(
      const CacheSettings(
        mode: Cache.yes,
        secs: Duration(seconds: 90),
        onDisk: true,
        pause: true,
        pauseWait: Duration(seconds: 1),
        pauseInitial: true,
      ),
    );
    await _player!.setDemuxer(
      const DemuxerSettings(
        maxBytes: 64 * 1024 * 1024,
        maxBackBytes: 16 * 1024 * 1024,
        readahead: Duration(seconds: 12),
      ),
    );

    // Force libopenmpt demuxer for tracker modules; fall back to ephemeral WAV.
    await _player!.registerHook(Hook.load, timeout: const Duration(seconds: 8));
    await _player!.registerHook(
      Hook.loadFail,
      timeout: const Duration(seconds: 60),
    );
    _subs.add(
      _player!.stream.hook.listen((event) async {
        try {
          if (event.hook == Hook.load) {
            await _onModuleLoadHook();
          } else if (event.hook == Hook.loadFail) {
            await _onModuleLoadFailHook();
          }
        } catch (_) {
          // continueHook must always run
        } finally {
          _player?.continueHook(event.id);
        }
      }),
    );

    _subs.addAll([
      _player!.stream.playWhenReady.listen((value) {
        playing = value;
        notifyListeners();
      }),
      _player!.stream.buffering.listen((value) {
        buffering = value;
        if (!value && switchingTrack && duration > Duration.zero) {
          switchingTrack = false;
        }
        notifyListeners();
      }),
      _player!.stream.position.listen((value) {
        position = value;
        _scheduleSessionPersist();
        notifyListeners();
      }),
      _player!.stream.duration.listen((value) {
        duration = value;
        if (switchingTrack && value > Duration.zero && !buffering) {
          switchingTrack = false;
        }
        notifyListeners();
      }),
      _player!.stream.loop.listen((value) {
        loop = value;
        notifyListeners();
      }),
      _player!.stream.shuffle.listen((value) {
        shuffle = value;
        notifyListeners();
      }),
      _player!.stream.metadata.listen((value) {
        metadata = Map<String, String>.from(value);
        notifyListeners();
      }),
      _player!.stream.coverArt.listen((art) {
        if (isCurrentModule) return;
        final bytes = art?.bytes;
        if (bytes != null && bytes.isNotEmpty) {
          _setCover(bytes);
        }
      }),
      _player!.stream.fileFormat.listen((value) {
        fileFormat = value.isEmpty ? null : value;
        notifyListeners();
      }),
      _player!.stream.audioBitrate.listen(_onBitrate),
      _player!.stream.audioSampleRate.listen((value) {
        sampleRate = value == 0 ? null : value;
        notifyListeners();
      }),
      _player!.stream.playlist.listen((playlist) {
        if (playlist.index != index &&
            playlist.index >= 0 &&
            playlist.index < queue.length) {
          _commitHistory();
          index = playlist.index;
          lastPlayed = queue[index];
          switchingTrack = true;
          unawaited(ModuleTranscoder.clearEphemeral());
          _beginCoverTransition(forTrack: queue[index]);
          metadata = {};
          fileFormat = null;
          _stableBitrate = null;
          audioBitrate = null;
          sampleRate = null;
          unawaited(_prefetchAround());
          unawaited(_loadFolderCover(queue[index]));
          notifyListeners();
        }
      }),
      _player!.stream.error.listen((error) {
        final text = error.toString();
        if (_isBenignNetworkNoise(text)) return;
        errorMessage = text;
        onUserError?.call(text);
        notifyListeners();
      }),
      _player!.stream.log.listen((entry) {
        final text = '${entry.prefix} ${entry.text}'.toLowerCase();
        if (_isBenignNetworkNoise(text)) return;
        if (entry.level == LogLevel.error || entry.level == LogLevel.fatal) {
          // Keep UI free of raw ffmpeg spam unless playback actually fails.
        }
      }),
    ]);
  }

  Future<void> _onModuleLoadHook() async {
    final player = _player;
    if (player == null) return;
    final filename = await player.getRawProperty('stream-open-filename');
    if (filename == null || filename.isEmpty) return;
    if (!isModuleFile(filename) && !filename.contains('nazrin_queue_cache')) {
      return;
    }
    // Prefer native libopenmpt demuxer for the original module file.
    if (isModuleFile(filename)) {
      await player.setRawProperty(
        'file-local-options/demuxer-lavf-format',
        'libopenmpt',
      );
      await player.setRawProperty(
        'file-local-options/demuxer-lavf-probescore',
        '1',
      );
    }
  }

  Future<void> _onModuleLoadFailHook() async {
    final player = _player;
    if (player == null) return;
    final filename = await player.getRawProperty('stream-open-filename');
    if (filename == null || filename.isEmpty) return;
    if (!isModuleFile(filename)) return;
    try {
      final source = File(
        filename.startsWith('file:')
            ? Uri.parse(filename).toFilePath()
            : filename,
      );
      if (!await source.exists()) return;
      final wav = await ModuleTranscoder.toEphemeralWav(source);
      await player.setRawProperty('stream-open-filename', wav.path);
    } catch (_) {
      // Surface via normal error stream if open still fails.
    }
  }

  void _onBitrate(double? value) {
    if (value == null || value <= 0) return;
    audioBitrate = value;
    // mpv reports bits/sec; show stable kbps.
    final kbps = value / 1000.0;
    final rounded = (kbps / 8).round() * 8.0;
    if (rounded <= 0) return;
    if (_stableBitrate == null) {
      _stableBitrate = rounded;
      notifyListeners();
      return;
    }
    if ((rounded - _stableBitrate!).abs() < 24) return;
    _bitrateSettle?.cancel();
    _bitrateSettle = Timer(const Duration(milliseconds: 900), () {
      if (_stableBitrate == rounded) return;
      _stableBitrate = rounded;
      notifyListeners();
    });
  }

  String get formatBadge {
    final ext = extensionOf((current ?? lastPlayed)?.path ?? '');
    if (ext.isNotEmpty) return '.$ext';
    final fmt = fileFormat?.trim();
    if (fmt == null || fmt.isEmpty) return '';
    return '.${fmt.split('/').last.toLowerCase()}';
  }

  void _beginCoverTransition({TrackItem? forTrack}) {
    final nextIsModule = forTrack != null && isModuleFile(forTrack.path);
    if (nextIsModule) {
      // Modules: no blurred previous cover — solid fallback + format pill.
      previousCoverBytes = null;
      coverBytes = null;
      return;
    }
    if (coverBytes != null && coverBytes!.isNotEmpty) {
      previousCoverBytes = coverBytes;
    }
    coverBytes = null;
  }

  void _setCover(Uint8List bytes) {
    if (isCurrentModule) return;
    coverBytes = bytes;
    notifyListeners();
  }

  Future<void> _loadFolderCover(TrackItem track, {bool force = false}) async {
    if (isModuleFile(track.path)) {
      coverBytes = null;
      previousCoverBytes = null;
      notifyListeners();
      return;
    }
    try {
      final bytes = force
          ? await _covers.coverForFolder(
              serverId: track.serverId,
              folderPath: parentRemotePath(track.path),
              share: track.share,
              force: true,
            )
          : await _covers.coverForTrack(track);
      if (bytes == null || bytes.isEmpty) return;
      if (current?.path != track.path && lastPlayed?.path != track.path) {
        return;
      }
      if (!force && coverBytes != null && coverBytes!.isNotEmpty) return;
      _setCover(bytes);
    } catch (_) {}
  }

  /// Re-fetch covers after returning to the app / reconnecting.
  Future<void> refreshCovers() async {
    _covers.invalidateMisses();
    final track = current ?? lastPlayed;
    if (track == null) return;
    await _loadFolderCover(track, force: true);
  }

  bool _isBenignNetworkNoise(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('smb2') &&
        (lower.contains('pollhup') ||
            lower.contains('connection failed') ||
            lower.contains('socket error') ||
            lower.contains('service'))) {
      return true;
    }
    if (lower.contains('logerror') && lower.contains('ffmpeg')) {
      return true;
    }
    return false;
  }

  Future<void> playTracks(List<TrackItem> tracks, {int startIndex = 0}) async {
    await initialize();
    if (tracks.isEmpty) return;
    final gen = ++_playGeneration;
    _commitHistory();
    queue = List.of(tracks);
    index = startIndex.clamp(0, queue.length - 1);
    lastPlayed = queue[index];
    switchingTrack = true;
    unawaited(ModuleTranscoder.clearEphemeral());
    _beginCoverTransition(forTrack: queue[index]);
    metadata = {};
    errorMessage = null;
    fileFormat = null;
    audioBitrate = null;
    _stableBitrate = null;
    sampleRate = null;
    buffering = true;
    // Footer / now-playing appear immediately, before network work.
    notifyListeners();
    unawaited(_loadFolderCover(queue[index]));

    try {
      final currentMedia = await _mediaFor(queue[index]);
      if (gen != _playGeneration) return;
      await _player!.open(currentMedia, play: true);
      if (gen != _playGeneration) return;
      switchingTrack = false;
      notifyListeners();
      unawaited(persistSession());

      unawaited(_fillPlaylistAround(gen));
      unawaited(_prefetchAround());
    } catch (error) {
      if (gen != _playGeneration) return;
      errorMessage = '$error';
      onUserError?.call('$error');
      buffering = false;
      switchingTrack = false;
      notifyListeners();
      rethrow;
    }
  }

  bool get isCurrentModule {
    final path = (current ?? lastPlayed)?.path;
    return path != null && isModuleFile(path);
  }

  Future<void> _fillPlaylistAround(int gen) async {
    try {
      for (var i = index + 1; i < queue.length; i++) {
        if (gen != _playGeneration) return;
        final media = await _mediaFor(queue[i]);
        if (gen != _playGeneration) return;
        await _player!.add(media);
      }
      for (var i = index - 1; i >= 0; i--) {
        if (gen != _playGeneration) return;
        final media = await _mediaFor(queue[i]);
        if (gen != _playGeneration) return;
        await _player!.insert(0, media);
      }
    } catch (_) {
      // Best-effort queue fill; current track already playing.
    }
  }

  Future<Media> _mediaFor(TrackItem track) async {
    final isModule = isModuleFile(track.path);
    Uri? uri = await _prefetch.localUriFor(track);

    // Modules must be local originals so playlist next/prev keeps working.
    // Never leave a remote .xm/.it/.s3m URL in the mpv playlist.
    if (isModule) {
      final local = await _prefetch.ensureLocal(track);
      uri = Uri.file(local.path);
    } else if (uri == null) {
      final server = await _servers.getServer(track.serverId);
      if (server == null) {
        throw StateError('server missing');
      }
      final password = await _servers.passwordFor(server.id);
      uri = await _uriBuilder.build(
        server: server,
        password: password,
        track: track,
      );
    }

    final extras = <String, Object?>{
      'title': track.title,
      'trackId': track.id,
      'path': track.path,
      'ext': extensionOf(track.path),
      if (track.artist?.trim().isNotEmpty == true) 'artist': track.artist!.trim(),
      if (track.album?.trim().isNotEmpty == true) 'album': track.album!.trim(),
    };

    return Media(
      uri.toString(),
      extras: extras,
      demuxerLavfOptions: isModule
          ? const {
              'probesize': '50M',
              'analyzeduration': '50M',
            }
          : null,
    );
  }

  Future<void> _prefetchAround() {
    return _prefetch.prefetchUpcoming(
      queue: queue,
      currentIndex: index,
      count: 2,
    );
  }

  Future<void> playPause() async {
    if (_player == null) return;
    if (playing) {
      await _player!.pause();
    } else {
      await _player!.play();
    }
  }

  Future<void> seek(Duration value) async {
    await _player?.seek(value);
  }

  Future<void> next() async {
    _commitHistory();
    switchingTrack = true;
    notifyListeners();
    await _player?.next(force: true);
  }

  Future<void> previous() async {
    if (position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    _commitHistory();
    switchingTrack = true;
    notifyListeners();
    await _player?.previous(force: true);
  }

  Future<void> toggleShuffle() async {
    await _player?.setShuffle(!shuffle);
  }

  Future<void> cycleLoop() async {
    final nextLoop = switch (loop) {
      Loop.off => Loop.playlist,
      Loop.playlist => Loop.file,
      Loop.file => Loop.off,
    };
    await _player?.setLoop(nextLoop);
  }

  Future<void> jumpTo(int newIndex) async {
    if (newIndex < 0 || newIndex >= queue.length) return;
    await playTracks(queue, startIndex: newIndex);
  }

  void restoreLastPlayed(TrackItem? track) {
    if (track == null || current != null) return;
    lastPlayed = track;
    notifyListeners();
  }

  Future<void> restoreSession({bool autoplay = true}) async {
    if (queue.isNotEmpty) return;
    final session = await _sessions.load();
    if (session == null || session.queue.isEmpty) return;
    final start = session.index.clamp(0, session.queue.length - 1);
    lastPlayed = session.queue[start];
    notifyListeners();
    try {
      await playTracks(session.queue, startIndex: start);
      final seekTo = Duration(milliseconds: session.positionMs);
      if (seekTo > const Duration(seconds: 2)) {
        await seek(seekTo);
      }
      if (!autoplay || !session.wasPlaying) {
        await _player?.pause();
      }
      unawaited(refreshCovers());
    } catch (error) {
      errorMessage = '$error';
      onUserError?.call('$error');
      notifyListeners();
    }
  }

  void _scheduleSessionPersist() {
    _sessionPersist?.cancel();
    _sessionPersist = Timer(const Duration(seconds: 2), () {
      unawaited(persistSession());
    });
  }

  Future<void> persistSession() async {
    if (queue.isEmpty || index < 0) return;
    await _sessions.save(
      PlaybackSession(
        queue: queue,
        index: index,
        positionMs: position.inMilliseconds,
        wasPlaying: playing,
      ),
    );
  }

  String _meta(String key) {
    for (final entry in metadata.entries) {
      if (entry.key.toLowerCase() == key.toLowerCase()) {
        final value = entry.value.trim();
        if (value.isNotEmpty) return value;
      }
    }
    return '';
  }

  String get displayTitle {
    final track = current ?? lastPlayed;
    if (isCurrentModule) {
      return track?.title.isNotEmpty == true
          ? track!.title
          : titleFromFileName(track?.path ?? '');
    }
    final meta = _meta('title');
    if (meta.isNotEmpty && meta != track?.path) return meta;
    final mediaTitle = _meta('media-title');
    if (mediaTitle.isNotEmpty && mediaTitle != track?.path) return mediaTitle;
    return track?.title ?? '';
  }

  String get displayArtist {
    final track = current ?? lastPlayed;
    if (isCurrentModule) {
      return displayFileName;
    }
    for (final key in ['artist', 'album_artist', 'albumartist', 'composer']) {
      final value = _meta(key);
      if (value.isNotEmpty) return value;
    }
    final fromTrack = track?.artist?.trim();
    if (fromTrack != null && fromTrack.isNotEmpty) return fromTrack;
    final path = track?.path;
    if (path != null) {
      final parsed = parseTrackName(fileNameOf(path));
      if (parsed.artist != null && parsed.artist!.isNotEmpty) {
        return parsed.artist!;
      }
    }
    return '';
  }

  String get displayAlbum {
    if (isCurrentModule) return '';
    final track = current ?? lastPlayed;
    final meta = _meta('album');
    if (meta.isNotEmpty) return meta;
    final fromTrack = track?.album?.trim();
    if (fromTrack != null && fromTrack.isNotEmpty) return fromTrack;
    return '';
  }

  String get displayFormat {
    final ext = extensionOf((current ?? lastPlayed)?.path ?? '');
    return fileFormat?.toUpperCase() ??
        (ext.isEmpty ? '' : ext.toUpperCase());
  }

  /// Stable tech line (no bitrate flicker). Bitrate is separate.
  String get displayDetails {
    final parts = <String>[];
    if (displayFormat.isNotEmpty) parts.add(displayFormat);
    if (sampleRate != null) {
      final khz = sampleRate! >= 1000
          ? '${(sampleRate! / 1000).toStringAsFixed(sampleRate! % 1000 == 0 ? 0 : 1)} kHz'
          : '$sampleRate Hz';
      parts.add(khz);
    }
    if (_stableBitrate != null && _stableBitrate! > 0) {
      parts.add('${_stableBitrate!.round()} kbps');
    }
    return parts.join(' · ');
  }

  String get displayFileName {
    final path = (current ?? lastPlayed)?.path;
    if (path == null || path.isEmpty) return '';
    return fileNameOf(path);
  }

  Duration _listened = Duration.zero;
  Duration _lastPosition = Duration.zero;

  void _commitHistory() {
    final track = current;
    if (track == null) return;
    if (position > _lastPosition) {
      _listened += position - _lastPosition;
    }
    _lastPosition = Duration.zero;
    final listenedMs = _listened.inMilliseconds;
    _listened = Duration.zero;
    if (listenedMs < 5000) return;
    unawaited(
      _history.record(
        PlaybackEvent(
          serverId: track.serverId,
          trackPath: track.path,
          title: displayTitle.isEmpty ? track.title : displayTitle,
          artist: displayArtist.isEmpty ? track.artist : displayArtist,
          album: displayAlbum.isEmpty ? track.album : displayAlbum,
          listenedMs: listenedMs,
          playedAt: DateTime.now(),
        ),
      ),
    );
  }

  @override
  void notifyListeners() {
    if (current != null) {
      _lastPosition = position;
      lastPlayed = current;
    }
    super.notifyListeners();
  }

  @override
  void dispose() {
    _bitrateSettle?.cancel();
    _sessionPersist?.cancel();
    unawaited(persistSession());
    unawaited(ModuleTranscoder.clearEphemeral());
    _commitHistory();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    unawaited(_player?.dispose() ?? Future.value());
    unawaited(_proxy.dispose());
    unawaited(_prefetch.clear());
    super.dispose();
  }
}
