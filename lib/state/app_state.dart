import 'package:material_ui/material_ui.dart';

import '../data/history_repository.dart';
import '../data/library_store.dart';
import '../data/server_repository.dart';
import '../models/playback_event.dart';
import '../models/playlist.dart';
import '../models/saved_track.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/ftp_browser_service.dart';
import '../services/https_library_service.dart';
import '../services/local_browser_service.dart';
import '../services/smb_browser_service.dart';

class AppState extends ChangeNotifier {
  AppState({
    ServerRepository? servers,
    HistoryRepository? history,
    LibraryStore? library,
    SmbBrowserService? smb,
    FtpBrowserService? ftp,
    LocalBrowserService? local,
    HttpsLibraryService? https,
  })  : _servers = servers ?? ServerRepository(),
        _history = history ?? HistoryRepository(),
        _library = library ?? LibraryStore(),
        _smb = smb ?? SmbBrowserService(),
        _ftp = ftp ?? FtpBrowserService(),
        _local = local ?? LocalBrowserService(),
        _https = https ?? HttpsLibraryService();

  final ServerRepository _servers;
  final HistoryRepository _history;
  final LibraryStore _library;
  final SmbBrowserService _smb;
  final FtpBrowserService _ftp;
  final LocalBrowserService _local;
  final HttpsLibraryService _https;

  List<ServerConfig> servers = [];
  List<PlaybackEvent> recent = [];
  List<PlaybackEvent> continueListening = [];
  List<SavedTrack> liked = [];
  List<PlaylistInfo> playlists = [];
  Set<String> likedKeys = {};
  bool loading = true;
  String? errorMessage;

  ServerRepository get serverRepository => _servers;
  HistoryRepository get historyRepository => _history;
  LibraryStore get libraryStore => _library;
  SmbBrowserService get smb => _smb;
  FtpBrowserService get ftp => _ftp;
  LocalBrowserService get local => _local;
  HttpsLibraryService get https => _https;

  bool isLiked(String serverId, String path) =>
      likedKeys.contains('$serverId|$path');

  bool isTrackLiked(TrackItem track) => isLiked(track.serverId, track.path);

  ServerConfig? serverById(String id) {
    for (final server in servers) {
      if (server.id == id) return server;
    }
    return null;
  }

  TrackItem? resolveSavedTrack(SavedTrack saved) {
    final server = serverById(saved.serverId);
    if (server == null) return null;
    return saved.toTrackItem(
      protocolOverride: server.protocol,
      shareOverride: server.share ?? saved.share,
    );
  }

  List<TrackItem> resolveSavedTracks(List<SavedTrack> saved) {
    final tracks = <TrackItem>[];
    for (final item in saved) {
      final track = resolveSavedTrack(item);
      if (track != null) tracks.add(track);
    }
    return tracks;
  }

  TrackItem trackFromEvent(PlaybackEvent event) {
    final server = serverById(event.serverId);
    return TrackItem(
      id: '${event.serverId}:${event.trackPath}',
      serverId: event.serverId,
      protocol: server?.protocol ?? ServerProtocol.local,
      title: event.title,
      path: event.trackPath,
      artist: event.artist,
      album: event.album,
      share: server?.share,
    );
  }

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
    await _reloadLibrary();
    notifyListeners();
  }

  Future<void> _reloadLibrary() async {
    liked = await _library.listLiked();
    likedKeys = {for (final track in liked) track.key};
    playlists = await _library.listPlaylists();
  }

  Future<bool> toggleLike(TrackItem track) async {
    final nowLiked = await _library.toggleLike(track);
    await _reloadLibrary();
    notifyListeners();
    return nowLiked;
  }

  Future<PlaylistInfo> createPlaylist(String name) async {
    final created = await _library.createPlaylist(name);
    await _reloadLibrary();
    notifyListeners();
    return created;
  }

  Future<void> renamePlaylist(String id, String name) async {
    await _library.renamePlaylist(id, name);
    await _reloadLibrary();
    notifyListeners();
  }

  Future<void> deletePlaylist(String id) async {
    await _library.deletePlaylist(id);
    await _reloadLibrary();
    notifyListeners();
  }

  Future<List<SavedTrack>> playlistTracks(String playlistId) {
    return _library.playlistTracks(playlistId);
  }

  Future<bool> addToPlaylist(String playlistId, TrackItem track) async {
    final added = await _library.addToPlaylist(playlistId, track);
    await _reloadLibrary();
    notifyListeners();
    return added;
  }

  Future<void> removeFromPlaylist(
    String playlistId,
    String serverId,
    String path,
  ) async {
    await _library.removeFromPlaylist(playlistId, serverId, path);
    await _reloadLibrary();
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
