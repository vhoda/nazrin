import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio_extensions.dart';
import 'module_settings.dart';
import 'module_transcoder.dart';

/// Live OpenMPT/GME → float PCM → [PcmSource] (no WAV file for playback).
///
/// libopenmpt renders float natively; we keep f32le end-to-end at the
/// configured sample rate for maximum quality.
class ModuleLiveEngine {
  ModuleLiveEngine._();

  static PcmFormat formatFor(ModuleSettings settings) => PcmFormat(
        sampleRate: settings.sampleRate,
        channels: 2,
        encoding: PcmEncoding.f32le,
      );

  static Future<ModuleLiveSession> start({
    required Player player,
    required File moduleFile,
    required Map<String, Object?> extras,
    bool play = true,
    Duration startAt = Duration.zero,
    bool songLoop = false,
  }) async {
    await ModuleTranscoder.ensureReady();
    await ModuleSettings.instance.ensureLoaded();
    final settings = ModuleSettings.instance;
    final format = formatFor(settings);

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
    await moduleFile.copy(stagingIn.path);

    final source = await player.openPcmStream(
      format,
      play: play,
      // Large buffers made the scrubber sit mid-track (mpv PCM clock).
      maxBuffered: const Duration(milliseconds: 280),
      lowLatency: true,
      extras: extras,
    );

    final live = ModuleLiveSession._(
      source: source,
      stagingIn: stagingIn,
      workDir: work,
      key: key,
      format: format,
      settings: settings,
      seekOffset: startAt,
      songLoop: songLoop,
      chip: isChipFile(moduleFile.path),
    );

    final ok = await live.beginDecode(
      startAt: startAt,
      withInterpolation: !live.chip,
    );
    if (!ok && !live.chip) {
      await live.beginDecode(startAt: startAt, withInterpolation: false);
    }

    final deadline = DateTime.now().add(const Duration(seconds: 14));
    while (live.readOffset == 0 &&
        !live.decodeFailed &&
        DateTime.now().isBefore(deadline)) {
      await live.flushAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (live.readOffset == 0) {
      await live.stop(abortPlayback: true);
      final detail = (live.decodeError ?? '').trim();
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
    required this.stagingIn,
    required this.workDir,
    required this.key,
    required this.format,
    required this.settings,
    required this.seekOffset,
    required this.songLoop,
    required this.chip,
  });

  final PcmSource source;
  final File stagingIn;
  final Directory workDir;
  final String key;
  final PcmFormat format;
  final ModuleSettings settings;
  Duration seekOffset;
  bool songLoop;
  final bool chip;

  FFmpegSession? _session;
  File? pcmFile;
  Completer<void> _decodeDone = Completer<void>();
  bool decodeFailed = false;
  String? decodeError;
  bool _stopped = false;
  int readOffset = 0;
  int _loopGeneration = 0;
  int _decodeToken = 0;
  bool _useInterpolation = true;

  int get bytesPerFrame => format.bytesPerFrame;

  /// Starts a decode pass. Returns false if it failed immediately.
  Future<bool> beginDecode({
    required Duration startAt,
    required bool withInterpolation,
  }) async {
    _useInterpolation = withInterpolation;
    try {
      if (_session != null) FFmpegKit.cancel(_session!);
    } catch (_) {}

    final token = ++_decodeToken;
    final out = File(p.join(workDir.path, 'out_${key}_$_loopGeneration.pcm'));
    if (await out.exists()) {
      try {
        await out.delete();
      } catch (_) {}
    }
    pcmFile = out;
    readOffset = 0;
    decodeFailed = false;
    decodeError = null;
    _decodeDone = Completer<void>();

    final force = chip ? 'libgme' : 'libopenmpt';
    final args = _buildArgs(
      force: force,
      startAt: startAt,
      outPath: out.path,
      withInterpolation: withInterpolation && !chip,
    );

    final session = FFmpegKit.createSessionFromArguments(args);
    _session = session;
    session.setCompleteCallback((completed) {
      if (token != _decodeToken) return;
      final code = completed.getReturnCode();
      if (!ReturnCode.isSuccess(code)) {
        decodeFailed = true;
        decodeError = completed.getLogsAsString() ?? 'code $code';
      }
      if (!_decodeDone.isCompleted) _decodeDone.complete();
    });

    unawaited(
      session.executeAsync().catchError((Object e) {
        if (token == _decodeToken) {
          decodeFailed = true;
          decodeError = '$e';
          if (!_decodeDone.isCompleted) _decodeDone.complete();
        }
        return session;
      }),
    );

    // Brief wait: if demuxer rejects -interpolation, fail fast for retry.
    final probeUntil = DateTime.now().add(const Duration(milliseconds: 500));
    while (DateTime.now().isBefore(probeUntil) &&
        token == _decodeToken &&
        readOffset == 0 &&
        !_decodeDone.isCompleted) {
      await flushAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (token != _decodeToken) return false;
    if (decodeFailed && readOffset == 0 && withInterpolation) {
      return false;
    }
    return true;
  }

  List<String> _buildArgs({
    required String force,
    required Duration startAt,
    required String outPath,
    required bool withInterpolation,
  }) {
    return <String>[
      '-hide_banner',
      '-nostdin',
      '-y',
      '-f',
      force,
      if (!chip) ...[
        '-sample_rate',
        '${format.sampleRate}',
        if (withInterpolation) ...[
          '-interpolation',
          settings.interpolation.ffmpegValue,
        ],
      ],
      '-i',
      stagingIn.path,
      if (startAt > Duration.zero) ...[
        '-ss',
        (startAt.inMilliseconds / 1000.0).toStringAsFixed(3),
      ],
      '-vn',
      '-f',
      'f32le',
      '-acodec',
      'pcm_f32le',
      '-ar',
      '${format.sampleRate}',
      '-ac',
      '${format.channels}',
      outPath,
    ];
  }

  Future<void> flushAvailable() async {
    if (_stopped) return;
    final file = pcmFile;
    if (file == null || !await file.exists()) return;
    final len = await file.length();
    if (len <= readOffset) return;
    var available = len - readOffset;
    available -= available % bytesPerFrame;
    if (available <= 0) return;

    final raf = await file.open();
    try {
      await raf.setPosition(readOffset);
      const maxChunk = 128 * 1024;
      while (available > 0 && !_stopped) {
        final n = available > maxChunk ? maxChunk : available;
        final aligned = n - (n % bytesPerFrame);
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
      while (!_stopped) {
        while (!_stopped && !_decodeDone.isCompleted) {
          await flushAvailable();
          await Future.any([
            Future<void>.delayed(const Duration(milliseconds: 24)),
            _decodeDone.future,
          ]);
        }
        if (_stopped) return;
        await flushAvailable();

        if (decodeFailed) {
          try {
            source.abort();
          } catch (_) {}
          return;
        }

        // Loop.file: re-feed the same PcmSource so "repeat this song" keeps
        // playing. OpenMPT order/pattern restart is applied by libopenmpt when
        // the song is re-opened (song restart position from the module header).
        if (songLoop && !_stopped) {
          _loopGeneration++;
          seekOffset = Duration.zero;
          final ok = await beginDecode(
            startAt: Duration.zero,
            withInterpolation: _useInterpolation,
          );
          if (!ok && !chip) {
            await beginDecode(
              startAt: Duration.zero,
              withInterpolation: false,
            );
          }
          continue;
        }

        await source.close();
        return;
      }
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
    songLoop = false;
    try {
      if (_session != null) FFmpegKit.cancel(_session!);
    } catch (_) {}
    try {
      if (abortPlayback) {
        source.abort();
      } else {
        await source.close();
      }
    } catch (_) {}
    if (!_decodeDone.isCompleted) {
      _decodeDone.complete();
    }
    await _cleanupFiles();
  }

  Future<void> _cleanupFiles() async {
    final files = <File>[stagingIn];
    if (pcmFile != null) files.add(pcmFile!);
    for (final f in files) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
