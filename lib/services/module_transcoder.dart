import 'dart:io';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'audio_extensions.dart';

/// Decodes tracker/chip files to WAV for mpv (no libopenmpt/libgme in mpv).
/// Keeps a tiny LRU of converted files so playlist next/prev does not delete
/// the currently playing WAV.
class ModuleTranscoder {
  ModuleTranscoder._();

  static bool _ready = false;
  static final Map<String, String> _readyWavs = {};
  /// Keep enough WAVs for current ± a few ahead/behind without deleting
  /// files still referenced by the mpv playlist.
  static const int _maxCached = 8;

  static Future<void> ensureReady() async {
    if (_ready) return;
    await FFmpegKitExtended.initialize();
    _ready = true;
  }

  static bool isModule(String path) => needsWavTranscode(path);

  static String _keyFor(File moduleFile) {
    final stem = p
        .basenameWithoutExtension(moduleFile.path)
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final short = stem.length > 40 ? stem.substring(0, 40) : stem;
    return '${moduleFile.path.hashCode.abs()}_$short';
  }

  /// Convert [moduleFile] to a reusable short-lived WAV.
  static Future<File> toWav(File moduleFile) async {
    await ensureReady();
    if (!await moduleFile.exists() || await moduleFile.length() == 0) {
      throw StateError(
        'Archivo vacío o ausente: ${p.basename(moduleFile.path)}',
      );
    }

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
    final work = Directory(p.join(dir.path, 'nazrin_modules_lru'));
    await work.create(recursive: true);

    final out = File(p.join(work.path, '$key.wav'));
    if (await out.exists() && await out.length() > 0) {
      await _touch(key, out.path);
      return out;
    }

    // Short ASCII paths: argument lists (not shell strings) avoid iOS quoting bugs.
    final ext = extensionOf(moduleFile.path);
    final stagingIn =
        File(p.join(work.path, 'in_$key.${ext.isEmpty ? 'mod' : ext}'));
    final stagingOut = File(p.join(work.path, 'out_$key.wav'));
    await moduleFile.copy(stagingIn.path);

    final chip = isChipFile(moduleFile.path);
    final attempts = <List<String>>[
      if (chip) ...[
        // VGZ/VGM and other chip formats via Game Music Emu.
        [
          '-hide_banner',
          '-nostdin',
          '-y',
          '-f',
          'libgme',
          '-i',
          stagingIn.path,
          '-vn',
          '-c:a',
          'pcm_s16le',
          '-ar',
          '44100',
          '-ac',
          '2',
          stagingOut.path,
        ],
        [
          '-hide_banner',
          '-nostdin',
          '-y',
          '-f',
          'libgme',
          '-track_index',
          '0',
          '-i',
          stagingIn.path,
          '-c:a',
          'pcm_s16le',
          stagingOut.path,
        ],
      ],
      // Minimal auto-detect.
      [
        '-hide_banner',
        '-nostdin',
        '-y',
        '-i',
        stagingIn.path,
        '-vn',
        '-c:a',
        'pcm_s16le',
        stagingOut.path,
      ],
      if (!chip) ...[
        // Force libopenmpt + default subsong (auto).
        [
          '-hide_banner',
          '-nostdin',
          '-y',
          '-f',
          'libopenmpt',
          '-subsong',
          'auto',
          '-i',
          stagingIn.path,
          '-vn',
          '-c:a',
          'pcm_s16le',
          '-ar',
          '48000',
          '-ac',
          '2',
          stagingOut.path,
        ],
        [
          '-hide_banner',
          '-nostdin',
          '-y',
          '-f',
          'libopenmpt',
          '-i',
          stagingIn.path,
          '-c:a',
          'pcm_s16le',
          stagingOut.path,
        ],
        [
          '-hide_banner',
          '-nostdin',
          '-y',
          '-f',
          'libmodplug',
          '-i',
          stagingIn.path,
          '-vn',
          '-c:a',
          'pcm_s16le',
          '-ar',
          '48000',
          '-ac',
          '2',
          stagingOut.path,
        ],
      ],
    ];

    final errors = <String>[];
    for (var i = 0; i < attempts.length; i++) {
      final args = attempts[i];
      try {
        if (await stagingOut.exists()) {
          await stagingOut.delete();
        }
        final session =
            await FFmpegKit.createSessionFromArguments(args).executeAsync();
        final code = session.getReturnCode();
        if (ReturnCode.isSuccess(code) &&
            await stagingOut.exists() &&
            await stagingOut.length() > 0) {
          if (await out.exists()) {
            await out.delete();
          }
          await stagingOut.rename(out.path);
          try {
            await stagingIn.delete();
          } catch (_) {}
          await _touch(key, out.path);
          return out;
        }
        errors.add(_sessionError(i + 1, code, session));
      } catch (error) {
        errors.add('try${i + 1}: $error');
      }
    }

    try {
      if (await stagingIn.exists()) await stagingIn.delete();
      if (await stagingOut.exists()) await stagingOut.delete();
    } catch (_) {}

    final detail = errors.isEmpty ? 'sin detalle' : errors.last;
    throw StateError(
      'No se pudo decodificar ${p.basename(moduleFile.path)} ($detail)',
    );
  }

  static String _sessionError(int tryIndex, int code, FFmpegSession session) {
    final logs = (session.getLogsAsString() ?? session.getOutput() ?? '')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    final stack = (session.getFailStackTrace() ?? '').trim();
    final tail = logs.isEmpty
        ? (stack.isEmpty
            ? ''
            : ': ${stack.length > 180 ? stack.substring(stack.length - 180) : stack}')
        : ': ${logs.length > 220 ? logs.substring(logs.length - 220) : logs}';
    return 'try$tryIndex code $code$tail';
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
      for (final name in [
        'nazrin_modules_lru',
        'nazrin_modules_ephemeral',
        'nazrin_modules',
      ]) {
        final folder = Directory(p.join(dir.path, name));
        if (await folder.exists()) {
          await folder.delete(recursive: true);
        }
      }
    } catch (_) {}
  }
}
