import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dart_smb2/dart_smb2.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/server_repository.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import 'package:saf/saf.dart';

import 'audio_extensions.dart';
import 'ftp_browser_service.dart';
import 'https_library_service.dart';
import 'local_browser_service.dart';

/// Shared lightweight cover cache (memory + disk, resized).
class CoverArtService {
  CoverArtService({
    ServerRepository? servers,
    FtpBrowserService? ftp,
    HttpsLibraryService? https,
  })  : _servers = servers ?? ServerRepository(),
        _ftp = ftp ?? FtpBrowserService(),
        _https = https ?? HttpsLibraryService();

  static final CoverArtService instance = CoverArtService();

  final ServerRepository _servers;
  final FtpBrowserService _ftp;
  final HttpsLibraryService _https;
  final Map<String, Uint8List?> _memory = {};
  final Map<String, Future<Uint8List?>> _inflight = {};
  final Map<String, DateTime> _nullUntil = {};
  /// Soft cap only for FTP/SMB/local folder thumbs in lists (not HTTPS player).
  static const int _maxEdge = 1024;
  static const int _maxMemoryEntries = 12;
  static const Duration _nullTtl = Duration(seconds: 20);
  /// Cap parallel HTTPS cover fetches (browse + /cover) to avoid timeouts.
  static const int _httpsCoverSlots = 3;
  int _httpsCoverBusy = 0;
  final List<void Function()> _httpsCoverWaiters = [];

  String _key(String serverId, String folderPath) => '$serverId::$folderPath';

  Future<Uint8List?> coverForTrack(TrackItem track) {
    // Modules never show folder art — UI uses format pill instead.
    if (needsWavTranscode(track.path)) return Future.value(null);
    // HTTPS UI uses [urlForTrack] + Image.network; bytes only for media session.
    if (track.protocol == ServerProtocol.https) {
      return _loadHttpsTrackCover(track);
    }
    final folder = parentRemotePath(track.path);
    return coverForFolder(
      serverId: track.serverId,
      folderPath: folder,
      share: track.share,
    );
  }

  /// Public HTTPS cover URL — no download / disk cache. Prefer API cover_url.
  Future<String?> urlForTrack(TrackItem track) async {
    if (needsWavTranscode(track.path)) return null;
    if (track.protocol != ServerProtocol.https) return null;
    final explicit = track.coverUrl?.trim();
    if (explicit != null && explicit.startsWith('https://')) return explicit;
    try {
      final server = await _servers.getServer(track.serverId);
      if (server == null || !server.isHttps) return null;
      return _https.publicCoverUrl(
        server: server,
        trackPathOrId: track.path,
      );
    } catch (_) {
      return null;
    }
  }

  /// First public cover URL in a folder (browse metadata only).
  Future<String?> urlForFolder({
    required String serverId,
    required String folderPath,
    String? share,
  }) async {
    try {
      final server = await _servers.getServer(serverId);
      if (server == null || !server.isHttps) return null;
      final password = await _servers.passwordFor(serverId);
      final hit = await _firstHttpsCoverRef(
        server: server,
        password: password,
        folderPath: folderPath,
      );
      if (hit == null) return null;
      final explicit = hit.coverUrl?.trim();
      if (explicit != null && explicit.startsWith('https://')) return explicit;
      return _https.publicCoverUrl(
        server: server,
        trackPathOrId: hit.trackId,
      );
    } catch (_) {
      return null;
    }
  }

  /// Full-quality HTTPS bytes in memory only (player + media session).
  /// No disk write, no downsample — UI uses these when minimized (Image.network
  /// alone drops frames on Windows hide).
  Future<Uint8List?> _loadHttpsTrackCover(TrackItem track) async {
    final key = _key(track.serverId, 'track:${track.path}');
    if (_memory.containsKey(key)) {
      final cached = _memory[key];
      if (cached != null) return cached;
      final until = _nullUntil[key];
      if (until != null && DateTime.now().isBefore(until)) {
        return null;
      }
    }
    final pending = _inflight[key];
    if (pending != null) return pending;
    final future = () async {
      final server = await _servers.getServer(track.serverId);
      if (server == null || !server.isHttps) {
        _rememberMiss(key);
        return null;
      }
      try {
        final raw = await _https.fetchCoverBytes(
          server: server,
          trackPathOrId: track.path,
          coverUrl: track.coverUrl,
        );
        if (raw == null || raw.isEmpty) {
          _rememberMiss(key);
          return null;
        }
        final bytes = Uint8List.fromList(raw);
        _remember(key, bytes);
        return bytes;
      } catch (_) {
        _rememberMiss(key);
        return null;
      }
    }();
    _inflight[key] = future;
    return future.whenComplete(() => _inflight.remove(key));
  }

