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

  /// Audible playhead: mpv playback time mapped onto the module clock.
  Duration audiblePosition(Duration mpvPosition) =>
      _s.audiblePosition(mpvPosition);

  /// OpenMPT render head. Ahead of the speakers by the PCM cache.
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

  /// Seek inside the live module without rebuilding the PCM pipeline.
  void seekTo(Duration target, {Duration mpvPosition = Duration.zero}) =>
      _s.seekTo(target, mpvPosition: mpvPosition);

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
  }) : _songLoop = songLoop,
       _b = bindings,
       _mod = mod,
       _modExt = modExt,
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
  final List<bool> _muted;

  bool _stopped = false;
  /// Fallback sample clock if order/row timing is unavailable.
  int _clockSamples = 0;
  /// Samples pushed into the PCM stream since it opened.
  int _writtenSamples = 0;
  int _cachedOrder = -1;
  int _cachedRow = -1;
  Duration? _cachedOrderRowTime;
  Duration _moduleAnchor = Duration.zero;
  Duration _mpvAnchor = Duration.zero;
  Duration? _lastWriteTime;
  int? _pendingLoopSample;
  Duration _pendingLoopRestart = Duration.zero;
  ModuleChannelScopes? latestScopes;
  final _scopeCtrl = StreamController<ModuleChannelScopes>.broadcast();

  Stream<ModuleChannelScopes> get channelScopes => _scopeCtrl.stream;
  List<bool> get mutedChannels => List.unmodifiable(_muted);
  bool get supportsMute => _modExt != null && _modExt != nullptr && _b.hasMute;

  Duration get position => _writePosition();

  /// What the speakers are playing. The render head runs ahead by the
  /// mpv PCM cache (often 15–20 s), so the scrubber must not use it raw.
  Duration audiblePosition(Duration mpvPosition) {
    final played = mpvPosition < Duration.zero ? Duration.zero : mpvPosition;
    final rate = format.sampleRate;
    final pending = _pendingLoopSample;
    if (pending != null && rate > 0) {
      final playedSamples =
          (played.inMicroseconds * rate / Duration.microsecondsPerSecond)
              .round();
      if (playedSamples >= pending) {
        _moduleAnchor = _pendingLoopRestart;
        _mpvAnchor = Duration(
          microseconds:
              (pending * Duration.microsecondsPerSecond / rate).round(),
        );
        _pendingLoopSample = null;
      }
    }
    var delta = played - _mpvAnchor;
    if (delta < Duration.zero) delta = Duration.zero;
    final audible = _moduleAnchor + delta;
    return audible < Duration.zero ? Duration.zero : audible;
  }

  Duration _writePosition() {
    final tracked = _positionFromOrderRow();
    if (tracked != null) return tracked;
    final rate = format.sampleRate;
    if (rate <= 0 || _clockSamples <= 0) return Duration.zero;
    return Duration(milliseconds: (_clockSamples * 1000) ~/ rate);
  }

  void _noteWriteHead() {
    final write = _writePosition();
    final prev = _lastWriteTime;
    if (prev != null &&
        write + const Duration(milliseconds: 800) < prev) {
      _pendingLoopSample = _writtenSamples;
      _pendingLoopRestart = write;
    }
    _lastWriteTime = write;
  }

  Duration? _positionFromOrderRow() {
    if (_stopped || _mod == nullptr) return null;
    final orderFn = _b.getCurrentOrder;
    final rowFn = _b.getCurrentRow;
    final timeFn = _b.getTimeAtPosition;
    if (orderFn == null || rowFn == null || timeFn == null) return null;
    try {
      final order = orderFn(_mod);
      final row = rowFn(_mod);
      if (order < 0 || row < 0) return null;
      if (order == _cachedOrder &&
          row == _cachedRow &&
          _cachedOrderRowTime != null) {
        return _cachedOrderRowTime;
      }
      final secs = timeFn(_mod, order, row);
      if (!secs.isFinite || secs < 0) return null;
      final tracked = Duration(milliseconds: (secs * 1000).round());
      _cachedOrder = order;
      _cachedRow = row;
      _cachedOrderRowTime = tracked;
      return tracked;
    } catch (_) {
      return null;
    }
  }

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
        } else {
          modExt = null;
        }
      }

      if (mod == null || mod == nullptr) {
        if (modExt != null && modExt != nullptr) {
          try {
            b.extDestroy!(modExt);
          } catch (_) {}
          modExt = null;
        }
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

    final channels = math.max(1, b.getNumChannels?.call(mod) ?? 4).clamp(1, 64);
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
    // Tiny buffer so mute / interp / seek become audible immediately.
    // The old 14s buffer made the scrubber sit ~halfway and mute lag hard.
    final source = await player.openPcmStream(
      format,
      play: play,
      maxBuffered: const Duration(milliseconds: 280),
      lowLatency: true,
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
    );
    final start = startAt < Duration.zero ? Duration.zero : startAt;
    session._clockSamples =
        ((start.inMilliseconds / 1000.0) * format.sampleRate).round();
    session._moduleAnchor = start;
    session._mpvAnchor = Duration.zero;
    session._lastWriteTime = start;
    unawaited(session._pump());
    return session;
  }

  void setSongLoop(bool value) {
    _songLoop = value;
    if (_stopped) return;
    try {
      _b.setRepeatCount?.call(_mod, value ? -1 : 0);
    } catch (_) {}
  }

  void setInterpolation(OpenmptInterpolation value) {
    if (_stopped) return;
    try {
      _b.setRenderParam(_mod, kOpenmptRenderInterpolation, value.filterLength);
    } catch (_) {}
  }

  void seekTo(Duration target, {Duration mpvPosition = Duration.zero}) {
    if (_stopped) return;
    final t = target < Duration.zero ? Duration.zero : target;
    final secs = t.inMilliseconds / 1000.0;
    try {
      _b.setPositionSeconds(_mod, secs);
      _clockSamples =
          ((t.inMilliseconds / 1000.0) * format.sampleRate).round();
      _cachedOrder = -1;
      _cachedRow = -1;
      _cachedOrderRowTime = null;
      _moduleAnchor = t;
      _mpvAnchor = mpvPosition < Duration.zero ? Duration.zero : mpvPosition;
      _pendingLoopSample = null;
      _lastWriteTime = t;
    } catch (_) {}
  }

  void toggleMute(int channel) {
    if (channel < 0 || channel >= channelCount) return;
    final muted = !_muted[channel];
    _muted[channel] = muted;
    final ext = _modExt;
    final setMute = _b.setChannelMute;
    if (ext != null && ext != nullptr && setMute != null) {
      try {
        setMute(ext, channel, muted ? 1 : 0);
      } catch (_) {}
    }
    // Push a scope frame so the pad flips to MUTE immediately.
    final snap = latestScopes;
    if (snap != null && !_scopeCtrl.isClosed) {
      final next = ModuleChannelScopes(
        waves: [
          for (var i = 0; i < snap.waves.length; i++)
            i == channel && muted
                ? Float32List(snap.waves[i].length)
                : snap.waves[i],
        ],
        muted: List<bool>.from(_muted),
        vu: [
          for (var i = 0; i < snap.vu.length; i++)
            i == channel && muted ? 0.0 : snap.vu[i],
        ],
      );
      latestScopes = next;
      _scopeCtrl.add(next);
    }
  }

  Future<void> _pump() async {
    const frames = 512;
    final buf = malloc<Float>(frames * 2);
    final waves = List.generate(channelCount, (_) => Float32List(96));
    final vu = List<double>.filled(channelCount, 0);
    final smoothVu = List<double>.filled(channelCount, 0);
    final phase = List<double>.filled(channelCount, 0);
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
              _b.setRepeatCount?.call(_mod, -1);
              continue;
            } catch (_) {}
          }
          try {
            await source.close();
          } catch (_) {}
          return;
        }

        _clockSamples += n;
        _writtenSamples += n;
        _noteWriteHead();

        final outBytes = ByteData(n * 2 * 4);
        for (var i = 0; i < n * 2; i++) {
          outBytes.setFloat32(i * 4, buf[i], Endian.little);
        }
        source.add(outBytes.buffer.asUint8List());
        await source.ready;

        scopeTick++;
        if (_scopeCtrl.isClosed) continue;
        // ~25 Hz scopes — enough motion, less UI jank.
        if (scopeTick % 3 != 0) continue;

        // Gate: OpenMPT VU is note-velocity based; ignore noise floor so
        // silent pattern channels stay flat (don't fake activity on all pads).
        const gate = 0.045;
        for (var c = 0; c < channelCount; c++) {
          if (_muted[c]) {
            vu[c] = 0;
            smoothVu[c] = 0;
            continue;
          }
          final leftFn = _b.getChannelVuLeft;
          final rightFn = _b.getChannelVuRight;
          final monoFn = _b.getChannelVuMono;
          double raw = 0;
          if (leftFn != null && rightFn != null) {
            raw = math.max(leftFn(_mod, c).abs(), rightFn(_mod, c).abs());
          } else if (monoFn != null) {
            raw = monoFn(_mod, c).abs();
          }
          if (raw < gate) {
            vu[c] = 0;
            smoothVu[c] = 0;
          } else {
            vu[c] = raw.clamp(0.0, 1.0);
            smoothVu[c] = smoothVu[c] * 0.35 + vu[c] * 0.65;
            if (smoothVu[c] < gate) smoothVu[c] = 0;
          }
        }

        // Wave only on channels that are actually sounding.
        for (var c = 0; c < channelCount; c++) {
          final wave = waves[c];
          final level = smoothVu[c];
          if (_muted[c] || level < gate) {
            wave.fillRange(0, wave.length, 0);
            continue;
          }
          final amp = (level * 0.85).clamp(0.0, 0.8);
          final step = 0.4 + (c % 7) * 0.09 + level * 0.5;
          for (var i = 0; i < wave.length; i++) {
            phase[c] += step;
            final t = phase[c];
            final s = math.sin(t) + 0.28 * math.sin(t * 3 + c * 0.7);
            wave[i] = (s * amp).clamp(-0.85, 0.85);
          }
        }

        final snap = ModuleChannelScopes(
          waves: [for (final w in waves) Float32List.fromList(w)],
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
    _mod = nullptr;
    _modExt = null;
    await _scopeCtrl.close();
  }
}
