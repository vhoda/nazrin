import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../data/history_repository.dart';
import '../data/playback_session_store.dart';
import '../data/server_repository.dart';
import '../models/playback_event.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/audio_extensions.dart';
import 'cover_art_service.dart';
import 'ftp_range_proxy.dart';
import 'local_browser_service.dart';
import 'media_uri_builder.dart';
import 'module_live_engine.dart';
import 'module_probe.dart';
import 'module_settings.dart';
import 'module_transcoder.dart';
import 'openmpt/openmpt_bindings.dart';
import 'openmpt/openmpt_player.dart';
import 'queue_prefetch_service.dart';

typedef PlayerErrorCallback = void Function(String message);

enum CoverVisualMode { artwork, oscilloscope }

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
  Timer? _openmptUiTick;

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
  CoverVisualMode coverVisualMode = CoverVisualMode.artwork;
  int _navToken = 0;
  ModuleLiveSession? _liveModule;
  OpenmptEngine? _openmpt;
  bool _advancingLive = false;
  bool _liveSeeking = false;
  Duration? _moduleDuration;
  int moduleChannelCount = 2;
  VoidCallback? _moduleSettingsListener;
  /// Coalesce rapid next/prev (SMB) onto the latest index.
  int? _pendingSkipIndex;
  bool _skipFlight = false;

  TrackItem? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;

  bool get isLiveModule => _liveModule != null || _openmpt != null;

  Stream<PcmFrame>? get pcmStream => _player?.stream.pcm;

  Stream<ModuleChannelScopes>? get moduleChannelScopes =>
      _openmpt?.channelScopes;

  ModuleChannelScopes? get latestModuleScopes => _openmpt?.latestScopes;

  List<bool> get moduleMutedChannels =>
      _openmpt?.mutedChannels ?? const <bool>[];

  bool get moduleMuteSupported => _openmpt?.supportsMute ?? false;

  void toggleModuleChannelMute(int channel) {
    final eng = _openmpt;
    if (eng == null) return;
    eng.toggleMute(channel);
    notifyListeners();
  }

  void setCoverVisualMode(CoverVisualMode mode) {
    if (coverVisualMode == mode) return;
    coverVisualMode = mode;
    notifyListeners();
  }

  Future<void> clearCaches() async {
    await _prefetch.clear();
    await ModuleTranscoder.clearAll();
    await _covers.clearAll();
  }

  Future<void> stopAndClearQueue() async {
    _navToken++;
    _playGeneration++;
    _commitHistory();
    await _stopLiveModule();
    try {
      await _player?.stop();
    } catch (_) {}
    queue = [];
    index = -1;
    playing = false;
    buffering = false;
    switchingTrack = false;
    position = Duration.zero;
    duration = Duration.zero;
    metadata = {};
    fileFormat = null;
    audioBitrate = null;
    _stableBitrate = null;
    sampleRate = null;
    _moduleDuration = null;
    moduleChannelCount = 2;
    _liveSeeking = false;
    coverBytes = null;
    previousCoverBytes = null;
    await _sessions.clear();
    notifyListeners();
  }

  Future<void> _stopLiveModule({bool abort = true}) async {
    _stopOpenmptUiTick();
    final live = _liveModule;
    final openmpt = _openmpt;
    _liveModule = null;
    _openmpt = null;
    if (live != null) {
      try {
        await live.stop(abortPlayback: abort);
      } catch (_) {}
    }
    if (openmpt != null) {
      try {
        await openmpt.stop(abortPlayback: abort);
      } catch (_) {}
    }
  }

  void _startOpenmptUiTick() {
    _openmptUiTick?.cancel();
    _openmptUiTick = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final eng = _openmpt;
      if (eng == null || _liveSeeking) return;
      final next = eng.position;
      if (next != position) {
        position = next;
        _scheduleSessionPersist();
        notifyListeners();
      }
    });
  }

  void _stopOpenmptUiTick() {
    _openmptUiTick?.cancel();
    _openmptUiTick = null;
  }

  TrackItem? get footerTrack => current ?? lastPlayed;

  bool get showFooter => footerTrack != null;

  Future<void> initialize() async {
    if (_player != null) return;
    await _proxy.ensureStarted();
    unawaited(ModuleTranscoder.ensureReady());
    await ModuleSettings.instance.ensureLoaded();
    _moduleSettingsListener ??= () {
      final eng = _openmpt;
      if (eng == null) return;
      eng.setInterpolation(ModuleSettings.instance.interpolation);
    };
    ModuleSettings.instance.addListener(_moduleSettingsListener!);
    _player = Player();
    _player!.setLogLevel(LogLevel.warn);
    // App-owned queue: next/prev from lock screen / Control Center must
    // hit our handlers (PCM modules are a single mpv playlist entry).
    await _player!.setMediaSession(
      const MediaSession(autoApplyPlaylistNavigation: false),
    );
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
        if (_liveSeeking) return;
        final live = _liveModule;
        final openmpt = _openmpt;
        if (openmpt != null) {
          // Prefer libopenmpt playhead so Loop.file + restart-position
          // wrap the scrubber correctly (mpv PCM time only grows).
          position = openmpt.position;
        } else if (live != null) {
          final offset = live.seekOffset;
          final raw = offset + value;
          final cap = _moduleDuration;
          if (cap != null &&
              cap > Duration.zero &&
              live.songLoop &&
              raw > cap) {
            position = Duration(
              milliseconds: raw.inMilliseconds % cap.inMilliseconds,
            );
          } else {
            position = raw;
          }
        } else {
          position = value;
        }
        _scheduleSessionPersist();
        notifyListeners();
      }),
      _player!.stream.mediaSessionCommands.listen((cmd) {
        switch (cmd) {
          case MediaSessionCommandNext():
            unawaited(next());
          case MediaSessionCommandPrevious():
            unawaited(previous());
          default:
            break;
        }
      }),
      _player!.stream.duration.listen((value) {
        if (_liveModule != null || _openmpt != null) {
          final probed = _moduleDuration ?? _openmpt?.duration;
          if (probed != null && probed > Duration.zero) {
            duration = probed;
          } else if (value > duration) {
            final offset =
                _openmpt?.seekOffset ?? _liveModule?.seekOffset ?? Duration.zero;
            duration = offset + value;
          }
        } else {
          duration = value;
        }
        if (switchingTrack && duration > Duration.zero && !buffering) {
          switchingTrack = false;
        }
        notifyListeners();
      }),
      _player!.stream.completed.listen((done) {
        if (!done || _advancingLive) return;
        if (_openmpt != null) {
          if (_openmpt!.songLoop) return;
          unawaited(_onLiveModuleCompleted());
          return;
        }
        if (_liveModule == null) return;
        if (_liveModule!.songLoop) return;
        unawaited(_onLiveModuleCompleted());
      }),
      _player!.stream.loop.listen((value) {
        if (loop != value) {
          loop = value;
          final live = _liveModule;
          if (live != null) {
            live.songLoop = value == Loop.file;
          }
          final openmpt = _openmpt;
          if (openmpt != null) {
            openmpt.songLoop = value == Loop.file;
          }
          notifyListeners();
        }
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
        _onPlaylistChanged(playlist);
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

  void _beginCoverTransition({TrackItem? forTrack, TrackItem? fromTrack}) {
    final nextIsModule =
        forTrack != null && needsWavTranscode(forTrack.path);
    if (nextIsModule) {
      // Modules: no blurred previous cover — solid fallback + format pill.
      previousCoverBytes = null;
      coverBytes = null;
      return;
    }
    // Always blur the outgoing cover so a same-folder advance still feels like
    // a track change (instead of looking stuck on the previous song).
    if (coverBytes != null && coverBytes!.isNotEmpty) {
      previousCoverBytes = coverBytes;
    }
    coverBytes = null;
  }

  void _setCover(Uint8List bytes) {
    if (isCurrentModule) return;
    coverBytes = bytes;
    notifyListeners();
    unawaited(_pushMediaSession());
    // Keep previous art under the new cover briefly so the blur→clear
    // transition is visible (same-folder advances used to look stuck).
    final keep = previousCoverBytes;
    if (keep == null || keep.isEmpty) return;
    Timer(const Duration(milliseconds: 520), () {
      if (identical(previousCoverBytes, keep) ||
          (previousCoverBytes != null &&
              previousCoverBytes!.length == keep.length)) {
        previousCoverBytes = null;
        notifyListeners();
      }
    });
  }

  Future<void> _loadFolderCover(TrackItem track, {bool force = false}) async {
    if (needsWavTranscode(track.path)) {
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
      if (bytes == null || bytes.isEmpty) {
        if (current?.path == track.path || lastPlayed?.path == track.path) {
          previousCoverBytes = null;
          notifyListeners();
        }
        return;
      }
      if (current?.path != track.path && lastPlayed?.path != track.path) {
        return;
      }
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

  Future<void> playTracks(
    List<TrackItem> tracks, {
    int startIndex = 0,
    bool play = true,
  }) async {
    await initialize();
    if (tracks.isEmpty) return;
    final gen = ++_playGeneration;
    _commitHistory();
    final fromTrack = current;
    queue = List.of(tracks);
    index = startIndex.clamp(0, queue.length - 1);
    lastPlayed = queue[index];
    switchingTrack = true;
    _beginCoverTransition(forTrack: queue[index], fromTrack: fromTrack);
    metadata = {};
    errorMessage = null;
    fileFormat = null;
    audioBitrate = null;
    _stableBitrate = null;
    sampleRate = null;
    _moduleDuration = null;
    moduleChannelCount = 2;
    _liveSeeking = false;
    position = Duration.zero;
    duration = Duration.zero;
    buffering = true;
    // Footer / now-playing appear immediately, before network work.
    notifyListeners();
    unawaited(_loadFolderCover(queue[index]));

    try {
      await _stopLiveModule();
      if (_skipSuperseded(startIndex, gen)) return;

      final track = queue[index];
      if (needsWavTranscode(track.path)) {
        // Live OpenMPT/GME → PCM into mpv (no WAV bake).
        await _playLiveModule(
          track,
          play: play,
          startAt: Duration.zero,
          gen: gen,
        );
      } else {
        final currentMedia = await _mediaFor(track);
        if (_skipSuperseded(startIndex, gen)) return;
        await _player!.open(currentMedia, play: play);
        if (_skipSuperseded(startIndex, gen)) return;
        unawaited(_ensurePlaylistAhead(gen));
      }

      if (_skipSuperseded(startIndex, gen)) return;
      switchingTrack = false;
      buffering = false;
      notifyListeners();
      unawaited(_pushMediaSession());
      unawaited(persistSession());
      unawaited(_prefetchAround());
    } catch (error) {
      if (gen != _playGeneration) return;
      final text = _friendlyError(error);
      errorMessage = text;
      onUserError?.call(text);
      buffering = false;
      switchingTrack = false;
      notifyListeners();
      rethrow;
    }
  }

  /// Lock screen / Control Center: title + artist/filename + duration + skips.
  Future<void> _pushMediaSession() async {
    final p = _player;
    if (p == null) return;
    final title = displayTitle;
    if (title.isEmpty) return;
    final artist = displayArtist.trim().isNotEmpty
        ? displayArtist.trim()
        : displayFileName;
    final album = displayAlbum.trim().isNotEmpty
        ? displayAlbum.trim()
        : (isCurrentModule ? displayFileName : null);
    final dur = duration > Duration.zero
        ? duration
        : (_moduleDuration != null && _moduleDuration! > Duration.zero
            ? _moduleDuration
            : null);
    final art = coverBytes;
    try {
      await p.setMediaSession(
        MediaSession(
          title: title,
          artist: artist.isEmpty ? null : artist,
          album: album,
          duration: dur,
          artwork: (art != null && art.isNotEmpty && !isCurrentModule)
              ? MediaSessionArtwork.custom(
                  CoverArt(bytes: art, mimeType: 'image/jpeg'),
                )
              : MediaSessionArtwork.embedded,
          autoApplyPlaylistNavigation: false,
        ),
      );
    } catch (_) {}
  }

  Future<void> _playLiveModule(
    TrackItem track, {
    required bool play,
    required Duration startAt,
    required int gen,
  }) async {
    final local = await _prefetch.ensureLocal(track);
    if (gen != _playGeneration) return;
    final tags = await ModuleTranscoder.probeTags(local);
    _applyModuleTags(track, tags);
    if (gen != _playGeneration) return;

    final probe = await ModuleProbe.probe(local);
    if (gen != _playGeneration) return;
    moduleChannelCount = probe.channelCount;
    // Probe duration is a fallback only; OpenMPT overwrites with its clock.
    if (probe.duration > Duration.zero &&
        !(isModuleFile(track.path) && !isChipFile(track.path))) {
      _moduleDuration = probe.duration;
      duration = probe.duration;
    }

    final qi = queue.indexWhere((t) => t.id == track.id || t.path == track.path);
    final resolved = qi >= 0 ? queue[qi] : track;
    final title = resolved.title.trim().isNotEmpty
        ? resolved.title.trim()
        : titleFromFileName(resolved.path);
    final extras = <String, Object?>{
      'title': title,
      'trackId': resolved.id,
      'path': resolved.path,
      'ext': extensionOf(resolved.path),
      'liveModule': true,
      if (resolved.artist?.trim().isNotEmpty == true)
        'artist': resolved.artist!.trim(),
      if (resolved.album?.trim().isNotEmpty == true)
        'album': resolved.album!.trim(),
    };

    await ModuleSettings.instance.ensureLoaded();
    sampleRate = ModuleSettings.instance.sampleRate;
    _stableBitrate = null;
    audioBitrate = null;
    fileFormat = extensionOf(resolved.path).toUpperCase();

    final cappedStart = () {
      var t = startAt < Duration.zero ? Duration.zero : startAt;
      final cap = _moduleDuration;
      if (cap != null && cap > Duration.zero && t >= cap) {
        t = cap - const Duration(milliseconds: 200);
        if (t < Duration.zero) t = Duration.zero;
      }
      return t;
    }();

    try {
      // Tracker modules MUST use native OpenMPT (scopes / mute / interp /
      // restart-position). Never the FFmpeg stereo-mix path.
      if (isModuleFile(local.path) && !isChipFile(local.path)) {
        final eng = await OpenmptEngine.tryStart(
          player: _player!,
          moduleFile: local,
          extras: extras,
          play: play,
          startAt: cappedStart,
          songLoop: loop == Loop.file,
        );
        if (eng == null) {
          final detail = OpenmptBindings.loadError?.trim();
          throw StateError(
            'OpenMPT nativo no disponible'
            '${detail == null || detail.isEmpty ? '' : ': $detail'}. '
            'Reinstala el IPA de la Action más reciente.',
          );
        }
        _openmpt = eng;
        moduleChannelCount = eng.channelCount;
        // Scrubber must use OpenMPT's own duration clock (probe/FFmpeg
        // length often disagrees → thumb looks "stuck" mid-track).
        if (eng.duration > Duration.zero) {
          _moduleDuration = eng.duration;
          duration = eng.duration;
        }
        position = eng.position;
        if (gen != _playGeneration) {
          await _stopLiveModule();
          return;
        }
        _startOpenmptUiTick();
        unawaited(_pushMediaSession());
        return;
      }

      // Chip/GME still uses the FFmpeg live PCM bridge.
      _liveModule = await ModuleLiveEngine.start(
        player: _player!,
        moduleFile: local,
        extras: extras,
        play: play,
        startAt: cappedStart,
        songLoop: loop == Loop.file,
      );
      if (gen != _playGeneration) {
        await _stopLiveModule();
      }
    } catch (error) {
      if (gen != _playGeneration) return;
      // Chip-only WAV bake fallback. Modules must not silently degrade.
      if (isModuleFile(local.path) && !isChipFile(local.path)) {
        rethrow;
      }
      final wav = await ModuleTranscoder.toWav(local);
      if (gen != _playGeneration) return;
      await _player!.open(
        Media(Uri.file(wav.path).toString(), extras: extras),
        play: play,
      );
    }
  }

  Future<void> _onLiveModuleCompleted() async {
    if (_advancingLive || (_liveModule == null && _openmpt == null)) return;
    _advancingLive = true;
    try {
      if (loop == Loop.file) {
        final track = current;
        if (track == null) return;
        await playTracks(queue, startIndex: index, play: true);
        return;
      }
      if (index + 1 < queue.length) {
        await next();
      }
    } finally {
      _advancingLive = false;
    }
  }

  bool get isCurrentModule {
    final path = (current ?? lastPlayed)?.path;
    // Modules + chip (vgz/vgm/…) share the WAV-transcode + pill UI path.
    return path != null && needsWavTranscode(path);
  }

  /// Resolve our queue index from Media.extras — never trust mpv playlist
  /// indices (they drift when entries are inserted/appended).
  int? _queueIndexForMedia(Media? media) {
    if (media == null) return null;
    final extras = media.extras;
    final trackId = extras?['trackId']?.toString();
    if (trackId != null && trackId.isNotEmpty) {
      final byId = queue.indexWhere((t) => t.id == trackId);
      if (byId >= 0) return byId;
    }
    final path = extras?['path']?.toString();
    if (path != null && path.isNotEmpty) {
      final byPath = queue.indexWhere((t) => t.path == path);
      if (byPath >= 0) return byPath;
    }
    return null;
  }

  void _onPlaylistChanged(Playlist playlist) {
    final newIndex = _queueIndexForMedia(playlist.current);
    if (newIndex != null && newIndex != index) {
      _commitHistory();
      final fromTrack = current;
      index = newIndex;
      lastPlayed = queue[index];
      switchingTrack = true;
      _beginCoverTransition(forTrack: queue[index], fromTrack: fromTrack);
      metadata = {};
      fileFormat = null;
      _stableBitrate = null;
      audioBitrate = null;
      sampleRate = null;
      position = Duration.zero;
      unawaited(_prefetchAround());
      unawaited(_loadFolderCover(queue[index]));
      notifyListeners();
    }
    // Keep a few tracks ahead in mpv so next/auto-advance never hits a dead end.
    unawaited(_ensurePlaylistAhead(_playGeneration));
  }

  Future<void> _ensurePlaylistAhead(int gen) async {
    if (_player == null || queue.isEmpty || index < 0) return;
    // Live module PCM cannot be prefetched into the mpv playlist.
    if (isLiveModule || needsWavTranscode(queue[index].path)) return;
    try {
      final loadedPaths = <String>{};
      final items = _player!.state.playback.playlist.items;
      for (final media in items) {
        final path = media.extras?['path']?.toString();
        if (path != null && path.isNotEmpty) loadedPaths.add(path);
      }

      // Never insert(0): that shifts mpv indices and desyncs titles.
      for (var step = 1; step <= 4; step++) {
        if (gen != _playGeneration) return;
        final next = index + step;
        if (next >= queue.length) break;
        final track = queue[next];
        if (loadedPaths.contains(track.path)) continue;
        // Kick download without waiting so add() can use stream URL now.
        unawaited(() async {
          try {
            await _prefetch.ensureLocal(track);
          } catch (_) {}
        }());
        final media = await _mediaFor(track);
        if (gen != _playGeneration) return;
        await _player!.add(media);
        loadedPaths.add(track.path);
      }
    } catch (error) {
      // Current track already playing; surface module/decode failures once.
      final text = _friendlyError(error);
      if (text.toLowerCase().contains('decodificar') ||
          text.toLowerCase().contains('módulo') ||
          text.toLowerCase().contains('module')) {
        onUserError?.call(text);
      }
    }
  }

  void _applyModuleTags(TrackItem track, ModuleTags tags) {
    final qi = queue.indexWhere(
      (t) => t.id == track.id || t.path == track.path,
    );
    if (qi < 0) return;
    final current = queue[qi];
    final nextTitle = tags.title?.trim();
    final nextArtist = tags.artist?.trim();
    final nextAlbum = tags.album?.trim();
    final updated = current.copyWith(
      title: (nextTitle != null && nextTitle.isNotEmpty)
          ? nextTitle
          : current.title,
      artist: (nextArtist != null && nextArtist.isNotEmpty)
          ? nextArtist
          : current.artist,
      album: (nextAlbum != null && nextAlbum.isNotEmpty)
          ? nextAlbum
          : current.album,
    );
    if (identical(updated, current) ||
        (updated.title == current.title &&
            updated.artist == current.artist &&
            updated.album == current.album)) {
      return;
    }
    queue[qi] = updated;
    if (index == qi) lastPlayed = updated;
    notifyListeners();
    unawaited(_pushMediaSession());
  }

  Future<Media> _mediaFor(TrackItem track) async {
    late final Uri uri;
    var resolved = track;

    // Modules/chip play via ModuleLiveEngine (PCM), not this path.
    if (track.protocol == ServerProtocol.local ||
        isContentUri(track.path)) {
      final local = await _prefetch.ensureLocal(track);
      uri = Uri.file(local.path);
    } else {
      final cached = await _prefetch.localUriFor(track);
      if (cached != null) {
        uri = cached;
      } else {
        final server = await _servers.getServer(track.serverId);
        if (server == null) {
          throw StateError('server missing');
        }
        if (server.isLocal) {
          final local = await _prefetch.ensureLocal(track);
          uri = Uri.file(local.path);
        } else {
          final password = await _servers.passwordFor(server.id);
          uri = await _uriBuilder.build(
            server: server,
            password: password,
            track: track,
          );
        }
      }
    }

    final title = resolved.title.trim().isNotEmpty
        ? resolved.title.trim()
        : titleFromFileName(resolved.path);
    final extras = <String, Object?>{
      'title': title,
      'trackId': resolved.id,
      'path': resolved.path,
      'ext': extensionOf(resolved.path),
      if (resolved.artist?.trim().isNotEmpty == true)
        'artist': resolved.artist!.trim(),
      if (resolved.album?.trim().isNotEmpty == true)
        'album': resolved.album!.trim(),
    };

    return Media(uri.toString(), extras: extras);
  }

  Future<void> _prefetchAround() {
    return _prefetch.prefetchUpcoming(
      queue: queue,
      currentIndex: index,
      // More ahead on network so rapid next has local files ready.
      count: 4,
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
    final track = current;
    // Modules / chip: rebuild at target — live setPosition alone left the
    // scrubber dead (PCM + UI clock out of sync).
    if (track != null &&
        needsWavTranscode(track.path) &&
        (_openmpt != null || _liveModule != null)) {
      if (_liveSeeking) return;
      var target = value < Duration.zero ? Duration.zero : value;
      final cap = _moduleDuration ?? duration;
      if (cap > Duration.zero) {
        final maxSeek = cap - const Duration(milliseconds: 120);
        if (target > maxSeek) {
          target = maxSeek < Duration.zero ? Duration.zero : maxSeek;
        }
      }
      final gen = _playGeneration;
      final wasPlaying = playing;
      _liveSeeking = true;
      switchingTrack = true;
      buffering = true;
      position = target;
      notifyListeners();
      await _stopLiveModule();
      if (gen != _playGeneration) {
        _liveSeeking = false;
        switchingTrack = false;
        buffering = false;
        return;
      }
      try {
        await _playLiveModule(
          track,
          play: wasPlaying,
          startAt: target,
          gen: gen,
        );
        if (gen != _playGeneration) {
          _liveSeeking = false;
          return;
        }
        position = target;
        switchingTrack = false;
        buffering = false;
        _liveSeeking = false;
        notifyListeners();
      } catch (error) {
        final text = _friendlyError(error);
        errorMessage = text;
        onUserError?.call(text);
        switchingTrack = false;
        buffering = false;
        _liveSeeking = false;
        notifyListeners();
      }
      return;
    }
    await _player?.seek(value);
  }

  bool _needsHardSkip(int from, int to) {
    if (from < 0 || to < 0 || from >= queue.length || to >= queue.length) {
      return true;
    }
    if (needsWavTranscode(queue[from].path) ||
        needsWavTranscode(queue[to].path)) {
      return true;
    }
    // SMB/FTP: mpv playlist next often stalls; hard open + skip coalesce.
    final proto = queue[to].protocol;
    return proto == ServerProtocol.smb || proto == ServerProtocol.ftp;
  }

  bool _skipSuperseded(int startIndex, int gen) {
    if (gen != _playGeneration) return true;
    final pending = _pendingSkipIndex;
    return pending != null && pending != startIndex;
  }

  Future<void> _skipTo(int target) async {
    if (queue.isEmpty || target < 0 || target >= queue.length) return;
    _pendingSkipIndex = target;
    index = target;
    lastPlayed = queue[target];
    switchingTrack = true;
    notifyListeners();
    if (_skipFlight) return;
    _skipFlight = true;
    _navToken++;
    try {
      while (_pendingSkipIndex != null) {
        final go = _pendingSkipIndex!;
        _pendingSkipIndex = null;
        _commitHistory();
        await playTracks(queue, startIndex: go);
      }
    } finally {
      _skipFlight = false;
    }
  }

  Future<void> next() async {
    if (queue.isEmpty || index < 0) return;
    final base = _pendingSkipIndex ?? index;
    final target = base + 1;
    if (target >= queue.length) {
      switchingTrack = false;
      notifyListeners();
      return;
    }
    if (_needsHardSkip(index, target)) {
      await _skipTo(target);
      return;
    }
    final token = ++_navToken;
    _commitHistory();
    switchingTrack = true;
    notifyListeners();
    final moved = await _player?.next(force: true) ?? false;
    if (token != _navToken) return;
    if (!moved) {
      await _skipTo(target);
    } else {
      unawaited(_ensurePlaylistAhead(_playGeneration));
      unawaited(_prefetchAround());
    }
  }

  Future<void> previous() async {
    if (queue.isEmpty || index < 0) return;
    final base = _pendingSkipIndex ?? index;
    final target = base - 1;
    if (target < 0) {
      if (position > const Duration(seconds: 2)) {
        await seek(Duration.zero);
      }
      switchingTrack = false;
      notifyListeners();
      return;
    }
    if (_needsHardSkip(index, target)) {
      await _skipTo(target);
      return;
    }
    final token = ++_navToken;
    _commitHistory();
    switchingTrack = true;
    notifyListeners();
    final moved = await _player?.previous(force: true) ?? false;
    if (token != _navToken) return;
    if (!moved) {
      await _skipTo(target);
    }
  }

  Future<void> playHistoryEvent(PlaybackEvent event) async {
    final server = await _servers.getServer(event.serverId);
    if (server == null) {
      throw StateError('server missing');
    }
    final track = TrackItem(
      id: '${event.serverId}:${event.trackPath}',
      serverId: event.serverId,
      protocol: server.protocol,
      title: event.title,
      path: event.trackPath,
      artist: event.artist,
      album: event.album,
      share: server.share,
    );
    await playTracks([track], startIndex: 0);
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
    // Apply to tracker engines immediately — mpv's loop stream can lag
    // (or not fire) while a PCM source is open.
    loop = nextLoop;
    final openmpt = _openmpt;
    if (openmpt != null) {
      openmpt.songLoop = nextLoop == Loop.file;
    }
    final live = _liveModule;
    if (live != null) {
      live.songLoop = nextLoop == Loop.file;
    }
    notifyListeners();
    await _player?.setLoop(nextLoop);
    unawaited(_pushMediaSession());
  }

  Future<void> jumpTo(int newIndex) async {
    if (newIndex < 0 || newIndex >= queue.length) return;
    _navToken++;
    await playTracks(queue, startIndex: newIndex);
  }

  void restoreLastPlayed(TrackItem? track) {
    if (track == null || current != null) return;
    lastPlayed = track;
    notifyListeners();
  }

  /// Restores queue + position. Never auto-starts audio unless [autoplay] is
  /// explicitly true (cold start must stay silent).
  Future<void> restoreSession({bool autoplay = false}) async {
    if (queue.isNotEmpty) return;
    final session = await _sessions.load();
    if (session == null || session.queue.isEmpty) return;
    final start = session.index.clamp(0, session.queue.length - 1);
    lastPlayed = session.queue[start];
    notifyListeners();
    try {
      await playTracks(
        session.queue,
        startIndex: start,
        play: autoplay && session.wasPlaying,
      );
      final seekTo = Duration(milliseconds: session.positionMs);
      if (seekTo > const Duration(seconds: 2)) {
        await seek(seekTo);
      }
      if (!autoplay || !session.wasPlaying) {
        await _player?.pause();
      }
      unawaited(refreshCovers());
    } catch (error) {
      final text = _friendlyError(error);
      errorMessage = text;
      onUserError?.call(text);
      notifyListeners();
    }
  }

  String _friendlyError(Object error) {
    var text = '$error';
    if (text.startsWith('Bad state: ')) {
      text = text.substring(11);
    }
    if (text.length > 220) {
      text = '${text.substring(0, 220)}…';
    }
    return text;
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
    if (track == null) return '';
    // Prefer queue title (modules get internal song name after probe).
    if (track.title.trim().isNotEmpty) return track.title.trim();
    final meta = _meta('title');
    final fileName = fileNameOf(track.path);
    if (meta.isNotEmpty && meta != track.path && meta != fileName) {
      return meta;
    }
    final mediaTitle = _meta('media-title');
    if (mediaTitle.isNotEmpty &&
        mediaTitle != track.path &&
        mediaTitle != fileName &&
        !mediaTitle.contains('nazrin_modules')) {
      return mediaTitle;
    }
    return titleFromFileName(track.path);
  }

  String get displayArtist {
    final track = current ?? lastPlayed;
    if (track == null) return '';
    final fromTrack = track.artist?.trim();
    if (fromTrack != null &&
        fromTrack.isNotEmpty &&
        fromTrack != fileNameOf(track.path)) {
      return fromTrack;
    }
    for (final key in ['artist', 'album_artist', 'albumartist', 'composer']) {
      final value = _meta(key);
      if (value.isNotEmpty) return value;
    }
    if (isCurrentModule) {
      // Subtitle fallback: original filename so you still know which file.
      return displayFileName;
    }
    final parsed = parseTrackName(fileNameOf(track.path));
    if (parsed.artist != null && parsed.artist!.isNotEmpty) {
      return parsed.artist!;
    }
    return '';
  }

  String get displayAlbum {
    final track = current ?? lastPlayed;
    final fromTrack = track?.album?.trim();
    if (fromTrack != null && fromTrack.isNotEmpty) return fromTrack;
    final meta = _meta('album');
    if (meta.isNotEmpty) return meta;
    return '';
  }

  String get displayFormat {
    final ext = extensionOf((current ?? lastPlayed)?.path ?? '');
    // Prefer the real file extension. mpv's fileFormat often returns a demuxer
    // alias list like "MOV,MP4,M4A,3GP,3G2,MJ2" which is not useful in UI.
    if (ext.isNotEmpty) return ext.toUpperCase();
    final fmt = (fileFormat ?? '').trim();
    if (fmt.isEmpty) return '';
    if (fmt.contains(',')) {
      final parts = fmt
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      const preferred = {
        'M4A',
        'MP3',
        'FLAC',
        'OGG',
        'OPUS',
        'WAV',
        'AAC',
        'ALAC',
        'MP4',
        'AIFF',
      };
      for (final part in parts) {
        final upper = part.toUpperCase();
        if (preferred.contains(upper)) return upper;
      }
      return parts.first.toUpperCase();
    }
    return fmt.toUpperCase();
  }

  /// Stable tech line (no bitrate flicker). Bitrate is separate.
  String get displayDetails {
    final parts = <String>[];
    if (displayFormat.isNotEmpty) parts.add(displayFormat);
    if (isCurrentModule) {
      if (isLiveModule) {
        parts.add(_openmpt != null ? 'OpenMPT' : 'live PCM');
      }
      if (sampleRate != null) {
        final khz = sampleRate! >= 1000
            ? '${(sampleRate! / 1000).toStringAsFixed(sampleRate! % 1000 == 0 ? 0 : 1)} kHz'
            : '$sampleRate Hz';
        parts.add(khz);
      }
      return parts.join(' · ');
    }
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
    _stopOpenmptUiTick();
    unawaited(persistSession());
    unawaited(_stopLiveModule());
    unawaited(ModuleTranscoder.clearAll());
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
