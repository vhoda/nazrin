import 'dart:io';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saf/saf.dart';

import '../data/server_repository.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import 'audio_extensions.dart';
import 'ftp_browser_service.dart';
import 'local_access.dart';
import 'local_browser_service.dart';

/// Downloads upcoming tracks locally. Modules stay as original files (no WAV).
class QueuePrefetchService {
  QueuePrefetchService({
    ServerRepository? servers,
    FtpBrowserService? ftp,
  })  : _servers = servers ?? ServerRepository(),
        _ftp = ftp ?? FtpBrowserService();

  final ServerRepository _servers;
  final FtpBrowserService _ftp;
  final Map<String, String> _ready = {};
  final Map<String, Future<File>> _inflight = {};
  Directory? _root;
  int _generation = 0;
  static const int _maxReady = 12;

  Future<Directory> _dir() async {
    if (_root != null) return _root!;
    final base = await getTemporaryDirectory();
    _root = Directory(p.join(base.path, 'nazrin_queue_cache'));
    await _root!.create(recursive: true);
    return _root!;
  }

  String _key(TrackItem track) => '${track.serverId}::${track.path}';

  Future<Uri?> localUriFor(TrackItem track) async {
    final path = _ready[_key(track)];
    if (path == null) return null;
    final file = File(path);
    if (await file.exists() && await file.length() > 0) {
      return Uri.file(file.path);
    }
    _ready.remove(_key(track));
    return null;
  }

  Future<File> ensureLocal(TrackItem track) {
    final key = _key(track);
    final pending = _inflight[key];
    if (pending != null) return pending;
    final future = _ensureCached(track);
    _inflight[key] = future;
    return future.whenComplete(() {
      if (identical(_inflight[key], future)) {
        _inflight.remove(key);
      }
    });
  }

  Future<void> prefetchUpcoming({
    required List<TrackItem> queue,
    required int currentIndex,
    int count = 2,
    int behind = 0,
  }) async {
    if (queue.isEmpty || currentIndex < 0) return;
    final targets = <TrackItem>[];
    // Previous window (for skip-back).
    for (var i = behind; i >= 1; i--) {
      final prev = currentIndex - i;
      if (prev < 0) continue;
      targets.add(queue[prev]);
    }
    // Current + upcoming.
    for (var i = 0; i <= count; i++) {
      final next = currentIndex + i;
      if (next >= queue.length) break;
      targets.add(queue[next]);
    }
    await prefetchTracks(targets);
  }

  /// Cache the given tracks (current, previous and the real next ones).
  /// Used for directory order and shuffle order on remote servers.
  /// [keep] stays on disk even if it is not downloaded again (the playing file).
  Future<void> prefetchTracks(
    List<TrackItem> tracks, {
    List<TrackItem> keep = const [],
  }) async {
    final gen = ++_generation;
    if (tracks.isEmpty && keep.isEmpty) return;
    final keepKeys = <String>{
      for (final track in tracks) _key(track),
      for (final track in keep) _key(track),
    };
    // Drop files outside the sliding window so disk/RAM don't grow for hours.
    await _pruneExcept(keepKeys);
    for (final track in tracks) {
      if (gen != _generation) return;
      try {
        await ensureLocal(track);
      } catch (_) {
        // Prefetch is best-effort.
      }
    }
  }

  Future<void> _pruneExcept(Set<String> keepKeys) async {
    final stale = _ready.keys.where((k) => !keepKeys.contains(k)).toList();
    for (final key in stale) {
      final path = _ready.remove(key);
      if (path == null) continue;
      // Never delete the user's real local library files.
      if (!path.contains('nazrin_queue_cache')) continue;
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    while (_ready.length > _maxReady) {
      final key = _ready.keys.first;
      final path = _ready.remove(key);
      if (path == null || !path.contains('nazrin_queue_cache')) continue;
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<File> _ensureCached(TrackItem track) async {
    final existing = await localUriFor(track);
    if (existing != null) return File(existing.toFilePath());

    if (track.protocol == ServerProtocol.local ||
        (await _servers.getServer(track.serverId))?.isLocal == true) {
      return _ensureLocalFile(track);
    }

    final server = await _servers.getServer(track.serverId);
    // HTTPS streams remotely — no local cache file required.
    if (server?.isHttps == true || track.protocol == ServerProtocol.https) {
      throw StateError('https stream-only');
    }
    if (server == null) {
      throw StateError('missing server');
    }
    final password = await _servers.passwordFor(server.id);
    final dir = await _dir();
    // Full path in the name: album rips reuse 01.flac / 02.ogg across folders.
    final pathKey = track.path.replaceAll(RegExp(r'[^\w\.\-]+'), '_');
    final base = p.basename(track.path).replaceAll(RegExp(r'[^\w\.\-]'), '_');
    final safeName = '${track.serverId}_${pathKey}_$base';
    final file = File(p.join(dir.path, safeName));
    final part = File('${file.path}.part');

    if (server.protocol == ServerProtocol.smb) {
      final share = track.share ?? server.share;
      if (share == null || share.isEmpty) {
        throw StateError('missing share');
      }
      final pool = await Smb2Pool.connect(
        host: server.host,
        share: share,
        user: server.username.isEmpty ? null : server.username,
        password: password,
        workers: 1,
      );
      try {
        await pool.downloadToFile(track.path, part.path);
      } finally {
        await pool.disconnect();
      }
    } else {
      await _ftp.downloadFile(
        server: server,
        password: password,
        remotePath: track.path.startsWith('/') ? track.path : '/${track.path}',
        localFile: part,
      );
    }

    if (await file.exists()) {
      await file.delete();
    }
    await part.rename(file.path);
    _ready[_key(track)] = file.path;
    return file;
  }

  Future<File> _ensureLocalFile(TrackItem track) async {
    await LocalAccess.ensureForServerId(track.serverId);
    if (isContentUri(track.path)) {
      if (!Platform.isAndroid) {
        throw StateError('URI content:// solo en Android');
      }
      final dir = await _dir();
      final safeName =
          '${track.serverId}_${fileNameOf(track.path).replaceAll(RegExp(r'[^\w\.\-]'), '_')}';
      final file = File(p.join(dir.path, safeName.isEmpty ? 'local.bin' : safeName));
      await file.parent.create(recursive: true);
      await Saf().copyToLocalFile(track.path, file.path);
      if (!await file.exists() || await file.length() == 0) {
        throw StateError('No se pudo leer el archivo local');
      }
      _ready[_key(track)] = file.path;
      return file;
    }

    final local = File(track.path);
    if (!await local.exists() || await local.length() == 0) {
      throw StateError('Archivo local ausente: ${p.basename(track.path)}');
    }
    _ready[_key(track)] = local.path;
    return local;
  }

  Future<void> clear() async {
    _generation++;
    _ready.clear();
    final dir = await _dir();
    if (await dir.exists()) {
      await for (final entity in dir.list()) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    }
  }
}
