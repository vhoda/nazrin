import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';

import '../module_settings.dart';
import 'openmpt_bindings.dart';

/// Live channel scope snapshot for the tracker oscilloscope UI.
class ModuleChannelScopes {
  const ModuleChannelScopes({
    required this.waves,
    required this.muted,
    required this.vu,
  });

  final List<Float32List> waves;
  final List<bool> muted;
  final List<double> vu;
}

/// Direct libopenmpt → [PcmSource] (tracker modules only).
class OpenmptEngine {
  OpenmptEngine._(this._s);
  final _Session _s;

  PcmSource get source => _s.source;
  PcmFormat get format => _s.format;
  int get channelCount => _s.channelCount;
  Duration get duration => _s.duration;
  Duration get seekOffset => _s.seekOffset;
  set seekOffset(Duration v) => _s.seekOffset = v;
  /// Live OpenMPT playhead (respects module restart position on loop).
  Duration get position => _s.position;
  bool get songLoop => _s.songLoop;
  set songLoop(bool v) => _s.setSongLoop(v);
  Stream<ModuleChannelScopes> get channelScopes => _s.channelScopes;
  ModuleChannelScopes? get latestScopes => _s.latestScopes;
  List<bool> get mutedChannels => _s.mutedChannels;
  bool get supportsMute => _s.supportsMute;

  static Future<OpenmptEngine?> tryStart({
    required Player player,
    required File moduleFile,
    required Map<String, Object?> extras,
    bool play = true,
    Duration startAt = Duration.zero,
    bool songLoop = false,
  }) async {
    final session = await _Session.start(
      player: player,
      moduleFile: moduleFile,
      extras: extras,
      play: play,
      startAt: startAt,
      songLoop: songLoop,
    );
    if (session == null) return null;
    return OpenmptEngine._(session);
  }

  void setInterpolation(OpenmptInterpolation value) =>
      _s.setInterpolation(value);

  void toggleMute(int channel) => _s.toggleMute(channel);

  Future<void> stop({bool abortPlayback = true}) =>
      _s.stop(abortPlayback: abortPlayback);
}

class _Session {
  _Session({
    required this.source,
    required this.format,
    required this.channelCount,
    required this.duration,
    required this.seekOffset,
    required bool songLoop,
    required OpenmptBindings bindings,
    required Pointer<Void> mod,
    Pointer<Void>? modExt,
    Pointer<InteractiveInterface>? interactive,
  })  : _songLoop = songLoop,
        _b = bindings,
        _mod = mod,
        _modExt = modExt,
        _interactive = interactive,
        _muted = List<bool>.filled(channelCount, false);

  final PcmSource source;
  final PcmFormat format;
  final int channelCount;
  final Duration duration;
  Duration seekOffset;

  bool _songLoop;
  bool get songLoop => _songLoop;

  final OpenmptBindings _b;
  Pointer<Void> _mod;
  Pointer<Void>? _modExt;
  Pointer<InteractiveInterface>? _interactive;
  final List<bool> _muted;

  bool _stopped = false;
  Duration _position = Duration.zero;
  Duration get position => _position;
  ModuleChannelScopes? latestScopes;
  final _scopeCtrl = StreamController<ModuleChannelScopes>.broadcast();

  Stream<ModuleChannelScopes> get channelScopes => _scopeCtrl.stream;
  List<bool> get mutedChannels => List.unmodifiable(_muted);
  bool get supportsMute => _interactive != null;

