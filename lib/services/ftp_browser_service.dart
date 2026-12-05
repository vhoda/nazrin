import 'dart:io';

import 'package:ftpconnect/ftpconnect.dart';

import '../models/remote_entry.dart';
import '../models/server_config.dart';
import 'audio_extensions.dart';

class FtpBrowserService {
  FileTransferClient _clientFor(ServerConfig server, String password) {
    switch (server.protocol) {
      case ServerProtocol.sftp:
        return SFTPConnect(
          server.host,
          port: server.port,
          user: server.username.isEmpty ? 'anonymous' : server.username,
          pass: password,
          timeout: 20,
        );
      case ServerProtocol.ftps:
        return FTPConnect(
          server.host,
          port: server.port,
          user: server.username.isEmpty ? 'anonymous' : server.username,
          pass: password,
          securityType: SecurityType.ftps,
          timeout: 20,
        );
      case ServerProtocol.ftp:
        return FTPConnect(
          server.host,
          port: server.port,
          user: server.username.isEmpty ? 'anonymous' : server.username,
          pass: password,
          securityType: SecurityType.ftp,
          timeout: 20,
        );
      case ServerProtocol.smb:
        throw StateError('Usa el navegador SMB para este servidor.');
      case ServerProtocol.local:
        throw StateError('Usa el navegador local para esta carpeta.');
      case ServerProtocol.https:
        throw StateError('Usa el navegador HTTPS para este servidor.');
    }
  }

  Future<T> _withClient<T>({
    required ServerConfig server,
    required String password,
    required Future<T> Function(FileTransferClient client) action,
  }) async {
    final client = _clientFor(server, password);
    await client.connect();
    try {
      return await action(client);
    } finally {
      try {
        await client.disconnect();
      } catch (_) {}
    }
  }

  Future<List<RemoteEntry>> listDirectory({
    required ServerConfig server,
    required String password,
    String path = '',
  }) {
    return _withClient(
      server: server,
      password: password,
      action: (client) async {
        final target = path.isEmpty ? '/' : path;
        if (target != '/' && target.isNotEmpty) {
          await client.changeDirectory(target);
        }
        final entries = await client.listDirectoryContent();
        final mapped = <RemoteEntry>[];
        for (final entry in entries) {
          if (entry.name == '.' || entry.name == '..') continue;
          final fullPath = joinRemotePath(path, entry.name);
          if (isCoverFile(entry.name)) continue;
          final kind = entry.type == FTPEntryType.dir
              ? RemoteEntryKind.directory
              : isAudioFile(entry.name)
                  ? RemoteEntryKind.audio
                  : RemoteEntryKind.other;
          if (kind == RemoteEntryKind.other) continue;
          mapped.add(
            RemoteEntry(
              name: entry.name,
              path: fullPath,
              kind: kind,
              size: entry.size ?? 0,
              modified: entry.modifyTime,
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
      },
    );
  }

  Future<void> testConnection({
    required ServerConfig server,
    required String password,
  }) {
    return listDirectory(
      server: server,
      password: password,
      path: server.initialPath,
    );
  }

  Future<File> downloadFile({
    required ServerConfig server,
    required String password,
    required String remotePath,
    required File localFile,
  }) {
    return _withClient(
      server: server,
      password: password,
      action: (client) async {
        await localFile.parent.create(recursive: true);
        final ok = await client.downloadFile(remotePath, localFile);
        if (!ok) {
          throw StateError('No se pudo descargar el archivo.');
        }
        return localFile;
      },
    );
  }
}
