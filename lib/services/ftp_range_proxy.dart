import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ftpconnect/ftpconnect.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/server_config.dart';
import 'ftp_browser_service.dart';

/// Local HTTP proxy that serves FTP/SFTP files to the audio engine.
///
/// Prefers Range requests. If the remote server cannot seek, the file is
/// downloaded to a local cache and served from disk.
class FtpRangeProxy {
  FtpRangeProxy({FtpBrowserService? browser})
      : _browser = browser ?? FtpBrowserService();

  final FtpBrowserService _browser;
  HttpServer? _server;
  final Map<String, _ProxyRoute> _routes = {};
  int _seq = 0;

  Future<void> ensureStarted() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handleRequest);
  }

  int get port => _server?.port ?? 0;

  static const int _maxRoutes = 8;

  Future<Uri> register({
    required ServerConfig server,
    required String password,
    required String remotePath,
    int? knownSize,
  }) async {
    await ensureStarted();
    // Reuse an existing route for the same remote file.
    for (final entry in _routes.entries) {
      final r = entry.value;
      if (r.server.id == server.id && r.remotePath == remotePath) {
        r.password = password;
        if (knownSize != null && knownSize > 0) r.knownSize = knownSize;
        return Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: port,
          path: '/${entry.key}',
        );
      }
    }
    await _pruneRoutes();
    final id = 't${_seq++}';
    _routes[id] = _ProxyRoute(
      server: server,
      password: password,
      remotePath: remotePath,
      knownSize: knownSize,
    );
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: port,
      path: '/$id',
    );
  }

  Future<void> _pruneRoutes() async {
    while (_routes.length >= _maxRoutes) {
      final oldest = _routes.keys.first;
      final route = _routes.remove(oldest);
      final cached = route?.cachedFile;
      if (cached == null) continue;
      try {
        if (await cached.exists()) await cached.delete();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
    _routes.clear();
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final id = request.uri.pathSegments.isEmpty
        ? ''
        : request.uri.pathSegments.first;
    final route = _routes[id];
    if (route == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    try {
      if (route.server.protocol == ServerProtocol.sftp) {
        await _serveSftp(request, route);
      } else {
        await _serveFtp(request, route);
      }
    } catch (_) {
      try {
        final file = await _ensureCached(route);
        await _serveFile(request, file);
      } catch (error) {
        request.response.statusCode = HttpStatus.badGateway;
        request.response.write('Error de red: $error');
        await request.response.close();
      }
    }
  }

  Future<void> _serveFtp(HttpRequest request, _ProxyRoute route) async {
    final size = route.knownSize ?? await _ftpSize(route);
    route.knownSize = size;
    final range = _parseRange(request.headers.value(HttpHeaders.rangeHeader), size);
    final start = range?.start ?? 0;
    final end = range?.end ?? (size > 0 ? size - 1 : -1);

    final socket = await Socket.connect(route.server.host, route.server.port);
    final session = _FtpSession(socket);
    try {
      await session.readGreeting();
      await session.login(
        route.server.username.isEmpty ? 'anonymous' : route.server.username,
        route.password,
      );
      await session.command('TYPE I');
      if (start > 0) {
        await session.command('REST $start');
      }
      final dataSocket = await session.openPassive();
      final retr = await session.command('RETR ${route.remotePath}', expect: null);
      if (!retr.startsWith('1')) {
        throw StateError('RETR rechazado: $retr');
      }

      request.response.statusCode =
          range == null ? HttpStatus.ok : HttpStatus.partialContent;
      request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      request.response.headers.contentType = ContentType.binary;
      if (size > 0 && end >= start) {
        final length = end - start + 1;
        request.response.contentLength = length;
        if (range != null) {
          request.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/$size',
          );
        }
      }

      var remaining = size > 0 && end >= start ? end - start + 1 : -1;
      await for (final chunk in dataSocket) {
        if (remaining == 0) break;
        if (remaining > 0 && chunk.length > remaining) {
          request.response.add(Uint8List.sublistView(chunk, 0, remaining));
          remaining = 0;
          break;
        }
        request.response.add(chunk);
        if (remaining > 0) remaining -= chunk.length;
      }
      await dataSocket.close();
      await session.readLine();
      await request.response.close();
    } finally {
      await session.close();
    }
  }

  Future<void> _serveSftp(HttpRequest request, _ProxyRoute route) async {
    // SFTP seeks through the cache path for reliability across dartssh2 versions.
    final file = await _ensureCached(route);
    await _serveFile(request, file);
  }

  Future<int> _ftpSize(_ProxyRoute route) async {
    final client = FTPConnect(
      route.server.host,
      port: route.server.port,
      user: route.server.username.isEmpty ? 'anonymous' : route.server.username,
      pass: route.password,
      securityType: route.server.protocol == ServerProtocol.ftps
          ? SecurityType.ftps
          : SecurityType.ftp,
      timeout: 20,
    );
    await client.connect();
    try {
      final size = await client.sizeFile(route.remotePath);
      if (size < 0) return 0;
      return size;
    } finally {
      await client.disconnect();
    }
  }

  Future<File> _ensureCached(_ProxyRoute route) async {
    if (route.cachedFile != null && await route.cachedFile!.exists()) {
      return route.cachedFile!;
    }
    final dir = await getTemporaryDirectory();
    final file = File(
      p.join(
        dir.path,
        'aura_cache',
        '${route.server.id}_${p.basename(route.remotePath)}',
      ),
    );
    await _browser.downloadFile(
      server: route.server,
      password: route.password,
      remotePath: route.remotePath,
      localFile: file,
    );
    route.cachedFile = file;
    return file;
  }

  Future<void> _serveFile(HttpRequest request, File file) async {
    final bytes = await file.readAsBytes();
    final size = bytes.length;
    final range = _parseRange(request.headers.value(HttpHeaders.rangeHeader), size);
    final start = range?.start ?? 0;
    final end = range?.end ?? size - 1;
    request.response.statusCode =
        range == null ? HttpStatus.ok : HttpStatus.partialContent;
    request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    request.response.headers.contentType = ContentType.binary;
    request.response.contentLength = end - start + 1;
    if (range != null) {
      request.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$size',
      );
    }
    request.response.add(Uint8List.sublistView(bytes, start, end + 1));
    await request.response.close();
  }

  _ByteRange? _parseRange(String? header, int size) {
    if (header == null || !header.startsWith('bytes=') || size <= 0) {
      return null;
    }
    final spec = header.substring(6).split(',').first.trim();
    final parts = spec.split('-');
    if (parts.length != 2) return null;
    final start = int.tryParse(parts[0]) ?? 0;
    final end = parts[1].isEmpty ? size - 1 : int.tryParse(parts[1]) ?? size - 1;
    if (start > end || start >= size) return null;
    return _ByteRange(start, end.clamp(0, size - 1));
  }
}

