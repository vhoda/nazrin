import 'dart:io';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/server_repository.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import 'audio_extensions.dart';
import 'ftp_browser_service.dart';

class CoverArtService {
  CoverArtService({
    ServerRepository? servers,
    FtpBrowserService? ftp,
  })  : _servers = servers ?? ServerRepository(),
        _ftp = ftp ?? FtpBrowserService();

  final ServerRepository _servers;
  final FtpBrowserService _ftp;
  final Map<String, Uint8List?> _memory = {};

  String _key(String serverId, String folderPath) => '$serverId::$folderPath';

  Future<Uint8List?> coverForTrack(TrackItem track) {
    final folder = parentRemotePath(track.path);
    return coverForFolder(
      serverId: track.serverId,
      folderPath: folder,
      share: track.share,
    );
  }

  Future<Uint8List?> coverForFolder({
    required String serverId,
    required String folderPath,
    String? share,
  }) async {
    final key = _key(serverId, folderPath);
    if (_memory.containsKey(key)) return _memory[key];

    final server = await _servers.getServer(serverId);
    if (server == null) {
      _memory[key] = null;
      return null;
    }
    final password = await _servers.passwordFor(serverId);
    final dir = await getTemporaryDirectory();
    final cacheDir = Directory(p.join(dir.path, 'nazrin_covers'));
    await cacheDir.create(recursive: true);

    for (final name in coverNames) {
      final remote = joinRemotePath(folderPath, name);
      final local = File(
        p.join(
          cacheDir.path,
          '${serverId}_${remote.hashCode.abs()}_$name',
        ),
      );
      try {
        if (!await local.exists() || await local.length() == 0) {
          if (server.protocol == ServerProtocol.smb) {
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
        }
        if (await local.exists() && await local.length() > 0) {
          final bytes = await local.readAsBytes();
          _memory[key] = bytes;
          return bytes;
        }
      } catch (_) {
        // try next cover name
      }
    }

    _memory[key] = null;
    return null;
  }
}
