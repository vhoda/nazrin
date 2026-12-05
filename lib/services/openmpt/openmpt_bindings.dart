import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// libopenmpt C bindings resolved from the FFmpegKit shared library.
class OpenmptBindings {
  OpenmptBindings._(this._lib);

  final DynamicLibrary _lib;

  static OpenmptBindings? _instance;
  static String? _loadError;

  static OpenmptBindings? get instance => _instance;
  static String? get loadError => _loadError;
  static bool get isAvailable => _instance != null;

  static OpenmptBindings? tryLoad() {
    if (_instance != null) return _instance;
    Object? last;
    for (final open in _candidates()) {
      try {
        final lib = open();
        lib.lookup('openmpt_module_create_from_memory2');
        final bindings = OpenmptBindings._(lib);
        bindings._bind();
        _instance = bindings;
        _loadError = null;
        return bindings;
      } catch (e) {
        last = e;
      }
    }
    _loadError = '$last';
    return null;
  }

  static List<DynamicLibrary Function()> _candidates() {
    // Prefer the process image first: CI force-loads a full libopenmpt.a into
    // the iOS app so all openmpt_* (incl. ext mute / repeat / VU) are visible.
    final out = <DynamicLibrary Function()>[DynamicLibrary.process];
    if (Platform.isAndroid || Platform.isLinux) {
      out.add(() => DynamicLibrary.open('libopenmpt.so'));
      out.add(() => DynamicLibrary.open('libffmpegkit.so'));
    } else if (Platform.isIOS || Platform.isMacOS) {
      out.add(() => DynamicLibrary.open('libopenmpt.dylib'));
      out.add(
        () => DynamicLibrary.open('@rpath/ffmpegkit.framework/ffmpegkit'),
      );
      out.add(() => DynamicLibrary.open('ffmpegkit.framework/ffmpegkit'));
      out.add(() => DynamicLibrary.open('@rpath/libffmpegkit.dylib'));
      out.add(() => DynamicLibrary.open('libffmpegkit.dylib'));
    } else if (Platform.isWindows) {
      out.add(() => DynamicLibrary.open('libopenmpt.dll'));
      out.add(() => DynamicLibrary.open('libffmpegkit.dll'));
    }
    return out;
  }

  late final Pointer<Void> Function(
    Pointer<Void> data,
    int size,
    Pointer<NativeFunction<Void Function(Pointer<Utf8>, Pointer<Void>)>>?
        logfunc,
    Pointer<Void> loguser,
    Pointer<Void> errfunc,
    Pointer<Void> erruser,
    Pointer<Int32> error,
    Pointer<Pointer<Utf8>> errorMessage,
    Pointer<Void> ctls,
  ) createFromMemory2;

  late final void Function(Pointer<Void> mod) destroy;
  late final int Function(Pointer<Void> mod, int param, int value)
      setRenderParam;
  late final double Function(Pointer<Void> mod) getDurationSeconds;
  late final double Function(Pointer<Void> mod) getPositionSeconds;
  late final double Function(Pointer<Void> mod, double seconds)
      setPositionSeconds;
  late final int Function(
    Pointer<Void> mod,
    int sampleRate,
    int count,
    Pointer<Float> interleaved,
  ) readInterleavedFloatStereo;

  int Function(Pointer<Void> mod, int repeatCount)? setRepeatCount;
  int Function(Pointer<Void> mod)? getNumChannels;
  double Function(Pointer<Void> mod, int channel)? getChannelVuMono;
  double Function(Pointer<Void> mod, int channel)? getChannelVuLeft;
  double Function(Pointer<Void> mod, int channel)? getChannelVuRight;

  Pointer<Void> Function(
    Pointer<Void> data,
    int size,
    Pointer<Void> logfunc,
    Pointer<Void> loguser,
    Pointer<Void> errfunc,
    Pointer<Void> erruser,
    Pointer<Int32> error,
    Pointer<Pointer<Utf8>> errorMessage,
    Pointer<Void> ctls,
  )? extCreateFromMemory;
  Pointer<Void> Function(Pointer<Void> modExt)? extGetModule;
  void Function(Pointer<Void> modExt)? extDestroy;
  int Function(
    Pointer<Void> modExt,
    Pointer<Utf8> interfaceId,
    Pointer<Void> interface,
    int size,
  )? extGetInterface;

  bool get hasExt =>
      extCreateFromMemory != null &&
      extGetModule != null &&
      extDestroy != null &&
      extGetInterface != null;

  bool get hasRepeatCount => setRepeatCount != null;
  bool get hasChannelVu =>
      getChannelVuMono != null || getChannelVuLeft != null;

  void _bind() {
    createFromMemory2 = _lib.lookupFunction<
        Pointer<Void> Function(
          Pointer<Void>,
          IntPtr,
          Pointer<NativeFunction<Void Function(Pointer<Utf8>, Pointer<Void>)>>?,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Int32>,
          Pointer<Pointer<Utf8>>,
          Pointer<Void>,
        ),
        Pointer<Void> Function(
          Pointer<Void>,
          int,
          Pointer<NativeFunction<Void Function(Pointer<Utf8>, Pointer<Void>)>>?,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Int32>,
          Pointer<Pointer<Utf8>>,
          Pointer<Void>,
        )>('openmpt_module_create_from_memory2');

    destroy = _lib.lookupFunction<Void Function(Pointer<Void>),
        void Function(Pointer<Void>)>('openmpt_module_destroy');

    setRenderParam = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Int32),
        int Function(Pointer<Void>, int, int)>('openmpt_module_set_render_param');

