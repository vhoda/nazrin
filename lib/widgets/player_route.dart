import 'package:material_ui/material_ui.dart';

import '../screens/now_playing_screen.dart';

Future<T?> openNowPlaying<T>(BuildContext context) {
  // Root navigator = MaterialApp stack (above tab Navigators) so the
  // footer Hero (`nazrin-cover`) can fly into Now Playing again.
  return Navigator.of(context, rootNavigator: true).push<T>(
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
        // Keep transitions light so the Hero flight stays visible.
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}
