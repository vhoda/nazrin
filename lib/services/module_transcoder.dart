import 'dart:io';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio_extensions.dart';

/// Decodes tracker modules to WAV for mpv (libopenmpt is not in mpv's FFmpeg).
/// Keeps a tiny LRU of converted files so playlist next/prev does not delete
/// the currently playing WAV.
class ModuleTranscoder {
  ModuleTranscoder._();

  static bool _ready = false;
  static final Map<String, String> _readyWavs = {};
  static const int _maxCached = 3;

  static Future<void> ensureReady() async {
    if (_ready) return;
    await FFmpegKitExtended.initialize();
    _ready = true;
  }

  static bool isModule(String path) => isModuleFile(path);

  static String _keyFor(File moduleFile) =>
      '${moduleFile.path.hashCode.abs()}_${p.basename(moduleFile.path)}';

  /// Convert [moduleFile] to a reusable short-lived WAV. Safe across playlist adds.
  static Future<File> toWav(File moduleFile) async {
    await ensureReady();
    final key = _keyFor(moduleFile);
    final existingPath = _readyWavs[key];
    if (existingPath != null) {
      final existing = File(existingPath);
      if (await existing.exists() && await existing.length() > 0) {
        return existing;
      }
      _readyWavs.remove(key);
    }

    final dir = await getTemporaryDirectory();
    final out = File(
      p.join(dir.path, 'nazrin_modules_lru', '$key.wav'),
    );
    await out.parent.create(recursive: true);

    if (await out.exists() && await out.length() > 0) {
      _touch(key, out.path);
      return out;
    }

    final part = File('${out.path}.part');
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
    await _touch(key, out.path);
    return out;
  }

  static Future<void> _touch(String key, String path) async {
    _readyWavs.remove(key);
    _readyWavs[key] = path;
    while (_readyWavs.length > _maxCached) {
      final oldest = _readyWavs.keys.first;
      final oldPath = _readyWavs.remove(oldest);
      if (oldPath == null) continue;
      try {
        final file = File(oldPath);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  static Future<void> clearAll() async {
    _readyWavs.clear();
    try {
      final dir = await getTemporaryDirectory();
      for (final name in ['nazrin_modules_lru', 'nazrin_modules_ephemeral', 'nazrin_modules']) {
        final folder = Directory(p.join(dir.path, name));
        if (await folder.exists()) {
          await folder.delete(recursive: true);
        }
      }
    } catch (_) {}
  }
}
