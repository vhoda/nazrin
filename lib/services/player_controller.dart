import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/history_repository.dart';
import '../data/playback_session_store.dart';
import '../data/secure_credentials.dart';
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
  }) : _servers = servers ?? ServerRepository(),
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
  final SecureCredentials _credentials = SecureCredentials();
  final Uuid _uuid = const Uuid();
  late final MediaUriBuilder _uriBuilder;
  bool _deviceUpserted = false;
  Timer? _sessionPersist;
  Timer? _openmptUiTick;
  /// Keeps neighbor stream heads warm while a track is playing.
  Timer? _bufferWindowTick;
  int _bufferWindowGen = 0;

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

  /// Survives clears so track changes can always blur the last real art.
  Uint8List? _lastGoodCover;
  String? errorMessage;
  Map<String, String> metadata = {};
  String? fileFormat;
  double? audioBitrate;
  int? sampleRate;
  TrackItem? lastPlayed;

  double? _stableBitrate;
  Timer? _bitrateSettle;
  /// mpv cache-speed (bytes/sec) — shown on HTTPS Now Playing.
  double cacheSpeedBps = 0;
  CoverVisualMode coverVisualMode = CoverVisualMode.artwork;
  ModuleLiveSession? _liveModule;
  OpenmptEngine? _openmpt;
  bool _advancingTrack = false;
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
    try {
      final tmp = await getTemporaryDirectory();
      for (final name in const [
        'nazrin_queue_cache',
        'nazrin_module_live',
        'nazrin_modules',
        'nazrin_cover_scratch',
      ]) {
        final dir = Directory('${tmp.path}/$name');
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    } catch (_) {}
  }

  Future<void> stopAndClearQueue() async {
    _playGeneration++;
    _commitHistory();
    _stopBufferWindow();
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

  /// Tracker module currently selected (OpenMPT path), even while loading.
  bool get _isOpenmptTrack {
    final path = current?.path;
    return path != null && isModuleFile(path) && !isChipFile(path);
  }

  void _startOpenmptUiTick() {
    _openmptUiTick?.cancel();
    // ~5 Hz scrubber from OpenMPT sample clock (not mpv, not get_position).
    _openmptUiTick = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final eng = _openmpt;
      if (eng == null || _liveSeeking) return;
      var dirty = false;
      // Seed duration once from OpenMPT estimate; grow if song outruns it.
      if (eng.duration > Duration.zero &&
          (_moduleDuration == null ||
              _moduleDuration == Duration.zero ||
              eng.duration > _moduleDuration!)) {
        duration = eng.duration;
        _moduleDuration = eng.duration;
        dirty = true;
      }
      final next = eng.position;
      if (next != position) {
        position = next;
        dirty = true;
      }
      // Estimates are often short — never leave the thumb stuck at 100%.
      if (next > duration) {
        duration = next + const Duration(milliseconds: 500);
        _moduleDuration = duration;
        dirty = true;
      } else if (duration <= Duration.zero && next > Duration.zero) {
        duration = next + const Duration(seconds: 2);
        dirty = true;
      }
      if (!dirty) return;
      _scheduleSessionPersist();
      notifyListeners();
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
    // Prefetch next playlist entry in mpv — critical for lock-screen advance
    // (keeps audio alive so iOS does not suspend between tracks).
    await _player!.setPrefetchPlaylist(true);
    // Keep filling the current stream; do not stop after a tiny initial fill.
    await _player!.setCache(
      const CacheSettings(
        mode: Cache.yes,
        secs: Duration(seconds: 45),
        onDisk: false,
        pause: true,
        pauseWait: Duration(milliseconds: 400),
        pauseInitial: false,
      ),
    );
    await _player!.setDemuxer(
      const DemuxerSettings(
        maxBytes: 32 * 1024 * 1024,
        maxBackBytes: 4 * 1024 * 1024,
        readahead: Duration(seconds: 8),
      ),
    );

    _subs.addAll([
      _player!.stream.playWhenReady.listen((value) {
        playing = value;
        _listenOnPlayingChanged(value);
        if (value) {
          _startBufferWindow();
        } else if (!buffering && !switchingTrack) {
          // Keep warming a bit while paused; stop only when idle long-term.
          _startBufferWindow();
        }
        notifyListeners();
      }),
      _player!.stream.buffering.listen((value) {
        buffering = value;
        _listenOnBufferingChanged(value);
        if (!value && switchingTrack && duration > Duration.zero) {
          switchingTrack = false;
        }
        notifyListeners();
      }),
      _player!.stream.position.listen((value) {
        if (_liveSeeking) return;
        final live = _liveModule;
        final openmpt = _openmpt;
        Duration next;
        if (openmpt != null || _isOpenmptTrack) {
          // OpenMPT clock is driven by _openmptUiTick — skip mpv spam.
          return;
        } else if (live != null) {
          final offset = live.seekOffset;
          final raw = offset + value;
          final cap = _moduleDuration;
          if (cap != null &&
              cap > Duration.zero &&
              live.songLoop &&
              raw > cap) {
            next = Duration(
              milliseconds: raw.inMilliseconds % cap.inMilliseconds,
            );
          } else {
            next = raw;
          }
        } else {
          next = value;
        }
        if ((next.inMilliseconds - position.inMilliseconds).abs() < 80) {
          return;
        }
        position = next;
        _scheduleSessionPersist();
        notifyListeners();
      }),
      _player!.stream.mediaSessionCommands.listen((cmd) {
        switch (cmd) {
          case MediaSessionCommandNext():
            unawaited(next());
          case MediaSessionCommandPrevious():
            unawaited(previous());
          case MediaSessionCommandStop():
            unawaited(stopAndClearQueue());
          default:
            break;
        }
      }),
      _player!.stream.duration.listen((value) {
        // OpenMPT: ignore mpv PCM duration (arrives before _openmpt is set
        // and is often a tiny buffer length → scrubber jumps to the end).
        if (_openmpt != null || _isOpenmptTrack) {
          return;
        } else if (_liveModule != null) {
          final probed = _moduleDuration;
          if (probed != null && probed > Duration.zero) {
            duration = probed;
          } else if (value > duration) {
            duration = _liveModule!.seekOffset + value;
          }
        } else if (value > Duration.zero) {
          // Prefer the longer report — early HTTPS/VBR lengths are often short.
          if (duration <= Duration.zero || value > duration) {
            duration = value;
          }
          if (switchingTrack && !buffering) {
            switchingTrack = false;
          }
        }
        notifyListeners();
      }),
      _player!.stream.completed.listen((done) {
        if (!done || _advancingTrack) return;
        if (_openmpt != null) {
          if (_openmpt!.songLoop) return;
          unawaited(_onLiveModuleCompleted());
          return;
        }
        if (_liveModule != null) {
          if (_liveModule!.songLoop) return;
          unawaited(_onLiveModuleCompleted());
          return;
        }
        // Fires only after the *last* mpv playlist entry. With next queued,
        // lock-screen advance is handled by playlist change; this covers
        // the final track / single-item fallback.
        unawaited(_onNormalTrackCompleted());
      }),
      _player!.stream.eofReached.listen((eof) {
        if (!eof || _advancingTrack) return;
        if (_openmpt != null || _liveModule != null) return;
        // Auto-advance with next queued (lock screen / background): eof fires
        // per file even when playlist.length > 1. Always scrobble the session
        // that just ended — do not wait for completed (last item only).
        _commitHistory();
        if (current != null) _beginListenSession();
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
        _mergeMetadataIntoCurrentTrack();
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
      _player!.stream.cacheSpeed.listen((value) {
        if (!isCurrentHttps) return;
        if ((value - cacheSpeedBps).abs() < 256) return;
        cacheSpeedBps = value;
        notifyListeners();
      }),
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
    final nextIsModule = forTrack != null && needsWavTranscode(forTrack.path);
    if (nextIsModule) {
      previousCoverBytes = null;
      coverBytes = null;
      _lastGoodCover = null;
      return;
    }
    final outgoing = (coverBytes != null && coverBytes!.isNotEmpty)
        ? coverBytes
        : _lastGoodCover;
    if (outgoing != null && outgoing.isNotEmpty) {
      // Copy so blur layer survives even if buffers are reused.
      previousCoverBytes = Uint8List.fromList(outgoing);
      _lastGoodCover = previousCoverBytes;
    }
    coverBytes = null;
  }

  bool get isCurrentHttps {
    final t = current ?? lastPlayed;
    return t?.protocol == ServerProtocol.https;
  }

  void _setCover(Uint8List bytes) {
    if (isCurrentModule) return;
    _lastGoodCover = bytes;
    coverBytes = bytes;
    notifyListeners();
    unawaited(_pushMediaSession());
    // previousCoverBytes stays until the track settles (blur + spinner).
  }

  void _finishCoverTransition() {
    if (previousCoverBytes == null) return;
    final keep = previousCoverBytes;
    // Wait for blur fade-out + new cover fade-in (~520ms).
    Timer(const Duration(milliseconds: 640), () {
      if (switchingTrack || buffering) return;
      if (!identical(previousCoverBytes, keep) &&
          previousCoverBytes?.length != keep?.length) {
        return;
      }
      previousCoverBytes = null;
      notifyListeners();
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
      if (current?.path != track.path && lastPlayed?.path != track.path) {
        return;
      }
      if (bytes == null || bytes.isEmpty) {
        // Keep blur until we know there is no art — never flash the pill early.
        Timer(const Duration(milliseconds: 600), () {
          if (current?.path != track.path) return;
          if (coverBytes != null) return;
          previousCoverBytes = null;
          notifyListeners();
        });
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
    _beginListenSession();
    switchingTrack = true;
    _beginCoverTransition(forTrack: queue[index], fromTrack: fromTrack);
    metadata = {};
    errorMessage = null;
    fileFormat = null;
    audioBitrate = null;
    _stableBitrate = null;
    cacheSpeedBps = 0;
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
        final reported = _player!.state.playback.duration;
        if (reported > Duration.zero) {
          duration = reported;
        }
        // Queue next in mpv so playback continues with the screen locked.
        unawaited(_enqueueMpvAhead(gen));
      }

      if (_skipSuperseded(startIndex, gen)) return;
      switchingTrack = false;
      buffering = false;
      if (play || playing) _listenRunningSince ??= DateTime.now();
      notifyListeners();
      _finishCoverTransition();
      unawaited(_pushMediaSession());
      unawaited(persistSession());
      unawaited(_prefetchAround());
      _startBufferWindow();
    } catch (error) {
      if (gen != _playGeneration) return;
      final text = _friendlyError(error);
      errorMessage = text;
      onUserError?.call(text);
      buffering = false;
      switchingTrack = false;
      notifyListeners();
      _finishCoverTransition();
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
          actions: const {
            MediaAction.play,
            MediaAction.pause,
            MediaAction.playPause,
            MediaAction.next,
            MediaAction.previous,
            MediaAction.seek,
          },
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

    final qi = queue.indexWhere(
      (t) => t.id == track.id || t.path == track.path,
    );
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
        } else {
          // Avoid a 0-length max while the estimate settles — keeps thumb at 0.
          duration = Duration.zero;
          _moduleDuration = null;
        }
        // Always start the UI clock at the seek target (normally 0), never
        // whatever mpv reported during PCM bring-up.
        position = cappedStart;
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
    if (_advancingTrack || (_liveModule == null && _openmpt == null)) return;
    _advancingTrack = true;
    try {
      // Natural end (foreground, lock screen, or background).
      _commitHistory();
      if (loop == Loop.file) {
        final track = current;
        if (track == null) return;
        await playTracks(queue, startIndex: index, play: true);
        return;
      }
      if (index + 1 < queue.length) {
        await next();
      } else if (loop == Loop.playlist && queue.isNotEmpty) {
        await playTracks(queue, startIndex: 0, play: true);
      }
    } finally {
      _advancingTrack = false;
    }
  }

  Future<void> _onNormalTrackCompleted() async {
    if (_advancingTrack) return;
    _advancingTrack = true;
    try {
      // Last playlist entry / single-item fallback — always scrobble the end.
      _commitHistory();
      if (loop == Loop.file) {
        final track = current;
        if (track == null) return;
        await playTracks(queue, startIndex: index, play: true);
        return;
      }
      if (index + 1 < queue.length) {
        await next();
      } else if (loop == Loop.playlist && queue.isNotEmpty) {
        await playTracks(queue, startIndex: 0, play: true);
      }
    } finally {
      _advancingTrack = false;
    }
  }

  void _mergeMetadataIntoCurrentTrack() {
    final track = current;
    if (track == null || isCurrentModule) return;
    final title = _meta('title');
    final artist = _meta('artist');
    final album = _meta('album');
    final nextTitle = (title.isNotEmpty && title != fileNameOf(track.path))
        ? title
        : null;
    final nextArtist = artist.isNotEmpty ? artist : null;
    final nextAlbum = album.isNotEmpty ? album : null;
    if (nextTitle == null && nextArtist == null && nextAlbum == null) return;
    final updated = track.copyWith(
      title: nextTitle ?? track.title,
      artist: nextArtist ?? track.artist,
      album: nextAlbum ?? track.album,
    );
    if (identical(updated, track)) return;
    if (updated.title == track.title &&
        updated.artist == track.artist &&
        updated.album == track.album) {
      return;
    }
    queue[index] = updated;
    lastPlayed = updated;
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
      // Playlist auto-advance (incl. lock screen). Snapshot commit — eof may
      // have already flushed; empty second commit is a no-op (<5s).
      _commitHistory();
      final fromTrack = current;
      index = newIndex;
      lastPlayed = queue[index];
      switchingTrack = true;
      _beginCoverTransition(forTrack: queue[index], fromTrack: fromTrack);
      metadata = {};
      fileFormat = null;
      _stableBitrate = null;
      cacheSpeedBps = 0;
      audioBitrate = null;
      sampleRate = null;
      position = Duration.zero;
      _beginListenSession();
      // Keep mpv fed while locked — append more ahead of the new current.
      unawaited(_enqueueMpvAhead(_playGeneration));
      unawaited(_prefetchAround());
      unawaited(_loadFolderCover(queue[index]));
      notifyListeners();
      unawaited(_pushMediaSession());
      Timer(const Duration(milliseconds: 350), () {
        if (index != newIndex) return;
        switchingTrack = false;
        buffering = false;
        if (playing) _listenRunningSince ??= DateTime.now();
        notifyListeners();
        _finishCoverTransition();
        unawaited(_pushMediaSession());
      });
    }
  }

  /// Append upcoming non-module tracks to the mpv playlist (lock-screen safe).
  Future<void> _enqueueMpvAhead(int gen) async {
    if (_player == null || queue.isEmpty || index < 0) return;
    if (isLiveModule) return;
    if (needsWavTranscode(queue[index].path)) return;
    if (loop == Loop.file) return;
    try {
      final loaded = <String>{};
      for (final media in _player!.state.playback.playlist.items) {
        final path = media.extras?['path']?.toString();
        if (path != null && path.isNotEmpty) loaded.add(path);
      }
      for (var step = 1; step <= 3; step++) {
        if (gen != _playGeneration) return;
        final nextIdx = index + step;
        if (nextIdx >= queue.length) break;
        final track = queue[nextIdx];
        if (needsWavTranscode(track.path)) break;
        if (loaded.contains(track.path)) continue;
        unawaited(_warmHttpsStream(track));
        final media = await _mediaFor(track);
        if (gen != _playGeneration) return;
        await _player!.add(media);
        loaded.add(track.path);
      }
    } catch (_) {}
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
    if (track.protocol == ServerProtocol.local || isContentUri(track.path)) {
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

  void _startBufferWindow() {
    _bufferWindowTick?.cancel();
    // Sliding window: re-warm current ± neighbors while this track plays.
    _bufferWindowTick = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_player == null) return;
      if (queue.isEmpty || index < 0) return;
      unawaited(_prefetchAround());
      unawaited(_enqueueMpvAhead(_playGeneration));
    });
  }

  void _stopBufferWindow() {
    _bufferWindowTick?.cancel();
    _bufferWindowTick = null;
  }

  /// Sliding cache window around [index]: prev 2 · current · next 4.
  Future<void> _prefetchAround() async {
    final i = index;
    if (i < 0 || i >= queue.length) return;
    final gen = ++_bufferWindowGen;
    final cur = queue[i];

    if (cur.protocol == ServerProtocol.https) {
      Future<void> warmAt(int qi, int bytes) async {
        if (gen != _bufferWindowGen) return;
        if (qi < 0 || qi >= queue.length) return;
        final track = queue[qi];
        unawaited(_covers.coverForTrack(track));
        await _warmHttpsStream(track, bytes: bytes);
      }

      // Current gets the biggest head; then next×4; then previous×2.
      await warmAt(i, 1572864); // ~1.5 MB
      if (gen != _bufferWindowGen) return;
      for (var step = 1; step <= 4; step++) {
        if (gen != _bufferWindowGen) return;
        await warmAt(i + step, step <= 2 ? 1048576 : 524288);
      }
      for (var step = 1; step <= 2; step++) {
        if (gen != _bufferWindowGen) return;
        await warmAt(i - step, 524288);
      }
      return;
    }

    await _prefetch.prefetchUpcoming(
      queue: queue,
      currentIndex: i,
      count: 4,
      behind: 2,
    );
  }

  Future<void> _warmHttpsStream(TrackItem track, {int bytes = 1048576}) async {
    try {
      final server = await _servers.getServer(track.serverId);
      if (server == null || !server.isHttps) return;
      final password = await _servers.passwordFor(server.id);
      await _uriBuilder.https.warmStream(
        server: server,
        trackPathOrId: track.path,
        password: password,
        bytes: bytes,
      );
    } catch (_) {}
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
    if (track != null && needsWavTranscode(track.path)) {
      var target = value < Duration.zero ? Duration.zero : value;
      final cap = _moduleDuration ?? duration;
      if (cap > Duration.zero) {
        final maxSeek = cap - const Duration(milliseconds: 120);
        if (target > maxSeek) {
          target = maxSeek < Duration.zero ? Duration.zero : maxSeek;
        }
      }

      // OpenMPT: live seek — same clock as scrubber (no PCM rebuild).
      final openmpt = _openmpt;
      if (openmpt != null) {
        openmpt.seekTo(target);
        position = target;
        notifyListeners();
        return;
      }

      // Chip / FFmpeg live: rebuild at target.
      if (_liveModule != null) {
        if (_liveSeeking) return;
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
    }
    await _player?.seek(value);
  }

  bool _skipSuperseded(int startIndex, int gen) {
    if (gen != _playGeneration) return true;
    final pending = _pendingSkipIndex;
    return pending != null && pending != startIndex;
  }

  Future<void> _skipTo(int target) async {
    if (queue.isEmpty || target < 0 || target >= queue.length) return;
    _pendingSkipIndex = target;
    // Scrobble the track we're leaving before the UI index jumps ahead.
    if (index != target) _commitHistory();
    index = target;
    lastPlayed = queue[target];
    switchingTrack = true;
    notifyListeners();
    if (_skipFlight) return;
    _skipFlight = true;
    try {
      while (_pendingSkipIndex != null) {
        final go = _pendingSkipIndex!;
        _pendingSkipIndex = null;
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
    // Always app-owned skip: keeps mpv playlist at 1 item so iOS Now Playing
    // enables Previous (multi-item + index 0 greys it out).
    await _skipTo(target);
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
    await _skipTo(target);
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
    final lower = text.toLowerCase();
    if (lower.contains('401') ||
        lower.contains('unauthorized') ||
        lower.contains('usuario o contraseña')) {
      return 'Usuario o contraseña incorrectos';
    }
    if (lower.contains('404') || lower.contains('not found')) {
      return 'Pista o recurso no encontrado';
    }
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return 'Tiempo de espera de red agotado';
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
    // Prefer embedded/queue title; fall back to filename.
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
    if (isCurrentHttps && cacheSpeedBps > 0) {
      parts.add(_formatCacheSpeed(cacheSpeedBps));
    }
    return parts.join(' · ');
  }

  String _formatCacheSpeed(double bytesPerSec) {
    if (bytesPerSec >= 1024 * 1024) {
      return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    if (bytesPerSec >= 1024) {
      return '${(bytesPerSec / 1024).toStringAsFixed(0)} KB/s';
    }
    return '${bytesPerSec.round()} B/s';
  }

  String get displayFileName {
    final path = (current ?? lastPlayed)?.path;
    if (path == null || path.isEmpty) return '';
    return fileNameOf(path);
  }

  /// One listen session = one track play (Spotify-style), not a mid-song snapshot.
  DateTime? _listenStartedAt;
  Duration _listenAccumulated = Duration.zero;
  DateTime? _listenRunningSince;
  TrackItem? _listenTrack;
  String? _listenTitle;
  String? _listenArtist;
  String? _listenAlbum;
  int? _listenDurationMs;
  Timer? _longPauseCommit;
  static const _longPauseBeforeScrobble = Duration(seconds: 30);
  static const _pendingScrobbleFile = 'nazrin_pending_scrobbles_v1.json';

  void _beginListenSession() {
    _longPauseCommit?.cancel();
    _listenFlushWallClock();
    _listenAccumulated = Duration.zero;
    _listenRunningSince = null;
    _listenStartedAt = DateTime.now();
    final track = current;
    _listenTrack = track;
    _listenTitle = displayTitle.isEmpty ? track?.title : displayTitle;
    _listenArtist = displayArtist.isEmpty ? track?.artist : displayArtist;
    _listenAlbum = displayAlbum.isEmpty ? track?.album : displayAlbum;
    _listenDurationMs =
        duration > Duration.zero ? duration.inMilliseconds : null;
    // Arm immediately when audio is already flowing (auto-advance / lock
    // screen). Waiting only for playWhenReady misses background advances.
    if (playing && !buffering) {
      _listenRunningSince = _listenStartedAt;
    }
  }

  /// Keep accumulating across lock-screen / background; flush wall time only.
  void onAppBackgrounded() {
    _listenFlushWallClock();
    // Re-arm so time while audio keeps playing in background still counts
    // when we next flush (DateTime delta), even if Dart timers throttle.
    if (playing && !buffering && _listenStartedAt != null) {
      _listenRunningSince = DateTime.now();
    }
    unawaited(persistSession());
  }

  void onAppResumed() {
    _listenFlushWallClock();
    if (playing && !buffering && _listenStartedAt != null) {
      _listenRunningSince = DateTime.now();
    }
    // Retry POSTs that failed while suspended.
    unawaited(flushPendingScrobbles());
  }

  void _listenFlushWallClock() {
    final since = _listenRunningSince;
    if (since == null) return;
    final delta = DateTime.now().difference(since);
    if (delta > Duration.zero) {
      _listenAccumulated += delta;
    }
    _listenRunningSince = null;
  }

  void _listenOnPlayingChanged(bool isPlaying) {
    if (isPlaying) {
      _longPauseCommit?.cancel();
      // Resume after a long-pause scrobble: open a new session.
      if (_listenStartedAt == null && current != null) {
        _beginListenSession();
      } else if (!buffering) {
        _listenRunningSince ??= DateTime.now();
      }
      return;
    }
    // Pause / stop: freeze wall clock (buffering does the same separately).
    _listenFlushWallClock();
    if (!switchingTrack) {
      _longPauseCommit?.cancel();
      _longPauseCommit = Timer(_longPauseBeforeScrobble, _commitHistory);
    }
  }

  void _listenOnBufferingChanged(bool isBuffering) {
    if (isBuffering) {
      _listenFlushWallClock();
      return;
    }
    if (playing) {
      _listenRunningSince ??= DateTime.now();
    }
  }

  void _commitHistory() {
    final track = _listenTrack ?? current;
    if (track == null) return;
    _longPauseCommit?.cancel();
    _listenFlushWallClock();
    final listenedMs = _listenAccumulated.inMilliseconds;
    final started = _listenStartedAt ?? DateTime.now();
    // Prefer session duration; fall back to live position if still on same track.
    final progressMs = (_listenTrack != null &&
            current != null &&
            current!.path == _listenTrack!.path)
        ? position.inMilliseconds
        : (_listenDurationMs ?? position.inMilliseconds);
    final title = (_listenTitle != null && _listenTitle!.isNotEmpty)
        ? _listenTitle!
        : (displayTitle.isEmpty ? track.title : displayTitle);
    final artist = _listenArtist;
    final album = _listenAlbum;
    final durationMs = _listenDurationMs ??
        (duration > Duration.zero ? duration.inMilliseconds : null);
    // Reset before async work so we never double-post the same session.
    _listenAccumulated = Duration.zero;
    _listenRunningSince = null;
    _listenStartedAt = null;
    _listenTrack = null;
    _listenTitle = null;
    _listenArtist = null;
    _listenAlbum = null;
    _listenDurationMs = null;
    if (listenedMs < 5000) return;

    final event = PlaybackEvent(
      serverId: track.serverId,
      trackPath: track.path,
      title: title,
      artist: artist,
      album: album,
      listenedMs: listenedMs,
      playedAt: started,
    );
    unawaited(_history.record(event));
    unawaited(
      _scrobbleRemote(
        track: track.copyWith(
          title: title,
          artist: artist,
          album: album,
        ),
        listenedMs: listenedMs,
        progressMs: progressMs < 0 ? 0 : progressMs,
        playedAt: started,
        durationMs: durationMs,
        clientEventId: _uuid.v4(),
      ),
    );
  }

  /// POST /v1/plays once per listen session (Basic auth). Retries later if
  /// the request fails while the app is backgrounded.
  Future<void> _scrobbleRemote({
    required TrackItem track,
    required int listenedMs,
    required int progressMs,
    required DateTime playedAt,
    int? durationMs,
    required String clientEventId,
    bool enqueueOnFailure = true,
  }) async {
    try {
      ServerConfig? sink;
      if (track.protocol == ServerProtocol.https) {
        sink = await _servers.getServer(track.serverId);
      }
      if (sink == null || !sink.isHttps) {
        for (final s in await _servers.listServers()) {
          if (s.isHttps) {
            sink = s;
            break;
          }
        }
      }
      if (sink == null || !sink.isHttps) return;

      final password = await _servers.passwordFor(sink.id);
      if (sink.username.trim().isEmpty || password.isEmpty) return;

      final deviceId = await _credentials.deviceId();
      if (!_deviceUpserted) {
        _deviceUpserted = true;
        unawaited(
          _uriBuilder.https.upsertDevice(
            server: sink,
            password: password,
            deviceId: deviceId,
          ),
        );
      }

      final loopMode = switch (loop) {
        Loop.file => 'file',
        Loop.playlist => 'playlist',
        Loop.off => 'off',
      };

      await _uriBuilder.https.postPlay(
        server: sink,
        password: password,
        clientEventId: clientEventId,
        deviceId: deviceId,
        track: track,
        listenedMs: listenedMs,
        progressMs: progressMs,
        playedAt: playedAt,
        serverName: sink.name,
        host: sink.host,
        shuffle: shuffle,
        loopMode: loopMode,
        source: track.protocol == ServerProtocol.local ? 'local_folder' : 'folder',
        durationMs: durationMs,
      );
    } catch (error) {
      if (!enqueueOnFailure) rethrow;
      await _enqueuePendingScrobble({
        'client_event_id': clientEventId,
        'server_id': track.serverId,
        'protocol': track.protocol.name,
        'path': track.path,
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'share': track.share,
        'listened_ms': listenedMs,
        'progress_ms': progressMs,
        'played_at': playedAt.toUtc().toIso8601String(),
        'duration_ms': durationMs,
      });
    }
  }

  Future<File> _pendingScrobbleStore() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_pendingScrobbleFile');
  }

  Future<void> _enqueuePendingScrobble(Map<String, Object?> row) async {
    try {
      final file = await _pendingScrobbleStore();
      var list = <Map<String, Object?>>[];
      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = _decodePendingList(raw);
        if (decoded != null) list = decoded;
      }
      list.add(row);
      if (list.length > 40) list = list.sublist(list.length - 40);
      await file.writeAsString(jsonEncode(list), flush: true);
    } catch (_) {}
  }

  List<Map<String, Object?>>? _decodePendingList(String raw) {
    try {
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return [
        for (final e in decoded)
          if (e is Map) Map<String, Object?>.from(e),
      ];
    } catch (_) {
      return null;
    }
  }

  /// Flush scrobbles that failed while locked / backgrounded.
  Future<void> flushPendingScrobbles() async {
    try {
      final file = await _pendingScrobbleStore();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      final list = _decodePendingList(raw);
      if (list == null || list.isEmpty) {
        try {
          await file.delete();
        } catch (_) {}
        return;
      }
      final remaining = <Map<String, Object?>>[];
      for (final row in list) {
        final path = row['path']?.toString();
        final serverId = row['server_id']?.toString();
        if (path == null || serverId == null) continue;
        final protocolName = row['protocol']?.toString() ?? 'https';
        final protocol = ServerProtocol.values.firstWhere(
          (p) => p.name == protocolName,
          orElse: () => ServerProtocol.https,
        );
        final listenedMs = (row['listened_ms'] as num?)?.toInt() ?? 0;
        final progressMs = (row['progress_ms'] as num?)?.toInt() ?? 0;
        final playedAt = DateTime.tryParse(row['played_at']?.toString() ?? '') ??
            DateTime.now().toUtc();
        final clientEventId =
            row['client_event_id']?.toString() ?? _uuid.v4();
        try {
          await _scrobbleRemote(
            track: TrackItem(
              id: 'pending-$clientEventId',
              serverId: serverId,
              protocol: protocol,
              title: row['title']?.toString() ?? fileNameOf(path),
              path: path,
              artist: row['artist']?.toString(),
              album: row['album']?.toString(),
              share: row['share']?.toString(),
            ),
            listenedMs: listenedMs,
            progressMs: progressMs,
            playedAt: playedAt,
            durationMs: (row['duration_ms'] as num?)?.toInt(),
            clientEventId: clientEventId,
            enqueueOnFailure: false,
          );
        } catch (_) {
          remaining.add(row);
        }
      }
      if (remaining.isEmpty) {
        try {
          await file.delete();
        } catch (_) {}
      } else {
        await file.writeAsString(jsonEncode(remaining), flush: true);
      }
    } catch (_) {}
  }

  @override
  void notifyListeners() {
    if (current != null) {
      lastPlayed = current;
    }
    super.notifyListeners();
  }

  @override
  void dispose() {
    _bitrateSettle?.cancel();
    _sessionPersist?.cancel();
    _longPauseCommit?.cancel();
    _stopBufferWindow();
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
