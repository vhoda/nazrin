import 'package:dart_smb2/dart_smb2.dart';

import '../models/remote_entry.dart';
import '../models/server_config.dart';
import 'audio_extensions.dart';

class SmbBrowserService {
  Future<List<String>> listShares({
    required ServerConfig server,
    required String password,
  }) async {
    final shares = await Smb2Pool.listSharesOn(
      host: server.host,
      user: server.username.isEmpty ? null : server.username,
      password: password,
      domain: '',
    );
    return shares
        .where((share) => share.isDisk && !share.isHidden)
        .map((share) => share.name)
        .toList()
      ..sort();
  }

  Future<List<RemoteEntry>> listDirectory({
    required ServerConfig server,
    required String password,
    required String share,
    String path = '',
  }) async {
    final pool = await Smb2Pool.connect(
      host: server.host,
      share: share,
      user: server.username.isEmpty ? null : server.username,
      password: password,
      workers: 2,
    );
    try {
      final entries = await pool.listDirectory(path);
      final mapped = <RemoteEntry>[];
      for (final entry in entries) {
        if (entry.name == '.' || entry.name == '..') continue;
        if (entry.stat.isHidden) continue;
        final fullPath = joinRemotePath(path, entry.name);
        final kind = entry.isDirectory
            ? RemoteEntryKind.directory
            : isCoverFile(entry.name)
                ? RemoteEntryKind.cover
                : isAudioFile(entry.name)
                    ? RemoteEntryKind.audio
                    : RemoteEntryKind.other;
        if (kind == RemoteEntryKind.other) continue;
        mapped.add(
          RemoteEntry(
            name: entry.name,
            path: fullPath,
            kind: kind,
            size: entry.size,
            modified: entry.stat.modified,
          ),
        );
      }
      mapped.sort((a, b) {
        if (a.isDirectory != b.isDirectory) {
          return a.isDirectory ? -1 : 1;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return mapped;
    } finally {
      await pool.disconnect();
    }
  }

  Future<void> testConnection({
    required ServerConfig server,
    required String password,
  }) async {
    if (server.share == null || server.share!.isEmpty) {
      final shares = await listShares(server: server, password: password);
      if (shares.isEmpty) {
        throw StateError('No se encontraron carpetas compartidas.');
      }
      return;
    }
    await listDirectory(
      server: server,
      password: password,
      share: server.share!,
      path: server.initialPath,
    );
  }
}