  static Future<_Session?> start({
    required Player player,
    required File moduleFile,
    required Map<String, Object?> extras,
    bool play = true,
    Duration startAt = Duration.zero,
    bool songLoop = false,
  }) async {
    await ModuleSettings.instance.ensureLoaded();
    final settings = ModuleSettings.instance;
    final b = OpenmptBindings.tryLoad();
    if (b == null) return null;

    final bytes = await moduleFile.readAsBytes();
    if (bytes.isEmpty) return null;

    final data = malloc<Uint8>(bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);

    Pointer<Void>? modExt;
    Pointer<Void>? mod;
    Pointer<InteractiveInterface>? interactive;

    try {
      if (b.hasExt) {
        final err = malloc<Int32>();
        try {
          modExt = b.extCreateFromMemory!(
            data.cast(),
            bytes.length,
            nullptr,
            nullptr,
            nullptr,
            nullptr,
            err,
            nullptr,
            nullptr,
          );
        } finally {
          malloc.free(err);
        }
        if (modExt != nullptr) {
          mod = b.extGetModule!(modExt);
          interactive = malloc<InteractiveInterface>();
          final id = 'interactive'.toNativeUtf8();
          try {
            final ok = b.extGetInterface!(
              modExt,
              id.cast(),
              interactive.cast(),
              sizeOf<InteractiveInterface>(),
            );
            if (ok == 0) {
              malloc.free(interactive);
              interactive = null;
            }
          } finally {
            malloc.free(id);
          }
        }
      }

      if (mod == null || mod == nullptr) {
        if (modExt != null && modExt != nullptr) {
          try {
            b.extDestroy!(modExt);
          } catch (_) {}
          modExt = null;
        }
        interactive = null;
        final err = malloc<Int32>();
        try {
          mod = b.createFromMemory2(
            data.cast(),
            bytes.length,
            null,
            nullptr,
            nullptr,
            nullptr,
            err,
            nullptr,
            nullptr,
          );
        } finally {
          malloc.free(err);
        }
      }
    } finally {
      malloc.free(data);
    }

    if (mod == nullptr) return null;

    final channels =
        math.max(1, b.getNumChannels?.call(mod) ?? 4).clamp(1, 64);
    b.setRepeatCount?.call(mod, 0);
    final secs = b.getDurationSeconds(mod);
    final duration = (secs.isFinite && secs > 0.05)
        ? Duration(milliseconds: (secs * 1000).round())
        : Duration.zero;

    b.setRenderParam(
      mod,
      kOpenmptRenderInterpolation,
      settings.interpolation.filterLength,
    );
    b.setRepeatCount?.call(mod, songLoop ? -1 : 0);
    if (startAt > Duration.zero) {
      b.setPositionSeconds(mod, startAt.inMilliseconds / 1000.0);
    }

    final format = PcmFormat(
      sampleRate: settings.sampleRate,
      channels: 2,
      encoding: PcmEncoding.f32le,
    );
    final source = await player.openPcmStream(
      format,
      play: play,
      maxBuffered: const Duration(seconds: 14),
      extras: extras,
    );

    final session = _Session(
      source: source,
      format: format,
      channelCount: channels,
      duration: duration,
      seekOffset: startAt < Duration.zero ? Duration.zero : startAt,
      songLoop: songLoop,
      bindings: b,
      mod: mod,
      modExt: modExt,
      interactive: interactive,
    );
    session._position =
        startAt < Duration.zero ? Duration.zero : startAt;
    unawaited(session._pump());
    return session;
  }

  void setSongLoop(bool value) {
    _songLoop = value;
    if (_stopped) return;
    try {
      // Apply immediately so mid-track loop toggles take effect without
      // restarting the module (OpenMPT restart-position when -1).
      _b.setRepeatCount?.call(_mod, value ? -1 : 0);
    } catch (_) {}
  }

  void setInterpolation(OpenmptInterpolation value) {
    if (_stopped) return;
    try {
      _b.setRenderParam(_mod, kOpenmptRenderInterpolation, value.filterLength);
    } catch (_) {}
  }

  void toggleMute(int channel) {
    if (channel < 0 || channel >= channelCount) return;
    final muted = !_muted[channel];
    _muted[channel] = muted;
    final inter = _interactive;
    final ext = _modExt;
    if (inter != null &&
        ext != null &&
        inter.ref.setChannelMuteStatus != nullptr) {
      try {
        inter.ref.setChannelMuteStatus
            .asFunction<int Function(Pointer<Void>, int, int)>()(
          ext,
          channel,
          muted ? 1 : 0,
        );
      } catch (_) {}
    }
  }

