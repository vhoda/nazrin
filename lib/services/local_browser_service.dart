import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:saf/saf.dart';

import '../models/remote_entry.dart';
import '../models/server_config.dart';
import 'audio_extensions.dart';
import 'local_access.dart';

bool isContentUri(String path) => path.startsWith('content://');

/// Browses folders on device storage (Files / On My iPhone / Android SAF).
class LocalBrowserService {
  Future<void> testFolder(String path, {ServerConfig? server}) async {
    if (server != null) {
      await LocalAccess.ensureForLibrary(server);
    } else {
      await LocalAccess.ensureForPath(path);
    }
    if (isContentUri(path)) {
      if (!Platform.isAndroid) {
        throw StateError('URI content:// solo en Android');
      }
      await Saf().list(path);
      return;
    }
    final dir = Directory(path);
    if (!await dir.exists()) {
      throw StateError('Carpeta no encontrada o sin acceso: $path');
    }
  }

  Future<List<RemoteEntry>> listDirectory({
    required String rootPath,
    String path = '',
    ServerConfig? server,
  }) async {
    if (server != null) {
      await LocalAccess.ensureForLibrary(server);
    } else {
      await LocalAccess.ensureForPath(path.trim().isEmpty ? rootPath : path);
    }
    final target = path.trim().isEmpty ? rootPath : path;
    if (isContentUri(rootPath) || isContentUri(target)) {
      return _listSaf(target);
    }
    return _listFileSystem(target);
  }

  Future<List<RemoteEntry>> _listSaf(String dirUri) async {
    if (!Platform.isAndroid) {
      throw StateError('Carpetas SAF solo en Android');
    }
    final children = await Saf().list(dirUri);
    final entries = <RemoteEntry>[];
    for (final child in children) {
      final name = child.name;
      if (name.isEmpty || name.startsWith('.')) continue;
      if (child.isDir) {
        entries.add(
          RemoteEntry(
            name: name,
            path: child.uri,
            kind: RemoteEntryKind.directory,
          ),
        );
        continue;
      }
      if (isCoverFile(name)) {
        entries.add(
          RemoteEntry(
            name: name,
            path: child.uri,
            kind: RemoteEntryKind.cover,
            size: child.length < 0 ? 0 : child.length,
          ),
        );
        continue;
      }
      if (!isAudioFile(name)) continue;
      entries.add(
        RemoteEntry(
          name: name,
          path: child.uri,
          kind: RemoteEntryKind.audio,
          size: child.length < 0 ? 0 : child.length,
        ),
      );
    }
    _sort(entries);
    return entries;
  }

  Future<List<RemoteEntry>> _listFileSystem(String target) async {
    final dir = Directory(target);
    if (!await dir.exists()) {
      throw StateError('Carpeta no encontrada o sin acceso: $target');
    }

    final entries = <RemoteEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (name.isEmpty || name.startsWith('.')) continue;

      if (entity is Directory) {
        entries.add(
          RemoteEntry(
            name: name,
            path: entity.path,
            kind: RemoteEntryKind.directory,
          ),
        );
        continue;
      }
      if (entity is! File) continue;

      if (isCoverFile(name)) {
        entries.add(
          RemoteEntry(
            name: name,
            path: entity.path,
            kind: RemoteEntryKind.cover,
            size: await entity.length(),
            modified: await entity.lastModified(),
          ),
        );
        continue;
      }
      if (!isAudioFile(name)) continue;

      entries.add(
        RemoteEntry(
          name: name,
          path: entity.path,
          kind: RemoteEntryKind.audio,
          size: await entity.length(),
          modified: await entity.lastModified(),
        ),
      );
    }
    _sort(entries);
    return entries;
  }

  void _sort(List<RemoteEntry> entries) {
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }
}