  Future<Uint8List?> coverForFolder({
    required String serverId,
    required String folderPath,
    String? share,
    bool force = false,
  }) {
    final key = _key(serverId, folderPath);
    if (!force && _memory.containsKey(key)) {
      final cached = _memory[key];
      if (cached != null) return Future.value(cached);
      final until = _nullUntil[key];
      if (until != null && DateTime.now().isBefore(until)) {
        return Future.value(null);
      }
      // Null expired — retry network.
      _memory.remove(key);
      _nullUntil.remove(key);
    }
    final pending = _inflight[key];
    if (pending != null) return pending;
    final future = _load(
      key: key,
      serverId: serverId,
      folderPath: folderPath,
      share: share,
      force: force,
    );
    _inflight[key] = future;
    return future.whenComplete(() => _inflight.remove(key));
  }

  /// Drop negative cache so covers are fetched again after resume/reconnect.
  void invalidateMisses() {
    final keys = _memory.entries
        .where((e) => e.value == null)
        .map((e) => e.key)
        .toList();
    for (final key in keys) {
      _memory.remove(key);
      _nullUntil.remove(key);
    }
  }

  /// Evict cover RAM that is not for the current/next playhead (long queues).
  Future<void> trimToRecent({
    required String serverId,
    required Set<String> keepPaths,
  }) async {
    final keep = <String>{
      for (final path in keepPaths) _key(serverId, 'track:$path'),
      for (final path in keepPaths)
        _key(serverId, parentRemotePath(path)),
    };
    final drop = _memory.keys.where((k) => !keep.contains(k)).toList();
    for (final key in drop) {
      _memory.remove(key);
      _nullUntil.remove(key);
    }
  }

