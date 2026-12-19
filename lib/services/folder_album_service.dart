import 'dart:async';
import 'dart:typed_data';

import '../models/remote_entry.dart';
import '../models/server_config.dart';
import '../state/app_state.dart';
import 'cover_art_service.dart';

/// Detects album folders and resolves a cover path (self or one level down).
class FolderAlbumService {
  FolderAlbumService(this._state);

  final AppState _state;
  static const int _maxParallel = 2;

  static bool isAlbumFolder(List<RemoteEntry> children) {
    final hasAudio = children.any((e) => e.isAudio);
    final hasCover = children.any((e) => e.isCover);
    return hasAudio || hasCover;
  }

  Future<List<RemoteEntry>> listChildren({
    required ServerConfig server,
    required String? share,
    required String path,
    required String password,
  }) async {
    if (server.isLocal) {
      return _state.local.listDirectory(
        rootPath: server.localRootPath,
        path: path,
        server: server,
      );
    }
    if (server.isHttps) {
      return _state.https.listDirectory(
        server: server,
        password: password,
        path: path,
      );
    }
    if (server.isSmb) {
      if (share == null || share.isEmpty) return const [];
      return _state.smb.listDirectory(
        server: server,
        password: password,
        share: share,
        path: path,
      );
    }
    return _state.ftp.listDirectory(
      server: server,
      password: password,
      path: path,
    );
  }

  /// Resolves the folder path whose cover should be shown for [dir].
  /// Prefers the directory itself when it is an album; otherwise the first
  /// child album (alphabetical) that yields cover art.
  Future<String?> coverFolderPathForDirectory({
    required ServerConfig server,
    required String? share,
    required RemoteEntry dir,
    required String password,
  }) async {
    try {
      final children = await listChildren(
        server: server,
        share: share,
        path: dir.path,
        password: password,
      );
      if (isAlbumFolder(children)) return dir.path;

      final nestedDirs = children.where((e) => e.isDirectory).toList();
      for (final child in nestedDirs) {
        final grand = await listChildren(
          server: server,
          share: share,
          path: child.path,
          password: password,
        );
        if (isAlbumFolder(grand)) return child.path;
      }
    } catch (_) {}
    return null;
  }

  /// Prefetches covers for directories in [entries] with a concurrency cap.
  Future<Map<String, Uint8List?>> prefetchDirectoryCovers({
    required ServerConfig server,
    required String? share,
    required List<RemoteEntry> entries,
    required String password,
    void Function(String dirPath, Uint8List? bytes)? onEach,
  }) async {
    final dirs = entries.where((e) => e.isDirectory).toList();
    final out = <String, Uint8List?>{};
    var cursor = 0;

    Future<void> worker() async {
      while (true) {
        final i = cursor++;
        if (i >= dirs.length) return;
        final dir = dirs[i];
        Uint8List? bytes;
        try {
          final coverPath = await coverFolderPathForDirectory(
            server: server,
            share: share,
            dir: dir,
            password: password,
          );
          if (coverPath != null) {
            bytes = await CoverArtService.instance.coverForFolder(
              serverId: server.id,
              folderPath: coverPath,
              share: share,
            );
          }
        } catch (_) {
          bytes = null;
        }
        out[dir.path] = bytes;
        onEach?.call(dir.path, bytes);
      }
    }

    if (dirs.isEmpty) return out;
    final n = _maxParallel.clamp(1, dirs.length);
    await Future.wait(List.generate(n, (_) => worker()));
    return out;
  }
}
