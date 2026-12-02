import 'dart:io';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio_extensions.dart';

/// Decodes OpenMPT / tracker modules to WAV using FFmpeg's libopenmpt.
class ModuleTranscoder {
  ModuleTranscoder._();

  static bool _ready = false;

  static Future<void> ensureReady() async {
    if (_ready) return;
    await FFmpegKitExtended.initialize();
    _ready = true;
  }

  static Future<File> toWav(File moduleFile) async {
    await ensureReady();
    final dir = await getTemporaryDirectory();
    final out = File(
      p.join(
        dir.path,
        'nazrin_modules',
        '${p.basenameWithoutExtension(moduleFile.path)}_${moduleFile.path.hashCode.abs()}.wav',
      ),
    );
    await out.parent.create(recursive: true);
    if (await out.exists() && await out.length() > 0) {
      return out;
    }

    final part = File('${out.path}.part.wav');
    if (await part.exists()) {
      await part.delete();
    }

    final input = moduleFile.path.replaceAll('"', r'\"');
    final output = part.path.replaceAll('"', r'\"');
    final session = await FFmpegKit.executeAsync(
      '-hide_banner -y -i "$input" -vn -acodec pcm_s16le -ar 48000 -ac 2 "$output"',
    );
    final code = session.getReturnCode();
    if (!ReturnCode.isSuccess(code) ||
        !await part.exists() ||
        await part.length() == 0) {
      throw StateError(
        'OpenMPT/FFmpeg failed for ${moduleFile.path} (code $code)',
      );
    }
    if (await out.exists()) {
      await out.delete();
    }
    await part.rename(out.path);
    return out;
  }

  static bool needsTranscode(String path) => isModuleFile(path);
}
