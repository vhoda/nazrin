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
  static const int _maxEdge = 512;
  static const int _maxMemoryEntries = 64;
  static const Duration _nullTtl = Duration(seconds: 45);

  String _key(String serverId, String folderPath) => '$serverId::$folderPath';

  Future<Uint8List?> coverForTrack(TrackItem track) {
    // Modules never show folder art — UI uses format pill instead.
    if (needsWavTranscode(track.path)) return Future.value(null);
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
      final cacheFile = await _cacheFile(key);
      if (await cacheFile.exists() && await cacheFile.length() > 0) {
        final cached = await cacheFile.readAsBytes();
        _remember(key, cached);
        return cached;
      }
      final server = await _servers.getServer(track.serverId);
      if (server == null || !server.isHttps) {
        _rememberMiss(key);
        return null;
      }
      try {
        final password = await _servers.passwordFor(track.serverId);
        final raw = await _https.fetchCoverBytes(
          server: server,
          trackPathOrId: track.path,
          password: password,
        );
        if (raw == null || raw.isEmpty) {
          _rememberMiss(key);
          return null;
        }
        final slim = await _downsample(Uint8List.fromList(raw));
        await cacheFile.parent.create(recursive: true);
        await cacheFile.writeAsBytes(slim, flush: true);
        _remember(key, slim);
        return slim;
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
        } else if (server.protocol == ServerProtocol.https) {
          // Folder browse covers are track-scoped on HTTPS; skip name probes.
          break;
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
