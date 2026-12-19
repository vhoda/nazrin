import 'dart:async';
import 'dart:io';

import 'package:dart_discord_presence/dart_discord_presence.dart';
import 'package:flutter/foundation.dart';

import '../data/server_repository.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import 'discord_presence_settings.dart';
import 'https_library_service.dart';
import 'player_controller.dart';

/// Pushes Now Playing to Discord Rich Presence (desktop only).
///
/// Cover = public `cover_url` / `/v1/public/covers/{id}` (no Basic, no catbox).
class DiscordRichPresence {
  DiscordRichPresence._();
  static final DiscordRichPresence instance = DiscordRichPresence._();

  DiscordRPC? _rpc;
  PlayerController? _player;
  VoidCallback? _playerListener;
  Timer? _throttle;
  Timer? _timestampRefresh;
  String? _lastFingerprint;
  String? _lastTrackKey;
  DateTime? _trackStartedAt;
  String? _trackPath;
  String? _connectedAppId;
  bool _connecting = false;
  bool _pushing = false;
  bool _pushAgain = false;
  bool _forceNextPush = false;

  final ServerRepository _servers = ServerRepository();
  final HttpsLibraryService _https = HttpsLibraryService();
  final Map<String, String> _coverUrlCache = {};
  static const int _maxCoverCache = 48;

