import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio_extensions.dart';
import 'module_transcoder.dart';

/// Live OpenMPT/GME → PCM → [PcmSource] (no WAV file for playback).
///
/// FFmpeg's libopenmpt/libgme renders the module as interleaved s16le while
/// we stream chunks into mpv's live PCM input — interpreter-style, not a
/// pre-baked WAV.
class ModuleLiveEngine {
  ModuleLiveEngine._();

  static const format = PcmFormat(sampleRate: 48000, channels: 2);
  static const bytesPerFrame = 4; // s16le stereo

  static Future<ModuleLiveSession> start({
    required Player player,
    required File moduleFile,
    required Map<String, Object?> extras,
    bool play = true,
    Duration startAt = Duration.zero,
  }) async {
    await ModuleTranscoder.ensureReady();
    if (!await moduleFile.exists() || await moduleFile.length() == 0) {
      throw StateError(
        'Archivo vacío o ausente: ${p.basename(moduleFile.path)}',
      );
    }

    final dir = await getTemporaryDirectory();
    final work = Directory(p.join(dir.path, 'nazrin_module_live'));
    await work.create(recursive: true);
    final key =
        '${moduleFile.path.hashCode.abs()}_${DateTime.now().microsecondsSinceEpoch}';
    final ext = extensionOf(moduleFile.path);
    final stagingIn = File(
      p.join(work.path, 'in_$key.${ext.isEmpty ? 'mod' : ext}'),
    );
    final pcmOut = File(p.join(work.path, 'out_$key.pcm'));
    await moduleFile.copy(stagingIn.path);
    if (await pcmOut.exists()) {
      await pcmOut.delete();
    }

    final chip = isChipFile(moduleFile.path);
    final force = chip ? 'libgme' : 'libopenmpt';
    final args = <String>[
      '-hide_banner',
      '-nostdin',
      '-y',
      '-f',
      force,
      '-i',
      stagingIn.path,
      if (startAt > Duration.zero) ...[
        '-ss',
        (startAt.inMilliseconds / 1000.0).toStringAsFixed(3),
      ],
      '-vn',
      '-f',
      's16le',
      '-acodec',
      'pcm_s16le',
      '-ar',
      '${format.sampleRate}',
      '-ac',
      '${format.channels}',
      pcmOut.path,
    ];

    final session = FFmpegKit.createSessionFromArguments(args);
    final decodeDone = Completer<void>();
    var decodeFailed = false;
    String? decodeError;

    session.setCompleteCallback((completed) {
      final code = completed.getReturnCode();
      if (!ReturnCode.isSuccess(code)) {
        decodeFailed = true;
        decodeError = completed.getLogsAsString() ?? 'code $code';
      }
      if (!decodeDone.isCompleted) decodeDone.complete();
    });

    unawaited(
      session.executeAsync().catchError((Object e) {
        decodeFailed = true;
        decodeError = '$e';
        if (!decodeDone.isCompleted) decodeDone.complete();
        return session;
      }),
    );

    final source = await player.openPcmStream(
      format,
      play: play,
      maxBuffered: const Duration(seconds: 12),
      extras: extras,
    );

    final live = ModuleLiveSession._(
      source: source,
      session: session,
      pcmFile: pcmOut,
      stagingIn: stagingIn,
      decodeDone: decodeDone,
      seekOffset: startAt,
      isDecodeFailed: () => decodeFailed,
    );

    // Wait until the first PCM lands (or decode fails) so open doesn't hang mute.
    final deadline = DateTime.now().add(const Duration(seconds: 12));
    while (live.readOffset == 0 &&
        !decodeDone.isCompleted &&
        DateTime.now().isBefore(deadline)) {
      await live.flushAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (live.readOffset == 0) {
      await live.stop(abortPlayback: true);
      final detail = (decodeError ?? '').trim();
      throw StateError(
        'No se pudo iniciar PCM en vivo para ${p.basename(moduleFile.path)}'
        '${detail.isEmpty ? '' : ': ${detail.length > 160 ? detail.substring(detail.length - 160) : detail}'}',
      );
    }

    unawaited(live.pumpRemaining());
    return live;
  }
}

class ModuleLiveSession {
  ModuleLiveSession._({
    required this.source,
    required this.session,
    required this.pcmFile,
    required this.stagingIn,
    required this.decodeDone,
    required this.seekOffset,
    required bool Function() isDecodeFailed,
  }) : _isDecodeFailed = isDecodeFailed;

  final PcmSource source;
  final FFmpegSession session;
  final File pcmFile;
  final File stagingIn;
  final Completer<void> decodeDone;
  Duration seekOffset;
  final bool Function() _isDecodeFailed;

  bool _stopped = false;
  int readOffset = 0;

  Future<void> flushAvailable() async {
    if (_stopped) return;
    if (!await pcmFile.exists()) return;
    final len = await pcmFile.length();
    if (len <= readOffset) return;
    var available = len - readOffset;
    available -= available % ModuleLiveEngine.bytesPerFrame;
    if (available <= 0) return;

    final raf = await pcmFile.open();
    try {
      await raf.setPosition(readOffset);
      const maxChunk = 64 * 1024;
      while (available > 0 && !_stopped) {
        final n = available > maxChunk ? maxChunk : available;
        final aligned = n - (n % ModuleLiveEngine.bytesPerFrame);
        if (aligned <= 0) break;
        final bytes = await raf.read(aligned);
        if (bytes.isEmpty) break;
        source.add(Uint8List.fromList(bytes));
        readOffset += bytes.length;
        available -= bytes.length;
        await source.ready;
      }
    } finally {
      await raf.close();
    }
  }

  Future<void> pumpRemaining() async {
    try {
      while (!_stopped && !decodeDone.isCompleted) {
        await flushAvailable();
        await Future.any([
          Future<void>.delayed(const Duration(milliseconds: 24)),
          decodeDone.future,
        ]);
      }
      if (_stopped) return;
      await flushAvailable();
      if (_isDecodeFailed()) {
        try {
          source.abort();
        } catch (_) {}
        return;
      }
      await source.close();
    } catch (_) {
      if (!_stopped) {
        try {
          source.abort();
        } catch (_) {}
      }
    } finally {
      await _cleanupFiles();
    }
  }

  Future<void> stop({bool abortPlayback = true}) async {
    if (_stopped) return;
    _stopped = true;
    try {
      FFmpegKit.cancel(session);
    } catch (_) {}
    try {
      if (abortPlayback) {
        source.abort();
      } else {
        await source.close();
      }
    } catch (_) {}
    if (!decodeDone.isCompleted) {
      decodeDone.complete();
    }
    await _cleanupFiles();
  }

  Future<void> _cleanupFiles() async {
    for (final f in [pcmFile, stagingIn]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
