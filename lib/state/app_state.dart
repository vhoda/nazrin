import 'package:material_ui/material_ui.dart';

import '../data/history_repository.dart';
import '../data/server_repository.dart';
import '../models/playback_event.dart';
import '../models/server_config.dart';
import '../services/ftp_browser_service.dart';
import '../services/https_library_service.dart';
import '../services/local_browser_service.dart';
import '../services/smb_browser_service.dart';

class AppState extends ChangeNotifier {
  AppState({
    ServerRepository? servers,
    HistoryRepository? history,
    SmbBrowserService? smb,
    FtpBrowserService? ftp,
    LocalBrowserService? local,
    HttpsLibraryService? https,
  })  : _servers = servers ?? ServerRepository(),
        _history = history ?? HistoryRepository(),
        _smb = smb ?? SmbBrowserService(),
        _ftp = ftp ?? FtpBrowserService(),
        _local = local ?? LocalBrowserService(),
        _https = https ?? HttpsLibraryService();

  final ServerRepository _servers;
  final HistoryRepository _history;
  final SmbBrowserService _smb;
  final FtpBrowserService _ftp;
  final LocalBrowserService _local;
  final HttpsLibraryService _https;

  List<ServerConfig> servers = [];
  List<PlaybackEvent> recent = [];
  List<PlaybackEvent> continueListening = [];
  bool loading = true;
  String? errorMessage;

  ServerRepository get serverRepository => _servers;
  HistoryRepository get historyRepository => _history;
  SmbBrowserService get smb => _smb;
  FtpBrowserService get ftp => _ftp;
  LocalBrowserService get local => _local;
  HttpsLibraryService get https => _https;

  Future<void> bootstrap() async {
    loading = true;
    errorMessage = null;
    notifyListeners();
    try {
      await refresh();
    } catch (error) {
      errorMessage = '$error';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    servers = await _servers.listServers();
    recent = await _history.recent();
    continueListening = await _history.continueListening();
    notifyListeners();
  }

  Future<void> clearHistory() async {
    await _history.clear();
    recent = [];
    continueListening = [];
    notifyListeners();
  }

  Future<String> passwordFor(ServerConfig server) {
    return _servers.passwordFor(server.id);
  }

  Future<void> testServer(ServerConfig server, String password) async {
    if (server.isLocal) {
      await _local.testFolder(server.localRootPath, server: server);
      return;
    }
    if (server.isHttps) {
      await _https.testConnection(server: server, password: password);
      return;
    }
    if (server.isSmb) {
      await _smb.testConnection(server: server, password: password);
    } else {
      await _ftp.testConnection(server: server, password: password);
    }
  }
}
