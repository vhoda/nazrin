import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app.dart';
import 'services/windows_desktop_shortcut.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  MpvAudioKit.ensureInitialized();
  if (Platform.isWindows) {
    // Fire-and-forget: shortcut creation must not block startup.
    WindowsDesktopShortcut.ensureCreated();
  }
  runApp(const NazrinApp());
}
