import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';

import 'audio_extensions.dart';
import 'module_transcoder.dart';

/// Static info about a tracker/chip file used for UI + seek.
class ModuleProbeInfo {
  const ModuleProbeInfo({
    required this.duration,
    required this.channelCount,
    this.restartOrder = 0,
  });

  final Duration duration;
  final int channelCount;
  final int restartOrder;
}

/// Probes duration (ffprobe/libopenmpt) and pattern channel count (headers).
class ModuleProbe {
  ModuleProbe._();

  static final Map<String, ModuleProbeInfo> _cache = {};

  static Future<ModuleProbeInfo> probe(File moduleFile) async {
    final key = moduleFile.path;
    final cached = _cache[key];
    if (cached != null) return cached;

    await ModuleTranscoder.ensureReady();
    final chip = isChipFile(moduleFile.path);
    final channels = chip
        ? 2
        : await _channelCountFromHeader(moduleFile) ?? 4;
    final duration = await _probeDuration(moduleFile, chip: chip);
    final restart = chip ? 0 : await _restartOrderFromHeader(moduleFile) ?? 0;
    final info = ModuleProbeInfo(
      duration: duration,
      channelCount: channels.clamp(1, 64),
      restartOrder: restart,
    );
    _cache[key] = info;
    return info;
  }

  static Future<Duration> _probeDuration(
    File moduleFile, {
    required bool chip,
  }) async {
    final forceFormat = chip ? 'libgme' : 'libopenmpt';
    try {
      final session = MediaInformationSession.fromArguments([
        '-v',
        'error',
        '-hide_banner',
        '-print_format',
        'json',
        '-show_format',
        '-show_streams',
        '-f',
        forceFormat,
        '-i',
        moduleFile.path,
      ]).execute();
      final info = session.getMediaInformation();
      final raw = info?.duration;
      if (raw != null && raw.trim().isNotEmpty) {
        final secs = double.tryParse(raw.trim());
        if (secs != null && secs.isFinite && secs > 0.05) {
          return Duration(milliseconds: (secs * 1000).round());
        }
      }
    } catch (_) {}
    return Duration.zero;
  }

  static Future<int?> _channelCountFromHeader(File file) async {
    try {
      final raf = await file.open();
      try {
        final len = await raf.length();
        if (len < 1084) return null;
        final head = Uint8List(math.min(len, 0x200));
        await raf.setPosition(0);
        await raf.readInto(head);
        final ext = extensionOf(file.path);

        // XM: "Extended Module: " + channels at offset 68 (uint16 LE).
        if (_ascii(head, 0, 17) == 'Extended Module: ' || ext == 'xm') {
          if (head.length > 70) {
            final ch = head[68] | (head[69] << 8);
            if (ch >= 1 && ch <= 64) return ch;
          }
        }

        // IT: "IMPM" + channels derived from channel pan table (64 bytes @ 0x40).
        if (_ascii(head, 0, 4) == 'IMPM' || ext == 'it' || ext == 'mptm') {
          if (head.length >= 0x80) {
            var used = 0;
            for (var i = 0; i < 64; i++) {
              if ((head[0x40 + i] & 0x80) == 0) used++;
            }
            if (used >= 1 && used <= 64) return used;
          }
        }

        // S3M: "SCRM" at 0x2C, channels from 32-byte map @ 0x40.
        if ((head.length > 0x30 && _ascii(head, 0x2C, 4) == 'SCRM') ||
            ext == 's3m') {
          if (head.length >= 0x60) {
            var used = 0;
            for (var i = 0; i < 32; i++) {
              if (head[0x40 + i] < 16) used++;
            }
            if (used >= 1 && used <= 32) return used;
          }
        }

        // Classic MOD: channels from 4-byte magic at 1080.
        if (len >= 1084) {
          await raf.setPosition(1080);
          final magicBytes = Uint8List(4);
          await raf.readInto(magicBytes);
          final magic = String.fromCharCodes(magicBytes);
          final modCh = switch (magic) {
            'M.K.' || 'M!K!' || 'FLT4' || '4CHN' || 'NSMS' || 'LARD' => 4,
            '6CHN' => 6,
            '8CHN' || 'CD81' || 'OKTA' || 'OCTA' || 'FLT8' => 8,
            '2CHN' => 2,
            _ => null,
          };
          if (modCh != null) return modCh;
          if (RegExp(r'^\d{2}CH$').hasMatch(magic)) {
            final n = int.tryParse(magic.substring(0, 2));
            if (n != null && n >= 1 && n <= 32) return n;
          }
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}
    return null;
  }

  static Future<int?> _restartOrderFromHeader(File file) async {
    try {
      final raf = await file.open();
      try {
        final len = await raf.length();
        if (len < 0x80) return null;
        final head = Uint8List(math.min(len, 0x100));
        await raf.setPosition(0);
        await raf.readInto(head);
        final ext = extensionOf(file.path);

        // XM restart at offset 0x3E.
        if (_ascii(head, 0, 17) == 'Extended Module: ' || ext == 'xm') {
          if (head.length > 0x3E) return head[0x3E];
        }
        // IT: restart order is OrdNum-related; byte at 0x26 is commonly used
        // as "special" — OpenMPT stores restart in song message; skip if unsure.
        // S3M: restart at offset 0x1E.
        if ((head.length > 0x30 && _ascii(head, 0x2C, 4) == 'SCRM') ||
            ext == 's3m') {
          if (head.length > 0x1E) return head[0x1E];
        }
        // MOD: restart rarely reliable in classic headers.
      } finally {
        await raf.close();
      }
    } catch (_) {}
    return null;
  }

  static String _ascii(Uint8List bytes, int offset, int length) {
    if (offset + length > bytes.length) return '';
    return String.fromCharCodes(bytes.sublist(offset, offset + length));
  }
}