class _ProxyRoute {
  _ProxyRoute({
    required this.server,
    required this.password,
    required this.remotePath,
    this.knownSize,
  });

  final ServerConfig server;
  String password;
  final String remotePath;
  int? knownSize;
  File? cachedFile;
}

class _ByteRange {
  const _ByteRange(this.start, this.end);
  final int start;
  final int end;
}

class _FtpSession {
  _FtpSession(this._socket)
      : _reader = utf8.decoder.bind(_socket);

  final Socket _socket;
  final Stream<String> _reader;
  StreamSubscription<String>? _sub;
  final StringBuffer _buffer = StringBuffer();
  final List<Completer<String>> _waiters = [];

  Future<void> readGreeting() async {
    _listen();
    await readLine();
  }

  void _listen() {
    _sub ??= _reader.listen((chunk) {
      _buffer.write(chunk);
      while (true) {
        final text = _buffer.toString();
        final index = text.indexOf('\n');
        if (index < 0) break;
        final line = text.substring(0, index).trimRight();
        _buffer.clear();
        _buffer.write(text.substring(index + 1));
        if (_isCompleteReply(line) || !_isMultilineContinuation(line)) {
          // Accumulate multiline replies.
        }
        _pendingLines.add(line);
        _flushLines();
      }
    });
  }

  final List<String> _pendingLines = [];
  final StringBuffer _reply = StringBuffer();

  bool _isMultilineContinuation(String line) {
    return line.length >= 4 &&
        RegExp(r'^\d{3}-').hasMatch(line);
  }

  bool _isCompleteReply(String line) {
    return line.length >= 3 &&
        RegExp(r'^\d{3}(?:\s|$)').hasMatch(line) &&
        !line.startsWith(RegExp(r'^\d{3}-'));
  }

  void _flushLines() {
    while (_pendingLines.isNotEmpty) {
      final line = _pendingLines.removeAt(0);
      if (_reply.isNotEmpty) _reply.writeln();
      _reply.write(line);
      if (_isCompleteReply(line)) {
        final text = _reply.toString();
        _reply.clear();
        if (_waiters.isNotEmpty) {
          _waiters.removeAt(0).complete(text);
        }
      }
    }
  }

  Future<String> readLine() {
    final completer = Completer<String>();
    _waiters.add(completer);
    _flushLines();
    return completer.future.timeout(const Duration(seconds: 20));
  }

  Future<String> command(String cmd, {String? expect = '2'}) async {
    _socket.write('$cmd\r\n');
    await _socket.flush();
    final reply = await readLine();
    if (expect != null && !reply.startsWith(expect)) {
      throw StateError('FTP $cmd falló: $reply');
    }
    return reply;
  }

  Future<void> login(String user, String pass) async {
    final userReply = await command('USER $user', expect: null);
    if (userReply.startsWith('331')) {
      await command('PASS $pass');
    } else if (!userReply.startsWith('2')) {
      throw StateError('Login FTP falló: $userReply');
    }
  }

  Future<Socket> openPassive() async {
    final reply = await command('PASV');
    final match = RegExp(r'(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)').firstMatch(reply);
    if (match == null) {
      throw StateError('PASV inválido: $reply');
    }
    final host =
        '${match.group(1)}.${match.group(2)}.${match.group(3)}.${match.group(4)}';
    final port =
        (int.parse(match.group(5)!) << 8) + int.parse(match.group(6)!);
    return Socket.connect(host, port);
  }

  Future<void> close() async {
    try {
      await command('QUIT', expect: null);
    } catch (_) {}
    await _sub?.cancel();
    await _socket.close();
  }
}
