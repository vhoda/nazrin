import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'shell_screen.dart';

/// First Flutter frame: only the word Nazrin, matching the native splash.
class NazrinSplashScreen extends StatelessWidget {
  const NazrinSplashScreen({super.key});

  static const background = Color(0xFF121018);

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: background,
      body: Center(
        child: Text(
          'Nazrin',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 42,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
            height: 1,
          ),
        ),
      ),
    );
  }
}

class NazrinLaunch extends StatefulWidget {
  const NazrinLaunch({super.key});

  @override
  State<NazrinLaunch> createState() => _NazrinLaunchState();
}

class _NazrinLaunchState extends State<NazrinLaunch> {
  static const _minVisible = Duration(milliseconds: 700);
  bool _minElapsed = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_minVisible, () {
      if (mounted) setState(() => _minElapsed = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loading = context.watch<AppState>().loading;
    if (loading || !_minElapsed) {
      return const NazrinSplashScreen();
    }
    return const ShellScreen();
  }
}
