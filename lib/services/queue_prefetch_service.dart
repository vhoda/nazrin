import 'dart:io';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/server_repository.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import 'ftp_browser_service.dart';
import 'module_transcoder.dart';

/// Downloads the next tracks in the queue to local disk so mobile playback
/// does not stall on large FLAC/MP3 files. Modules are decoded to WAV.
class QueuePrefetchService {
  QueuePrefetchService({
    ServerRepository? servers,
    FtpBrowserService? ftp,
  })  : _servers = servers ?? ServerRepository(),
        _ftp = ftp ?? FtpBrowserService();

  final ServerRepository _servers;
  final FtpBrowserService _ftp;
  final Map<String, String> _ready = {};
  Directory? _root;
  int _generation = 0;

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

  Future<File> ensureLocal(TrackItem track) => _ensureCached(track);

  Future<void> prefetchUpcoming({
    required List<TrackItem> queue,
    required int currentIndex,
    int count = 2,
  }) async {
    final gen = ++_generation;
    if (queue.isEmpty || currentIndex < 0) return;
    final targets = <TrackItem>[];
    for (var i = 1; i <= count; i++) {
      final next = currentIndex + i;
      if (next >= queue.length) break;
      targets.add(queue[next]);
    }
    for (final track in targets) {
      if (gen != _generation) return;
      try {
        await _ensureCached(track);
      } catch (_) {
        // Prefetch is best-effort.
      }
    }
  }

  Future<File> _ensureCached(TrackItem track) async {
    final existing = await localUriFor(track);
    if (existing != null) return File(existing.toFilePath());

    final server = await _servers.getServer(track.serverId);
    if (server == null) {
      throw StateError('missing server');
    }
    final password = await _servers.passwordFor(server.id);
    final dir = await _dir();
    final safeName =
        '${track.serverId}_${p.basename(track.path).replaceAll(RegExp(r'[^\w\.\-]'), '_')}';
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

    if (ModuleTranscoder.needsTranscode(track.path)) {
      final wav = await ModuleTranscoder.toWav(file);
      _ready[_key(track)] = wav.path;
      return wav;
    }

    _ready[_key(track)] = file.path;
    return file;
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
