import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio_extensions.dart';
import 'module_transcoder.dart';
import 'player_controller.dart';

/// Builds the ~10 s Stories background video (still cover + track audio).
/// Instagram accepts background videos up to 20 s.
class StoryAudioClip {
  StoryAudioClip._();

  static const length = Duration(seconds: 10);

  /// Processed files are kept this long after sharing, then deleted.
  static const keepFor = Duration(minutes: 2);

  static const _channel = MethodChannel('nazrin/instagram_story');

  /// Formats AVFoundation decodes directly (no FFmpeg).
  static const _nativeFormats = {
    'mp3', 'm4a', 'aac', 'mp4', 'alac', 'wav', 'aif', 'aiff', 'aifc', 'caf',
    'flac',
  };

  /// Clip start: what is playing now, shifted back so a full clip fits.
  static Duration startFor(Duration position, Duration duration) {
    var start = position < Duration.zero ? Duration.zero : position;
    if (duration > length && start + length > duration) {
      start = duration - length;
    } else if (duration > Duration.zero && duration <= length) {
      start = Duration.zero;
    }
    return start;
  }

  /// Returns the MP4, or an error detail when no audio could be attached.
  static Future<({File? video, String? error})> makeVideo(
    PlayerController player, {
    required Uint8List background,
    required Duration start,
  }) async {
    final dir = await _workDir();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final video = File(p.join(dir.path, 'story_$stamp.mp4'));
    final wav = File(p.join(dir.path, 'clip_$stamp.wav'));
    _scheduleDelete([video, wav]);

    final errors = <String>[];
    final source = await player.currentLocalFile();
    final isChipOrModule =
        source != null ? needsWavTranscode(source.path) : player.isCurrentModule;

    // 1. AVFoundation straight from the source file.
    if (source != null &&
        !isChipOrModule &&
        _nativeFormats.contains(extensionOf(source.path))) {
      final error = await _nativeVideo(background, source.path, start, video);
      if (error == null) return (video: video, error: null);
      errors.add('AVF: $error');
    }

    // 2. FFmpeg cut to WAV (modules, ogg, opus, ape…), then AVFoundation.
    String? input;
    try {
      if (source == null) {
        input = await player.currentPlaybackUri();
      } else if (isChipOrModule) {
        input = (await ModuleTranscoder.toWav(source)).path;
      } else {
        input = source.path;
      }
    } catch (e) {
      errors.add('$e');
    }
    if (input == null) {
      errors.add(source == null ? 'sin archivo local' : 'sin entrada');
      return (video: null, error: errors.join(' | '));
    }

    final cutError = await _ffmpegCut(input, start, wav);
    if (cutError != null) {
      errors.add('FFmpeg: $cutError');
      return (video: null, error: errors.join(' | '));
    }
    final error = await _nativeVideo(background, wav.path, Duration.zero, video);
    if (error == null) return (video: video, error: null);
    errors.add('AVF: $error');
    return (video: null, error: errors.join(' | '));
  }

  static Future<String?> _nativeVideo(
    Uint8List background,
    String audioPath,
    Duration start,
    File out,
  ) async {
    try {
      if (await out.exists()) await out.delete();
      final ok = await _channel.invokeMethod<bool>('makeVideo', {
        'background': background,
        'audioPath': audioPath,
        'startMs': start.inMilliseconds,
        'lengthMs': length.inMilliseconds,
        'outPath': out.path,
      });
      if (ok == true && await out.exists() && await out.length() > 0) {
        return null;
      }
      return 'sin salida';
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    } catch (e) {
      return '$e';
    }
  }

  static Future<String?> _ffmpegCut(String input, Duration start, File out) async {
    await ModuleTranscoder.ensureReady();
    final seconds = length.inMilliseconds / 1000;
    final fadeOutAt = (seconds - 0.6).toStringAsFixed(2);
    List<String> args({required bool fades}) => [
          '-hide_banner',
          '-nostdin',
          '-y',
          '-ss',
          (start.inMilliseconds / 1000).toStringAsFixed(3),
          '-i',
          input,
          '-t',
          seconds.toStringAsFixed(3),
          '-map',
          '0:a:0',
          if (fades) ...[
            '-af',
            'afade=t=in:d=0.4,afade=t=out:st=$fadeOutAt:d=0.6',
          ],
          '-ac',
          '2',
          '-ar',
          '44100',
          '-c:a',
          'pcm_s16le',
          out.path,
        ];

    var detail = 'sin detalle';
    // Retry without fades in case the bundled build lacks the filter.
    for (final fades in [true, false]) {
      try {
        if (await out.exists()) await out.delete();
        final session = await FFmpegKit.createSessionFromArguments(
          args(fades: fades),
        ).executeAsync();
        if (ReturnCode.isSuccess(session.getReturnCode()) &&
            await out.exists() &&
            await out.length() > 44) {
          return null;
        }
        final logs = (session.getLogsAsString() ?? session.getOutput() ?? '')
            .trim()
            .replaceAll(RegExp(r'\s+'), ' ');
        detail = 'code ${session.getReturnCode()}'
            '${logs.isEmpty ? '' : ': ${_tail(logs, 160)}'}';
      } catch (e) {
        detail = '$e';
      }
    }
    return detail;
  }

  static String _tail(String value, int max) =>
      value.length > max ? '…${value.substring(value.length - max)}' : value;

  /// Work folder; leftovers older than [keepFor] (e.g. after an app kill)
  /// are swept on every share.
  static Future<Directory> _workDir() async {
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'nazrin_story'),
    );
    await dir.create(recursive: true);
    final cutoff = DateTime.now().subtract(keepFor);
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        if ((await entity.lastModified()).isBefore(cutoff)) {
          await entity.delete();
        }
      }
    } catch (_) {}
    return dir;
  }

  static void _scheduleDelete(List<File> files) {
    Timer(keepFor, () async {
      for (final file in files) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    });
  }
}
