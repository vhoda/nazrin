import 'dart:io';

import '../data/server_repository.dart';
import '../models/server_config.dart';
import 'ios_local_folder.dart';
import 'local_browser_service.dart';

/// Ensures iOS security-scoped access (or Android SAF) before FS ops.
class LocalAccess {
  LocalAccess._();

  static final ServerRepository _servers = ServerRepository();

  /// Starts scoped access for a local library. No-op on Android/file paths.
  static Future<void> ensureForLibrary(ServerConfig server) async {
    if (!server.isLocal || !Platform.isIOS) return;
    final bookmark = await _servers.passwordFor(server.id);
    if (bookmark.trim().isEmpty) {
      throw StateError(
        'Sin permiso iOS para esta carpeta. Volvé a agregarla desde Files.',
      );
    }
    final started = await IosLocalFolder.startAccess(bookmark);
    if (started == null) {
      throw StateError(
        'iOS negó el acceso a la carpeta. Volvé a elegirla en Bibliotecas.',
      );
    }
    if (started.bookmark != bookmark) {
      await _servers.saveServer(
        existing: server,
        name: server.name,
        protocol: server.protocol,
        host: started.path.isNotEmpty ? started.path : server.host,
        port: 0,
        username: '',
        password: started.bookmark,
      );
    } else if (started.path.isNotEmpty && started.path != server.host) {
      await _servers.saveServer(
        existing: server,
        name: server.name,
        protocol: server.protocol,
        host: started.path,
        port: 0,
        username: '',
        password: bookmark,
      );
    }
  }

  static Future<void> ensureForServerId(String serverId) async {
    final server = await _servers.getServer(serverId);
    if (server == null || !server.isLocal) return;
    await ensureForLibrary(server);
  }

  static Future<void> ensureForPath(String path) async {
    if (!Platform.isIOS || isContentUri(path)) return;
    final servers = await _servers.listServers();
    for (final server in servers.where((s) => s.isLocal)) {
      final root = server.localRootPath;
      if (path == root || path.startsWith('$root/')) {
        await ensureForLibrary(server);
        return;
      }
    }
  }
}
