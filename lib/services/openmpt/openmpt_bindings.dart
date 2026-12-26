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
        // Prefer our exported wrappers; fall back to raw openmpt_* if present.
        try {
          lib.lookup('nazrin_openmpt_module_create_from_memory2');
        } catch (_) {
          lib.lookup('openmpt_module_create_from_memory2');
        }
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
  int Function(Pointer<Void> mod)? getCurrentOrder;
  int Function(Pointer<Void> mod)? getCurrentRow;
  double Function(Pointer<Void> mod, int order, int row)? getTimeAtPosition;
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

  /// C-side interactive mute (avoids Dart Struct layout mismatch).
  int Function(Pointer<Void> modExt, int channel, int mute)? setChannelMute;
  int Function(Pointer<Void> modExt, int channel)? getChannelMute;

  bool get hasExt =>
      extCreateFromMemory != null &&
      extGetModule != null &&
      extDestroy != null &&
      extGetInterface != null;

  bool get hasMute => setChannelMute != null;

  bool get hasRepeatCount => setRepeatCount != null;
  bool get hasChannelVu =>
      getChannelVuMono != null || getChannelVuLeft != null;

  void _bind() {
    // lookupFunction needs concrete native types (no generic helpers).
    final createSym = _sym(
      'nazrin_openmpt_module_create_from_memory2',
      'openmpt_module_create_from_memory2',
    );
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
        )>(createSym);

    destroy = _lib.lookupFunction<Void Function(Pointer<Void>),
        void Function(Pointer<Void>)>(
      _sym('nazrin_openmpt_module_destroy', 'openmpt_module_destroy'),
    );

    setRenderParam = _lib.lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Int32),
        int Function(Pointer<Void>, int, int)>(
      _sym(
        'nazrin_openmpt_module_set_render_param',
        'openmpt_module_set_render_param',
      ),
    );

    getDurationSeconds = _lib.lookupFunction<Double Function(Pointer<Void>),
        double Function(Pointer<Void>)>(
      _sym(
        'nazrin_openmpt_module_get_duration_seconds',
        'openmpt_module_get_duration_seconds',
      ),
    );

    getPositionSeconds = _lib.lookupFunction<Double Function(Pointer<Void>),
        double Function(Pointer<Void>)>(
      _sym(
        'nazrin_openmpt_module_get_position_seconds',
        'openmpt_module_get_position_seconds',
      ),
    );

    setPositionSeconds = _lib.lookupFunction<
        Double Function(Pointer<Void>, Double),
        double Function(Pointer<Void>, double)>(
      _sym(
        'nazrin_openmpt_module_set_position_seconds',
        'openmpt_module_set_position_seconds',
      ),
    );

    getCurrentOrder = _tryBind(
      'nazrin_openmpt_module_get_current_order',
      'openmpt_module_get_current_order',
      (name) => _lib.lookupFunction<Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)>(name),
    );
    getCurrentRow = _tryBind(
      'nazrin_openmpt_module_get_current_row',
      'openmpt_module_get_current_row',
      (name) => _lib.lookupFunction<Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)>(name),
    );
    getTimeAtPosition = _tryBind(
      'nazrin_openmpt_module_get_time_at_position',
      'openmpt_module_get_time_at_position',
      (name) => _lib.lookupFunction<
          Double Function(Pointer<Void>, Int32, Int32),
          double Function(Pointer<Void>, int, int)>(name),
    );

    readInterleavedFloatStereo = _lib.lookupFunction<
        IntPtr Function(Pointer<Void>, Int32, IntPtr, Pointer<Float>),
        int Function(Pointer<Void>, int, int, Pointer<Float>)>(
      _sym(
        'nazrin_openmpt_module_read_interleaved_float_stereo',
        'openmpt_module_read_interleaved_float_stereo',
      ),
    );

    setRepeatCount = _tryBind(
      'nazrin_openmpt_module_set_repeat_count',
      'openmpt_module_set_repeat_count',
      (name) => _lib.lookupFunction<Int32 Function(Pointer<Void>, Int32),
          int Function(Pointer<Void>, int)>(name),
    );
    getNumChannels = _tryBind(
      'nazrin_openmpt_module_get_num_channels',
      'openmpt_module_get_num_channels',
      (name) => _lib.lookupFunction<Int32 Function(Pointer<Void>),
          int Function(Pointer<Void>)>(name),
    );
    getChannelVuMono = _tryBind(
      'nazrin_openmpt_module_get_current_channel_vu_mono',
      'openmpt_module_get_current_channel_vu_mono',
      (name) => _lib.lookupFunction<Float Function(Pointer<Void>, Int32),
          double Function(Pointer<Void>, int)>(name),
    );
    getChannelVuLeft = _tryBind(
      'nazrin_openmpt_module_get_current_channel_vu_left',
      'openmpt_module_get_current_channel_vu_left',
      (name) => _lib.lookupFunction<Float Function(Pointer<Void>, Int32),
          double Function(Pointer<Void>, int)>(name),
    );
    getChannelVuRight = _tryBind(
      'nazrin_openmpt_module_get_current_channel_vu_right',
      'openmpt_module_get_current_channel_vu_right',
      (name) => _lib.lookupFunction<Float Function(Pointer<Void>, Int32),
          double Function(Pointer<Void>, int)>(name),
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
          )>(
        _sym(
          'nazrin_openmpt_module_ext_create_from_memory',
          'openmpt_module_ext_create_from_memory',
        ),
      );
      extGetModule = _lib.lookupFunction<Pointer<Void> Function(Pointer<Void>),
          Pointer<Void> Function(Pointer<Void>)>(
        _sym(
          'nazrin_openmpt_module_ext_get_module',
          'openmpt_module_ext_get_module',
        ),
      );
      extDestroy = _lib.lookupFunction<Void Function(Pointer<Void>),
          void Function(Pointer<Void>)>(
        _sym(
          'nazrin_openmpt_module_ext_destroy',
          'openmpt_module_ext_destroy',
        ),
      );
      extGetInterface = _lib.lookupFunction<
          Int32 Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>, IntPtr),
          int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>, int)>(
        _sym(
          'nazrin_openmpt_module_ext_get_interface',
          'openmpt_module_ext_get_interface',
        ),
      );
    } catch (_) {
      extCreateFromMemory = null;
      extGetModule = null;
      extDestroy = null;
      extGetInterface = null;
    }

    setChannelMute = _tryBind(
      'nazrin_openmpt_set_channel_mute',
      'nazrin_openmpt_set_channel_mute',
      (name) => _lib.lookupFunction<
          Int32 Function(Pointer<Void>, Int32, Int32),
          int Function(Pointer<Void>, int, int)>(name),
    );
    getChannelMute = _tryBind(
      'nazrin_openmpt_get_channel_mute',
      'nazrin_openmpt_get_channel_mute',
      (name) => _lib.lookupFunction<Int32 Function(Pointer<Void>, Int32),
          int Function(Pointer<Void>, int)>(name),
    );
  }

  String _sym(String primary, String fallback) {
    try {
      _lib.lookup(primary);
      return primary;
    } catch (_) {
      return fallback;
    }
  }

  T? _tryBind<T>(String primary, String fallback, T Function(String name) bind) {
    try {
      return bind(_sym(primary, fallback));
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
