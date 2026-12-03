import 'dart:io';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio_extensions.dart';

/// Last-resort ephemeral decode when mpv cannot demux a module natively.
/// Keeps at most one temp WAV and deletes it aggressively.
class ModuleTranscoder {
  ModuleTranscoder._();

  static bool _ready = false;
  static File? _ephemeralWav;

  static Future<void> ensureReady() async {
    if (_ready) return;
    await FFmpegKitExtended.initialize();
    _ready = true;
  }

  static bool needsModulePrep(String path) => isModuleFile(path);

  /// Decode [moduleFile] to a short-lived WAV. Previous ephemeral WAV is removed.
  static Future<File> toEphemeralWav(File moduleFile) async {
    await ensureReady();
    await clearEphemeral();

    final dir = await getTemporaryDirectory();
    final out = File(
      p.join(
        dir.path,
        'nazrin_modules_ephemeral',
        'playing_${DateTime.now().millisecondsSinceEpoch}.wav',
      ),
    );
    await out.parent.create(recursive: true);

    final input = moduleFile.path.replaceAll('"', r'\"');
    final output = out.path.replaceAll('"', r'\"');
    final session = await FFmpegKit.executeAsync(
      '-hide_banner -y -i "$input" -vn -acodec pcm_s16le -ar 48000 -ac 2 "$output"',
    );
    final code = session.getReturnCode();
    if (!ReturnCode.isSuccess(code) ||
        !await out.exists() ||
        await out.length() == 0) {
      throw StateError(
        'OpenMPT/FFmpeg failed for ${moduleFile.path} (code $code)',
      );
    }
    _ephemeralWav = out;
    return out;
  }

  static Future<void> clearEphemeral() async {
    final current = _ephemeralWav;
    _ephemeralWav = null;
    if (current != null) {
      try {
        if (await current.exists()) await current.delete();
      } catch (_) {}
    }
    try {
      final dir = await getTemporaryDirectory();
      final folder = Directory(p.join(dir.path, 'nazrin_modules_ephemeral'));
      if (await folder.exists()) {
        await for (final entity in folder.list()) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
      // Also wipe any old permanent module WAV cache from previous versions.
      final legacy = Directory(p.join(dir.path, 'nazrin_modules'));
      if (await legacy.exists()) {
        await legacy.delete(recursive: true);
      }
    } catch (_) {}
  }
}