  /// Clears memory + on-disk cover cache (voluntary from Settings).
  Future<void> clearAll() async {
    _memory.clear();
    _nullUntil.clear();
    _inflight.clear();
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(p.join(support.path, 'nazrin_covers_v1'));
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      final tmp = await getTemporaryDirectory();
      final scratch = Directory(p.join(tmp.path, 'nazrin_cover_scratch'));
      if (await scratch.exists()) {
        await scratch.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<Uint8List?> _load({
    required String key,
    required String serverId,
    required String folderPath,
    String? share,
    required bool force,
  }) async {
    final cacheFile = await _cacheFile(key);
    if (!force && await cacheFile.exists() && await cacheFile.length() > 0) {
      final cached = await cacheFile.readAsBytes();
      _remember(key, cached);
      return cached;
    }

    final server = await _servers.getServer(serverId);
    if (server == null) {
      _rememberMiss(key);
      return null;
    }
    final password = await _servers.passwordFor(serverId);

    // HTTPS: no folder.jpg — pull cover from the first track in the folder.
    if (server.protocol == ServerProtocol.https) {
      return _loadHttpsFolderCover(
        key: key,
        server: server,
        folderPath: folderPath,
        password: password,
      );
    }

    final dir = await getTemporaryDirectory();
    final scratch = Directory(p.join(dir.path, 'nazrin_cover_scratch'));
    await scratch.create(recursive: true);

    // Prefer common names first so folder lists fill covers quickly.
    const preferred = [
      'cover.jpg',
      'cover.jpeg',
      'cover.png',
      'folder.jpg',
      'folder.jpeg',
      'folder.png',
      'front.jpg',
      'front.png',
      'AlbumArt.jpg',
      'albumart.jpg',
    ];
    final ordered = <String>[
      ...preferred,
      ...coverNames.where((n) => !preferred.contains(n)),
    ];

    for (final name in ordered) {
      final remote = joinRemotePath(folderPath, name);
      final local = File(p.join(scratch.path, '${key.hashCode.abs()}_$name'));
      try {
        if (await local.exists()) {
          await local.delete();
        }
        if (server.protocol == ServerProtocol.local) {
          final folder = folderPath.trim().isEmpty
              ? server.localRootPath
              : folderPath;
          if (isContentUri(folder) || isContentUri(server.localRootPath)) {
            if (!Platform.isAndroid) continue;
            final kids = await Saf().list(folder);
            final match = kids.cast<SafDocumentFile?>().firstWhere(
                  (e) =>
                      e != null &&
                      !e.isDir &&
                      e.name.toLowerCase() == name.toLowerCase(),
                  orElse: () => null,
                );
            if (match == null) continue;
            await Saf().copyToLocalFile(match.uri, local.path);
          } else {
            final source = File(joinRemotePath(folder, name));
            if (!await source.exists()) continue;
            await source.copy(local.path);
          }
        } else if (server.protocol == ServerProtocol.smb) {
          final shareName = share ?? server.share;
          if (shareName == null || shareName.isEmpty) continue;
          final pool = await Smb2Pool.connect(
            host: server.host,
            share: shareName,
            user: server.username.isEmpty ? null : server.username,
            password: password,
            workers: 1,
          );
          try {
            await pool.downloadToFile(remote, local.path);
          } finally {
            await pool.disconnect();
          }
        } else {
          await _ftp.downloadFile(
            server: server,
            password: password,
            remotePath: remote.startsWith('/') ? remote : '/$remote',
            localFile: local,
          );
        }
        if (!await local.exists() || await local.length() == 0) continue;
        final raw = await local.readAsBytes();
        final slim = await _downsample(raw);
        await cacheFile.parent.create(recursive: true);
        await cacheFile.writeAsBytes(slim, flush: true);
        try {
          await local.delete();
        } catch (_) {}
        _remember(key, slim);
        return slim;
      } catch (_) {
        // try next cover name
      }
    }

    _rememberMiss(key);
    return null;
  }

  Future<void> _acquireHttpsCoverSlot() async {
    if (_httpsCoverBusy < _httpsCoverSlots) {
      _httpsCoverBusy++;
      return;
    }
    final done = Completer<void>();
    _httpsCoverWaiters.add(done.complete);
    await done.future;
    // Slot transferred from a releaser — already counted in _httpsCoverBusy.
  }

  void _releaseHttpsCoverSlot() {
    if (_httpsCoverWaiters.isNotEmpty) {
      // Hand the slot to the next waiter (busy count unchanged).
      _httpsCoverWaiters.removeAt(0)();
      return;
    }
    _httpsCoverBusy = (_httpsCoverBusy - 1).clamp(0, _httpsCoverSlots);
  }

  /// HTTPS libraries: public cover_url / /v1/public/covers/{id}.
  Future<Uint8List?> _loadHttpsFolderCover({
    required String key,
    required ServerConfig server,
    required String folderPath,
    required String password,
  }) async {
    await _acquireHttpsCoverSlot();
    try {
      final hit = await _firstHttpsCoverRef(
        server: server,
        password: password,
        folderPath: folderPath,
      );
      if (hit == null) {
        _rememberMiss(key);
        return null;
      }
      final raw = await _https.fetchCoverBytes(
        server: server,
        trackPathOrId: hit.trackId,
        coverUrl: hit.coverUrl,
      );
      if (raw == null || raw.isEmpty) {
        _rememberMiss(key);
        return null;
      }
      final bytes = Uint8List.fromList(raw);
      _remember(key, bytes);
      final trackKey = _key(server.id, 'track:${hit.trackId}');
      _remember(trackKey, bytes);
      return bytes;
    } catch (_) {
      // Network blip — don't poison cache for long; short miss only.
      _rememberMiss(key);
      return null;
    } finally {
      _releaseHttpsCoverSlot();
    }
  }

  Future<({String trackId, String? coverUrl})?> _firstHttpsCoverRef({
    required ServerConfig server,
    required String password,
    required String folderPath,
  }) async {
    final entries = await _https.listDirectory(
      server: server,
      password: password,
      path: folderPath,
    );
    // Folder-level cover_url from browse when present.
    for (final e in entries) {
      final url = e.coverUrl;
      if (url != null && url.startsWith('https://')) {
        return (trackId: e.path, coverUrl: url);
      }
    }
    for (final e in entries) {
      if (e.isAudio) {
        return (trackId: e.path, coverUrl: e.coverUrl);
      }
    }
    // Parent folder of albums: peek first child album for a track.
    for (final dir in entries.where((e) => e.isDirectory)) {
      try {
        final kids = await _https.listDirectory(
          server: server,
          password: password,
          path: dir.path,
        );
        for (final e in kids) {
          if (e.coverUrl != null && e.coverUrl!.startsWith('https://')) {
            return (trackId: e.path, coverUrl: e.coverUrl);
          }
        }
        for (final e in kids) {
          if (e.isAudio) {
            return (trackId: e.path, coverUrl: e.coverUrl);
          }
        }
      } catch (_) {}
    }
    return null;
  }

  Future<File> _cacheFile(String key) async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'nazrin_covers_v1'));
    await dir.create(recursive: true);
    final safe = key.hashCode.abs().toString();
    return File(p.join(dir.path, '$safe.bin'));
  }

  Future<Uint8List> _downsample(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: _maxEdge,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return bytes;
      final out = data.buffer.asUint8List();
      return out.length < bytes.length ? out : bytes;
    } catch (_) {
      return bytes;
    }
  }

  void _remember(String key, Uint8List bytes) {
    _nullUntil.remove(key);
    if (_memory.length >= _maxMemoryEntries && !_memory.containsKey(key)) {
      _memory.remove(_memory.keys.first);
    }
    _memory[key] = bytes;
  }

  void _rememberMiss(String key) {
    if (_memory.length >= _maxMemoryEntries && !_memory.containsKey(key)) {
      _memory.remove(_memory.keys.first);
    }
    _memory[key] = null;
    _nullUntil[key] = DateTime.now().add(_nullTtl);
  }
}
