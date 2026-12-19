import 'dart:io';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/server_repository.dart';
import '../models/remote_entry.dart';
import '../models/server_config.dart';
import 'audio_extensions.dart';
import 'ftp_browser_service.dart';
import 'local_access.dart';
import 'local_browser_service.dart';
import 'module_transcoder.dart';

/// Probes track durations (ffprobe) with a small memory + disk cache.
class TrackDurationService {
  TrackDurationService({
    ServerRepository? servers,
    FtpBrowserService? ftp,
  })  : _servers = servers ?? ServerRepository(),
        _ftp = ftp ?? FtpBrowserService();

  static final TrackDurationService instance = TrackDurationService();

  final ServerRepository _servers;
  final FtpBrowserService _ftp;
  final Map<String, int?> _memory = {};
  final Map<String, Future<int?>> _inflight = {};
  static const int _maxConcurrent = 2;

  String _key(ServerConfig server, RemoteEntry entry) {
    final stamp = '${entry.size}:${entry.modified?.millisecondsSinceEpoch ?? 0}';
    return '${server.id}::${entry.path}::$stamp';
  }

  Future<int?> durationMsFor({
    required ServerConfig server,
    required RemoteEntry entry,
    String? share,
  }) {
    if (!entry.isAudio) return Future.value(null);
    if (entry.durationMs != null && entry.durationMs! > 0) {
      return Future.value(entry.durationMs);
    }
    final key = _key(server, entry);
    if (_memory.containsKey(key)) return Future.value(_memory[key]);
    final pending = _inflight[key];
    if (pending != null) return pending;
    final future = _load(key: key, server: server, entry: entry, share: share);
    _inflight[key] = future;
    return future.whenComplete(() => _inflight.remove(key));
  }

  /// Probes a list with a concurrency cap; calls [onEach] as results arrive.
  Future<Map<String, int>> probeMany({
    required ServerConfig server,
    required List<RemoteEntry> entries,
    String? share,
    void Function(String path, int? ms)? onEach,
  }) async {
    final audios = entries.where((e) => e.isAudio).toList();
    final out = <String, int>{};
    var cursor = 0;

    Future<void> worker() async {
      while (true) {
        final i = cursor++;
        if (i >= audios.length) return;
        final entry = audios[i];
        final ms = await durationMsFor(
          server: server,
          entry: entry,
          share: share,
        );
        if (ms != null && ms > 0) out[entry.path] = ms;
        onEach?.call(entry.path, ms);
      }
    }

    if (audios.isEmpty) return out;
    final workers = List.generate(
      _maxConcurrent.clamp(1, audios.length),
      (_) => worker(),
    );
    await Future.wait(workers);
    return out;
  }

  Future<int?> _load({
    required String key,
    required ServerConfig server,
    required RemoteEntry entry,
    String? share,
  }) async {
    final cacheFile = await _cacheFile(key);
    if (await cacheFile.exists()) {
      try {
        final raw = (await cacheFile.readAsString()).trim();
        final ms = int.tryParse(raw);
        if (ms != null && ms > 0) {
          _memory[key] = ms;
          return ms;
        }
      } catch (_) {}
    }

    File? scratchFile;
    try {
      late final File local;
      if (server.isLocal) {
        await LocalAccess.ensureForLibrary(server);
        if (isContentUri(entry.path) || isContentUri(server.localRootPath)) {
          _memory[key] = null;
          return null;
        }
        local = File(entry.path);
        if (!await local.exists()) {
          _memory[key] = null;
          return null;
        }
      } else if (server.isHttps) {
        // HTTPS durations come from the browse API when available.
        _memory[key] = null;
        return null;
      } else {
        final tmp = await getTemporaryDirectory();
        final scratch = Directory(p.join(tmp.path, 'nazrin_duration_scratch'));
        await scratch.create(recursive: true);
        local = File(
          p.join(
            scratch.path,
            '${key.hashCode.abs()}_${fileNameOf(entry.path)}',
          ),
        );
        scratchFile = local;
        if (await local.exists()) {
          await local.delete();
        }
        final password = await _servers.passwordFor(server.id);
        if (server.isSmb) {
          final shareName = share ?? server.share;
          if (shareName == null || shareName.isEmpty) {
            _memory[key] = null;
            return null;
          }
          final pool = await Smb2Pool.connect(
            host: server.host,
            share: shareName,
            user: server.username.isEmpty ? null : server.username,
            password: password,
            workers: 1,
          );
          try {
            await pool.downloadToFile(entry.path, local.path);
          } finally {
            await pool.disconnect();
          }
        } else {
          final remote =
              entry.path.startsWith('/') ? entry.path : '/${entry.path}';
          await _ftp.downloadFile(
            server: server,
            password: password,
            remotePath: remote,
            localFile: local,
          );
        }
      }

      if (!await local.exists() || await local.length() == 0) {
        _memory[key] = null;
        return null;
      }

      final ms = await _ffprobeMs(local);
      if (ms != null && ms > 0) {
        await cacheFile.parent.create(recursive: true);
        await cacheFile.writeAsString('$ms', flush: true);
        _memory[key] = ms;
        return ms;
      }
      _memory[key] = null;
      return null;
    } catch (_) {
      _memory[key] = null;
      return null;
    } finally {
      final scratch = scratchFile;
      if (scratch != null) {
        try {
          if (await scratch.exists()) await scratch.delete();
        } catch (_) {}
      }
    }
  }

  Future<int?> _ffprobeMs(File file) async {
    try {
      await ModuleTranscoder.ensureReady();
      final session = MediaInformationSession.fromArguments([
        '-v',
        'error',
        '-hide_banner',
        '-print_format',
        'json',
        '-show_format',
        '-show_streams',
        '-i',
        file.path,
      ]).execute();
      final info = session.getMediaInformation();
      final raw = info?.duration;
      if (raw != null && raw.trim().isNotEmpty) {
        final secs = double.tryParse(raw.trim());
        if (secs != null && secs.isFinite && secs > 0.05) {
          return (secs * 1000).round();
        }
      }
    } catch (_) {}
    return null;
  }

  Future<File> _cacheFile(String key) async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'nazrin_durations_v1'));
    await dir.create(recursive: true);
    return File(p.join(dir.path, '${key.hashCode.abs()}.txt'));
  }
}