  Future<void> _pump() async {
    const frames = 1024;
    final buf = malloc<Float>(frames * 2);
    final waves = List.generate(channelCount, (_) => Float32List(128));
    final vu = List<double>.filled(channelCount, 0);
    final smoothVu = List<double>.filled(channelCount, 0);
    var scopeTick = 0;

    try {
      while (!_stopped) {
        final n = _b.readInterleavedFloatStereo(
          _mod,
          format.sampleRate,
          frames,
          buf,
        );
        if (_stopped) break;
        if (n <= 0) {
          if (_songLoop) {
            try {
              // Never seek(0): that ignores each module's restart order.
              // Re-assert infinite repeat so OpenMPT jumps to restart pos.
              _b.setRepeatCount?.call(_mod, -1);
              continue;
            } catch (_) {}
          }
          try {
            await source.close();
          } catch (_) {}
          return;
        }

        try {
          final secs = _b.getPositionSeconds(_mod);
          if (secs.isFinite && secs >= 0) {
            _position = Duration(milliseconds: (secs * 1000).round());
          }
        } catch (_) {}

        final outBytes = ByteData(n * 2 * 4);
        for (var i = 0; i < n * 2; i++) {
          outBytes.setFloat32(i * 4, buf[i], Endian.little);
        }
        source.add(outBytes.buffer.asUint8List());
        // Don't let backpressure starve the scope UI for long stretches.
        await source.ready.timeout(
          const Duration(milliseconds: 80),
          onTimeout: () {},
        );

        scopeTick++;
        if (_scopeCtrl.isClosed) continue;
        // ~30–40 Hz UI refresh.
        if (scopeTick % 2 != 0) continue;

        for (var c = 0; c < channelCount; c++) {
          if (_muted[c]) {
            vu[c] = 0;
            smoothVu[c] *= 0.7;
            continue;
          }
          final leftFn = _b.getChannelVuLeft;
          final rightFn = _b.getChannelVuRight;
          final monoFn = _b.getChannelVuMono;
          double raw;
          if (leftFn != null && rightFn != null) {
            raw = math.max(leftFn(_mod, c).abs(), rightFn(_mod, c).abs());
          } else if (monoFn != null) {
            raw = monoFn(_mod, c).abs();
          } else {
            var peak = 0.0;
            for (var i = 0; i < n; i += 8) {
              final m = (buf[i * 2] + buf[i * 2 + 1]).abs() * 0.5;
              if (m > peak) peak = m;
            }
            raw = peak;
          }
          vu[c] = raw.clamp(0.0, 1.0);
          smoothVu[c] = smoothVu[c] * 0.55 + vu[c] * 0.45;
        }

        final step = math.max(1, n ~/ waves[0].length);
        for (var c = 0; c < channelCount; c++) {
          final wave = waves[c];
          final level = smoothVu[c];
          if (_muted[c] || level < 0.0008) {
            for (var i = 0; i < wave.length; i++) {
              wave[i] *= 0.55;
            }
            continue;
          }
          // Per-channel pad: master PCM shaped by that channel's VU so the
          // grid moves from the first buffer (not only after a loop).
          final amp = (0.12 + level * 0.55).clamp(0.0, 0.72);
          final pan = channelCount <= 1
              ? 0.5
              : c / (channelCount - 1);
          var wi = 0;
          for (var i = 0; i < n && wi < wave.length; i += step) {
            final l = buf[i * 2];
            final r = buf[i * 2 + 1];
            final mid = l * (1.0 - pan) + r * pan;
            wave[wi++] = (mid * amp).clamp(-0.85, 0.85);
          }
          while (wi < wave.length) {
            wave[wi] = wave[wi - 1] * 0.85;
            wi++;
          }
        }

        final snap = ModuleChannelScopes(
          waves: [
            for (final w in waves) Float32List.fromList(w),
          ],
          muted: List<bool>.from(_muted),
          vu: List<double>.from(smoothVu),
        );
        latestScopes = snap;
        if (!_scopeCtrl.isClosed) {
          _scopeCtrl.add(snap);
        }
      }
    } catch (_) {
      if (!_stopped) {
        try {
          source.abort();
        } catch (_) {}
      }
    } finally {
      malloc.free(buf);
    }
  }

  Future<void> stop({bool abortPlayback = true}) async {
    if (_stopped) return;
    _stopped = true;
    try {
      if (abortPlayback) {
        source.abort();
      } else {
        await source.close();
      }
    } catch (_) {}
    try {
      if (_modExt != null && _modExt != nullptr) {
        _b.extDestroy!(_modExt!);
      } else if (_mod != nullptr) {
        _b.destroy(_mod);
      }
    } catch (_) {}
    if (_interactive != null) {
      malloc.free(_interactive!);
    }
    _mod = nullptr;
    _modExt = null;
    await _scopeCtrl.close();
  }
}