    getDurationSeconds = _lib.lookupFunction<Double Function(Pointer<Void>),
        double Function(Pointer<Void>)>('openmpt_module_get_duration_seconds');

    getPositionSeconds = _lib.lookupFunction<Double Function(Pointer<Void>),
        double Function(Pointer<Void>)>('openmpt_module_get_position_seconds');

    setPositionSeconds = _lib.lookupFunction<
        Double Function(Pointer<Void>, Double),
        double Function(Pointer<Void>, double)>(
      'openmpt_module_set_position_seconds',
    );

    readInterleavedFloatStereo = _lib.lookupFunction<
        IntPtr Function(Pointer<Void>, Int32, IntPtr, Pointer<Float>),
        int Function(Pointer<Void>, int, int, Pointer<Float>)>(
      'openmpt_module_read_interleaved_float_stereo',
    );

    setRepeatCount = _tryLookup(
      'openmpt_module_set_repeat_count',
      () => _lib.lookupFunction<Int32 Function(Pointer<Void>, Int32),
          int Function(Pointer<Void>, int)>('openmpt_module_set_repeat_count'),
    );
    getNumChannels = _tryLookup(
      'openmpt_module_get_num_channels',
      () => _lib.lookupFunction<Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)>('openmpt_module_get_num_channels'),
    );
    getChannelVuMono = _tryLookup(
      'openmpt_module_get_current_channel_vu_mono',
      () => _lib.lookupFunction<Float Function(Pointer<Void>, Int32),
          double Function(Pointer<Void>, int)>(
        'openmpt_module_get_current_channel_vu_mono',
      ),
    );
    getChannelVuLeft = _tryLookup(
      'openmpt_module_get_current_channel_vu_left',
      () => _lib.lookupFunction<Float Function(Pointer<Void>, Int32),
          double Function(Pointer<Void>, int)>(
        'openmpt_module_get_current_channel_vu_left',
      ),
    );
    getChannelVuRight = _tryLookup(
      'openmpt_module_get_current_channel_vu_right',
      () => _lib.lookupFunction<Float Function(Pointer<Void>, Int32),
          double Function(Pointer<Void>, int)>(
        'openmpt_module_get_current_channel_vu_right',
      ),
    );

    try {
      extCreateFromMemory = _lib.lookupFunction<
          Pointer<Void> Function(
            Pointer<Void>,
            IntPtr,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Int32>,
            Pointer<Pointer<Utf8>>,
            Pointer<Void>,
          ),
          Pointer<Void> Function(
            Pointer<Void>,
            int,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Int32>,
            Pointer<Pointer<Utf8>>,
            Pointer<Void>,
          )>('openmpt_module_ext_create_from_memory');
      extGetModule = _lib.lookupFunction<Pointer<Void> Function(Pointer<Void>),
          Pointer<Void> Function(Pointer<Void>)>(
        'openmpt_module_ext_get_module',
      );
      extDestroy = _lib.lookupFunction<Void Function(Pointer<Void>),
          void Function(Pointer<Void>)>('openmpt_module_ext_destroy');
      extGetInterface = _lib.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>, IntPtr),
          int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>, int)>(
        'openmpt_module_ext_get_interface',
      );
    } catch (_) {
      extCreateFromMemory = null;
      extGetModule = null;
      extDestroy = null;
      extGetInterface = null;
    }
  }

  T? _tryLookup<T>(String name, T Function() bind) {
    try {
      _lib.lookup(name);
      return bind();
    } catch (_) {
      return null;
    }
  }
}

/// OPENMPT_MODULE_RENDER_INTERPOLATIONFILTER_LENGTH
const int kOpenmptRenderInterpolation = 3;

/// Matches openmpt_module_ext_interface_interactive field order.
final class InteractiveInterface extends Struct {
  external Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int32)>>
      setCurrentSpeed;
  external Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int32)>>
      setCurrentTempo;
  external Pointer<NativeFunction<Int32 Function(Pointer<Void>, Double)>>
      setTempoFactor;
  external Pointer<NativeFunction<Double Function(Pointer<Void>)>>
      getTempoFactor;
  external Pointer<NativeFunction<Int32 Function(Pointer<Void>, Double)>>
      setPitchFactor;
  external Pointer<NativeFunction<Double Function(Pointer<Void>)>>
      getPitchFactor;
  external Pointer<NativeFunction<Int32 Function(Pointer<Void>, Double)>>
      setGlobalVolume;
  external Pointer<NativeFunction<Double Function(Pointer<Void>)>>
      getGlobalVolume;
  external Pointer<
          NativeFunction<Int32 Function(Pointer<Void>, Int32, Double)>>
      setChannelVolume;
  external Pointer<NativeFunction<Double Function(Pointer<Void>, Int32)>>
      getChannelVolume;
  external Pointer<
          NativeFunction<Int32 Function(Pointer<Void>, Int32, Int32)>>
      setChannelMuteStatus;
  external Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int32)>>
      getChannelMuteStatus;
  external Pointer<
          NativeFunction<Int32 Function(Pointer<Void>, Int32, Int32)>>
      setInstrumentMuteStatus;
  external Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int32)>>
      getInstrumentMuteStatus;
  external Pointer<
      NativeFunction<
          Int32 Function(Pointer<Void>, Int32, Int32, Double, Double)>> playNote;
  external Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int32)>>
      stopNote;
}
