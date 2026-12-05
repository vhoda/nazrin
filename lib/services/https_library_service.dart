import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/remote_entry.dart';
import '../models/server_config.dart';

/// Client for Nazrin HTTPS cloud libraries (fuckspotify / backoffice).
class HttpsLibraryService {
  HttpsLibraryService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Uri _uri(ServerConfig server, String path, [Map<String, String>? query]) {
    final base = server.httpsBaseUrl;
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$base$normalized').replace(queryParameters: query);
  }

  Map<String, String> _headers(String? apiKey) {
    final h = <String, String>{'Accept': 'application/json'};
    final key = apiKey?.trim() ?? '';
    if (key.isNotEmpty) {
      h['Authorization'] = 'Bearer $key';
      h['X-Nazrin-Key'] = key;
    }
    return h;
  }

  Future<void> testConnection({
    required ServerConfig server,
    required String password,
  }) async {
    final res = await _client
        .get(_uri(server, '/v1/health'), headers: _headers(password))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('HTTPS ${res.statusCode}: ${res.body}');
    }
  }

  Future<List<RemoteEntry>> listDirectory({
    required ServerConfig server,
    required String password,
    required String path,
  }) async {
    final res = await _client
        .get(
          _uri(server, '/v1/library/browse', {'path': path}),
          headers: _headers(password),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Browse failed (${res.statusCode})');
    }
    final raw = jsonDecode(res.body);
    final list = raw is Map && raw['entries'] is List
        ? raw['entries'] as List
        : (raw is List ? raw : const []);
    final out = <RemoteEntry>[];
    for (final item in list) {
      if (item is! Map) continue;
      final name = '${item['name'] ?? item['title'] ?? 'item'}';
      final entryPath = '${item['path'] ?? item['id'] ?? ''}';
      if (entryPath.isEmpty) continue;
      final isDir =
          item['is_directory'] == true || item['type'] == 'dir';
      final isAudio = !isDir &&
          (item['is_audio'] == true ||
              item['type'] == 'track' ||
              item['type'] == 'audio');
      final title = item['title']?.toString();
      final artist = item['artist']?.toString();
      final album = item['album']?.toString();
      out.add(
        RemoteEntry(
          name: name,
          path: entryPath,
          kind: isDir
              ? RemoteEntryKind.directory
              : (isAudio ? RemoteEntryKind.audio : RemoteEntryKind.other),
          size: (item['size'] as num?)?.toInt() ?? 0,
          title: (title != null && title.trim().isNotEmpty) ? title.trim() : null,
          artist:
              (artist != null && artist.trim().isNotEmpty) ? artist.trim() : null,
          album: (album != null && album.trim().isNotEmpty) ? album.trim() : null,
        ),
      );
    }
    return out;
  }

  /// Direct stream URL for mpv (Opus preferred on the server).
  Uri streamUri({
    required ServerConfig server,
    required String trackPathOrId,
    String? password,
  }) {
    final id = trackPathOrId.startsWith('/')
        ? trackPathOrId.substring(1)
        : trackPathOrId;
    final q = <String, String>{};
    final key = password?.trim() ?? '';
    if (key.isNotEmpty) q['key'] = key;
    return _uri(server, '/v1/library/tracks/$id/stream', q.isEmpty ? null : q);
  }

  Uri coverUri({
    required ServerConfig server,
    required String trackPathOrId,
    String? password,
  }) {
    final id = trackPathOrId.startsWith('/')
        ? trackPathOrId.substring(1)
        : trackPathOrId;
    final q = <String, String>{};
    final key = password?.trim() ?? '';
    if (key.isNotEmpty) q['key'] = key;
    return _uri(server, '/v1/library/tracks/$id/cover', q.isEmpty ? null : q);
  }

  Future<List<int>?> fetchCoverBytes({
    required ServerConfig server,
    required String trackPathOrId,
    String? password,
  }) async {
    final res = await _client
        .get(
          coverUri(
            server: server,
            trackPathOrId: trackPathOrId,
            password: password,
          ),
          headers: _headers(password),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    if (res.bodyBytes.isEmpty) return null;
    return res.bodyBytes;
  }
}
