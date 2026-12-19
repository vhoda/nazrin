import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/remote_entry.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import 'audio_extensions.dart';

/// Client for Nazrin HTTPS cloud libraries (fuckspotify / backoffice).
/// Auth: username + password (HTTP Basic). No API keys.
class HttpsLibraryService {
  HttpsLibraryService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Uri _uri(ServerConfig server, String path, [Map<String, String>? query]) {
    final base = server.httpsBaseUrl;
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$base$normalized').replace(queryParameters: query);
  }

  /// Stream/cover URLs for mpv — Basic auth in the URL (mpv has no custom headers).
  Uri _mediaUri(
    ServerConfig server,
    String path, {
    required String password,
  }) {
    final host = server.httpsBaseUrl.replaceFirst(RegExp(r'^https://'), '');
    final user = Uri.encodeComponent(server.username.trim());
    final pass = Uri.encodeComponent(password);
    final normalized = path.startsWith('/') ? path : '/$path';
    final auth = (user.isEmpty && pass.isEmpty) ? '' : '$user:$pass@';
    return Uri.parse('https://$auth$host$normalized');
  }

  Map<String, String> _headers(ServerConfig server, String password) {
    final h = <String, String>{'Accept': 'application/json'};
    final user = server.username.trim();
    final pass = password;
    if (user.isEmpty && pass.isEmpty) return h;
    final token = base64Encode(utf8.encode('$user:$pass'));
    h['Authorization'] = 'Basic $token';
    return h;
  }

  String _trackId(String trackPathOrId) {
    return trackPathOrId.startsWith('/')
        ? trackPathOrId.substring(1)
        : trackPathOrId;
  }

  Future<void> testConnection({
    required ServerConfig server,
    required String password,
  }) async {
    if (server.username.trim().isEmpty) {
      throw StateError('Usuario requerido');
    }
    if (password.isEmpty) {
      throw StateError('Contraseña requerida');
    }
    final res = await _client
        .get(
          _uri(server, '/v1/health'),
          headers: _headers(server, password),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw StateError('Usuario o contraseña incorrectos');
    }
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
          headers: _headers(server, password),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw StateError('Usuario o contraseña incorrectos');
    }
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
      final coverRaw = item['cover_url'] ?? item['coverUrl'];
      final coverUrl = coverRaw?.toString().trim();
      final durationRaw = item['duration_ms'] ?? item['durationMs'];
      final durationMs = durationRaw is num
          ? durationRaw.toInt()
          : int.tryParse('$durationRaw');
      out.add(
        RemoteEntry(
          name: name,
          path: entryPath,
          kind: isDir
              ? RemoteEntryKind.directory
              : (isAudio ? RemoteEntryKind.audio : RemoteEntryKind.other),
          size: (item['size'] as num?)?.toInt() ?? 0,
          title:
              (title != null && title.trim().isNotEmpty) ? title.trim() : null,
          artist: (artist != null && artist.trim().isNotEmpty)
              ? artist.trim()
              : null,
          album:
              (album != null && album.trim().isNotEmpty) ? album.trim() : null,
          durationMs: (durationMs != null && durationMs > 0) ? durationMs : null,
          coverUrl: (coverUrl != null && coverUrl.startsWith('https://'))
              ? coverUrl
              : null,
        ),
      );
    }
    return out;
  }

  /// Direct stream URL for mpv (Opus preferred on the server).
  Uri streamUri({
    required ServerConfig server,
    required String trackPathOrId,
    required String password,
  }) {
    final id = _trackId(trackPathOrId);
    return _mediaUri(
      server,
      '/v1/library/tracks/$id/stream',
      password: password,
    );
  }

  /// Public cover URL (no Basic). Prefer API `cover_url` when present.
  Uri coverUri({
    required ServerConfig server,
    required String trackPathOrId,
    String? coverUrl,
    String? password,
  }) {
    final explicit = coverUrl?.trim();
    if (explicit != null && explicit.startsWith('https://')) {
      return Uri.parse(explicit);
    }
    return Uri.parse(
      publicCoverUrl(server: server, trackPathOrId: trackPathOrId),
    );
  }

  /// `https://{host}/v1/public/covers/{id}` — anonymous GET for Discord / UI.
  String publicCoverUrl({
    required ServerConfig server,
    required String trackPathOrId,
  }) {
    final id = _trackId(trackPathOrId);
    return _uri(server, '/v1/public/covers/$id').toString();
  }

  /// Fetch cover bytes without Authorization (public covers).
  Future<List<int>?> fetchCoverBytes({
    required ServerConfig server,
    required String trackPathOrId,
    String? coverUrl,
    String? password,
  }) async {
    final uri = coverUri(
      server: server,
      trackPathOrId: trackPathOrId,
      coverUrl: coverUrl,
    );
    final res = await _client.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    if (res.bodyBytes.isEmpty) return null;
    return res.bodyBytes;
  }

  /// Prefetch a stream head via Range so skip → play is faster.
  /// Drains the body without retaining it in a single [Uint8List].
  Future<void> warmStream({
    required ServerConfig server,
    required String trackPathOrId,
    required String password,
    int bytes = 524288,
  }) async {
    final id = _trackId(trackPathOrId);
    final end = bytes < 1 ? 0 : bytes - 1;
    final req = http.Request(
      'GET',
      _uri(server, '/v1/library/tracks/$id/stream'),
    );
    req.headers.addAll(_headers(server, password));
    req.headers['Range'] = 'bytes=0-$end';
    final streamed =
        await _client.send(req).timeout(const Duration(seconds: 20));
    // Discard chunks — do not build bodyBytes (was retaining MBs each tick).
    await streamed.stream.drain<void>();
  }

  /// Listening / scrobble — same Basic auth as the library.
  Future<void> postPlay({
    required ServerConfig server,
    required String password,
    required String clientEventId,
    required String deviceId,
    required TrackItem track,
    required int listenedMs,
    required int progressMs,
    required DateTime playedAt,
    required String serverName,
    required String host,
    bool shuffle = false,
    String loopMode = 'off',
    String source = 'folder',
    int? durationMs,
  }) async {
    final path = track.path;
    final fmt = extensionOf(path);
    final body = <String, Object?>{
      'client_event_id': clientEventId,
      'device_id': deviceId,
      'played_at': playedAt.toUtc().toIso8601String(),
      'listened_ms': listenedMs,
      'progress_ms': progressMs,
      'source': source,
      'shuffle': shuffle,
      'loop_mode': loopMode,
      'track': {
        'server_id': track.serverId,
        'server_name': serverName,
        'protocol': track.protocol.name,
        'host': host,
        'path': path,
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'format': fmt.isEmpty ? null : fmt,
        'duration_ms': durationMs,
        'is_module': needsWavTranscode(path),
      },
    };
    final res = await _client
        .post(
          _uri(server, '/v1/plays'),
          headers: {
            ..._headers(server, password),
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw StateError('Usuario o contraseña incorrectos');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Scrobble ${res.statusCode}: ${res.body}');
    }
  }

  Future<void> upsertDevice({
    required ServerConfig server,
    required String password,
    required String deviceId,
  }) async {
    final platform = Platform.isIOS
        ? 'ios'
        : (Platform.isAndroid ? 'android' : 'other');
    final res = await _client
        .post(
          _uri(server, '/v1/devices/upsert'),
          headers: {
            ..._headers(server, password),
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'device_id': deviceId,
            'platform': platform,
            'app_version': '1.3.15+30',
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      // Non-fatal — plays can still succeed without device upsert.
    }
  }
}
