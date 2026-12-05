import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// OpenMPT mixer interpolation (FFmpeg libopenmpt AVOptions when available).
enum OpenmptInterpolation {
  /// Internal default (typically sinc + low-pass).
  defaultFilter,
  /// No interpolation (1-tap / ZOH).
  none,
  linear,
  cubic,
  /// 8-tap windowed sinc.
  sinc8;

  String get label => switch (this) {
        OpenmptInterpolation.defaultFilter => 'Default (sinc + LP)',
        OpenmptInterpolation.none => 'None (1-tap)',
        OpenmptInterpolation.linear => 'Linear',
        OpenmptInterpolation.cubic => 'Cubic',
        OpenmptInterpolation.sinc8 => 'Sinc (8-tap)',
      };

  /// Value for FFmpeg `-interpolation` (ignored if build lacks the option).
  String get ffmpegValue => switch (this) {
        OpenmptInterpolation.defaultFilter => 'default',
        OpenmptInterpolation.none => 'none',
        OpenmptInterpolation.linear => 'linear',
        OpenmptInterpolation.cubic => 'cubic',
        OpenmptInterpolation.sinc8 => '8-tap-sinc',
      };

  /// OPENMPT_MODULE_RENDER_INTERPOLATIONFILTER_LENGTH value.
  int get filterLength => switch (this) {
        OpenmptInterpolation.defaultFilter => 0,
        OpenmptInterpolation.none => 1,
        OpenmptInterpolation.linear => 2,
        OpenmptInterpolation.cubic => 4,
        OpenmptInterpolation.sinc8 => 8,
      };

  static OpenmptInterpolation fromName(String? name) =>
      OpenmptInterpolation.values.firstWhere(
        (e) => e.name == name,
        orElse: () => OpenmptInterpolation.defaultFilter,
      );
}

/// Persisted OpenMPT / live-module playback preferences.
class ModuleSettings extends ChangeNotifier {
  ModuleSettings._();
  static final ModuleSettings instance = ModuleSettings._();

  OpenmptInterpolation interpolation = OpenmptInterpolation.defaultFilter;
  /// 48000 | 96000 — higher = better quality, more CPU.
  int sampleRate = 96000;
  bool _ready = false;

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'nazrin_module_settings.json'));
  }

  Future<void> ensureLoaded() async {
    if (_ready) return;
    try {
      final file = await _file();
      if (await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map) {
          interpolation = OpenmptInterpolation.fromName(
            raw['interpolation']?.toString(),
          );
          final rate = raw['sampleRate'];
          if (rate is int && (rate == 48000 || rate == 96000)) {
            sampleRate = rate;
          } else if (rate is num) {
            final r = rate.round();
            if (r == 48000 || r == 96000) sampleRate = r;
          }
        }
      }
    } catch (_) {}
    _ready = true;
  }

  Future<void> _persist() async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'interpolation': interpolation.name,
          'sampleRate': sampleRate,
        }),
        flush: true,
      );
    } catch (_) {}
  }

  Future<void> setInterpolation(OpenmptInterpolation value) async {
    if (interpolation == value) return;
    interpolation = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setSampleRate(int rate) async {
    final next = (rate == 48000) ? 48000 : 96000;
    if (sampleRate == next) return;
    sampleRate = next;
    notifyListeners();
    await _persist();
  }
}
