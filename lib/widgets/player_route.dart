import 'package:material_ui/material_ui.dart';

import '../screens/now_playing_screen.dart';

Future<T?> openNowPlaying<T>(BuildContext context) {
  return Navigator.of(context).push<T>(
    PageRouteBuilder<T>(
      // Opaque so the folder list never bleeds through during the open animation.
      opaque: true,
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 420),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (context, animation, secondaryAnimation) {
        return const NowPlayingScreen();
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
              child: child,
            ),
          ),
        );
      },
    ),
  );
}
