import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:saf/saf.dart';

import '../data/server_repository.dart';
import '../models/server_config.dart';
import 'ios_local_folder.dart';

/// Picks a device folder (Files / On My iPhone / Android SAF) and saves it
/// as a [ServerProtocol.local] library entry.
class LocalFolderPicker {
  LocalFolderPicker({ServerRepository? servers})
      : _servers = servers ?? ServerRepository();

  final ServerRepository _servers;

  Future<ServerConfig?> pickAndSave({ServerConfig? existing}) async {
    late final String root;
    late final String displayName;
    var bookmark = '';

    if (Platform.isAndroid) {
      final dir = await Saf().pickDirectory(persistablePermission: true);
      if (dir == null) return null;
      root = dir.uri;
      displayName = dir.name.trim().isEmpty ? 'Local' : dir.name.trim();
    } else if (Platform.isIOS) {
      final picked = await IosLocalFolder.pickDirectory();
      if (picked == null) return null;
      root = picked.path;
      displayName = picked.name;
      bookmark = picked.bookmark;
    } else {
      final uri = await FilePicker.pickDirectory(dialogTitle: 'Nazrin');
      if (uri == null) return null;
      if (uri.scheme == 'file') {
        root = uri.toFilePath();
        final base = p.basename(root);
        displayName = base.isEmpty ? 'Local' : base;
      } else {
        root = uri.toString();
        final base = p.basename(uri.path);
        displayName = base.isEmpty ? 'Local' : base;
      }
    }

    final cleaned = root.trim();
    if (cleaned.isEmpty) return null;

    final name = (existing?.name.trim().isNotEmpty == true)
        ? existing!.name.trim()
        : displayName;

    return _servers.saveServer(
      existing: existing,
      name: name,
      protocol: ServerProtocol.local,
      host: cleaned,
      port: 0,
      username: '',
      // iOS: security-scoped bookmark lives in the credentials slot.
      password: bookmark,
      share: null,
      initialPath: '',
    );
  }
}