  bool get isSupported =>
      !kIsWeb &&
      DiscordRPC.isAvailable &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  Future<void> attach(PlayerController player) async {
    if (!isSupported) return;
    await DiscordPresenceSettings.instance.ensureLoaded();
    _player = player;
    _playerListener ??= _onPlayerChanged;
    player.addListener(_playerListener!);
    DiscordPresenceSettings.instance.addListener(_onSettingsChanged);
    await _syncConnection();
    _schedulePush(force: true);
    _timestampRefresh?.cancel();
    _timestampRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_player?.playing == true) _schedulePush(force: true);
    });
  }

  Future<void> dispose() async {
    _throttle?.cancel();
    _timestampRefresh?.cancel();
    final player = _player;
    final listener = _playerListener;
    if (player != null && listener != null) {
      player.removeListener(listener);
    }
    DiscordPresenceSettings.instance.removeListener(_onSettingsChanged);
    await _shutdownRpc();
    _player = null;
    _coverUrlCache.clear();
  }

  void _onSettingsChanged() {
    unawaited(_syncConnection().then((_) => _schedulePush(force: true)));
  }

  void _onPlayerChanged() {
    final player = _player;
    if (player == null) return;
    final track = player.current ?? player.lastPlayed;
    final key = track == null
        ? ''
        : '${track.path}|${player.playing}|${player.displayTitle}|${player.displayArtist}|${track.coverUrl ?? ''}';
    // Position ticks spam notifyListeners — only push on meaningful changes.
    if (key == _lastTrackKey && !_forceNextPush) return;
    final trackChanged = track?.path != _trackPath;
    _lastTrackKey = key;
    _schedulePush(force: trackChanged);
  }

  void _schedulePush({bool force = false}) {
    if (force) {
      _forceNextPush = true;
      _throttle?.cancel();
      unawaited(_push());
      return;
    }
    _throttle?.cancel();
    _throttle = Timer(const Duration(milliseconds: 350), () {
      unawaited(_push());
    });
  }

  Future<void> _syncConnection() async {
    final settings = DiscordPresenceSettings.instance;
    if (!settings.enabled || !settings.hasApplicationId) {
      await _shutdownRpc();
      return;
    }
    final appId = settings.applicationId.trim();
    if (_rpc != null && _rpc!.isInitialized && _connectedAppId == appId) {
      return;
    }
    if (_connecting) return;
    _connecting = true;
    try {
      await _shutdownRpc();
      final rpc = DiscordRPC();
      await rpc.initialize(appId);
      _rpc = rpc;
      _connectedAppId = appId;
    } catch (_) {
      _rpc = null;
      _connectedAppId = null;
    } finally {
      _connecting = false;
    }
  }

  Future<void> _shutdownRpc() async {
    final rpc = _rpc;
    _rpc = null;
    _connectedAppId = null;
    _lastFingerprint = null;
    _lastTrackKey = null;
    if (rpc == null) return;
    try {
      await rpc.clearPresence();
    } catch (_) {}
    try {
      await rpc.dispose();
    } catch (_) {}
  }

  Future<void> _push() async {
    if (_pushing) {
      _pushAgain = true;
      return;
    }
    final settings = DiscordPresenceSettings.instance;
    final player = _player;
    if (!isSupported ||
        player == null ||
        !settings.enabled ||
        !settings.hasApplicationId) {
      return;
    }

    _pushing = true;
    _pushAgain = false;
    final forced = _forceNextPush;
    _forceNextPush = false;
    try {
      if (_rpc == null || !_rpc!.isInitialized) {
        await _syncConnection();
      }
      final rpc = _rpc;
      if (rpc == null || !rpc.isInitialized) return;

      final track = player.current ?? player.lastPlayed;
      if (track == null) {
        try {
          await rpc.clearPresence();
        } catch (_) {}
        _lastFingerprint = null;
        _trackPath = null;
        return;
      }

      final title = player.displayTitle.trim();
      final artist = player.displayArtist.trim();
      final album = player.displayAlbum.trim();
      final playing = player.playing;
      final path = track.path;

      final details = title.isEmpty ? 'Nazrin' : _clip(title, 128);
      final state = artist.isEmpty ? 'Artista desconocido' : _clip(artist, 128);
      final albumLine = album.isEmpty ? 'Nazrin' : _clip(album, 128);

      if (_trackPath != path) {
        _trackPath = path;
        _trackStartedAt = DateTime.now().subtract(player.position);
      } else if (playing && _trackStartedAt != null) {
        final expected = DateTime.now().difference(_trackStartedAt!);
        if ((expected - player.position).abs() > const Duration(seconds: 2)) {
          _trackStartedAt = DateTime.now().subtract(player.position);
        }
      }

      DiscordTimestamps? timestamps;
      final start = _trackStartedAt;
      if (playing && start != null) {
        if (player.duration > Duration.zero) {
          timestamps = DiscordTimestamps.range(
            start,
            start.add(player.duration),
          );
        } else {
          timestamps = DiscordTimestamps.started(start);
        }
      }

      final coverUrl = await _coverUrlForTrack(track);
      final fingerprint =
          '$path|$details|$state|$albumLine|${playing ? 1 : 0}|$coverUrl|${timestamps?.start}|${timestamps?.end}';
      if (!forced && fingerprint == _lastFingerprint) return;
      _lastFingerprint = fingerprint;

      final largeAsset = coverUrl != null
          ? DiscordAsset.fromUrl(coverUrl, text: albumLine)
          : DiscordAsset.fromKey('nazrin', text: albumLine);

      try {
        await rpc.setPresence(
          DiscordPresence(
            type: DiscordActivityType.listening,
            details: details,
            state: state,
            timestamps: timestamps,
            largeAsset: largeAsset,
            statusDisplayType: DiscordStatusDisplayType.details,
          ),
        );
      } catch (_) {
        try {
          await rpc.setPresence(
            DiscordPresence(
              type: DiscordActivityType.listening,
              details: details,
              state: state,
              timestamps: timestamps,
              statusDisplayType: DiscordStatusDisplayType.details,
            ),
          );
        } catch (_) {
          await _shutdownRpc();
        }
      }
    } finally {
      _pushing = false;
      if (_pushAgain) {
        _pushAgain = false;
        _schedulePush(force: true);
      }
    }
  }

  /// Prefer API `cover_url`, else build `/v1/public/covers/{id}`.
  Future<String?> _coverUrlForTrack(TrackItem track) async {
    final explicit = track.coverUrl?.trim();
    if (explicit != null &&
        explicit.startsWith('https://') &&
        explicit.length <= 254) {
      _rememberCoverUrl(track.path, explicit);
      return explicit;
    }

    final cached = _coverUrlCache[track.path];
    if (cached != null && cached.isNotEmpty) return cached;

    if (track.protocol != ServerProtocol.https) return null;

    try {
      final server = await _servers.getServer(track.serverId);
      if (server == null || !server.isHttps) return null;
      final url = _https.publicCoverUrl(
        server: server,
        trackPathOrId: track.path,
      );
      if (url.length > 254) return null;
      _rememberCoverUrl(track.path, url);
      return url;
    } catch (_) {
      return null;
    }
  }

  void _rememberCoverUrl(String key, String url) {
    if (_coverUrlCache.length >= _maxCoverCache &&
        !_coverUrlCache.containsKey(key)) {
      _coverUrlCache.remove(_coverUrlCache.keys.first);
    }
    _coverUrlCache[key] = url;
  }

  String _clip(String value, int max) {
    final t = value.trim();
    if (t.length <= max) return t;
    return '${t.substring(0, max - 1)}…';
  }
}
