import 'dart:async';

import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:material_expressive/material_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'l10n/app_strings.dart';
import 'screens/splash_screen.dart';
import 'services/discord_rich_presence.dart';
import 'services/player_controller.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'widgets/top_toast.dart';

class NazrinApp extends StatefulWidget {
  const NazrinApp({super.key});

  @override
  State<NazrinApp> createState() => _NazrinAppState();
}

class _NazrinAppState extends State<NazrinApp> with WidgetsBindingObserver {
  final _player = PlayerController();
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _player.onUserError = (message) {
      final ctx = _navigatorKey.currentContext;
      if (ctx == null) return;
      final s = AppStrings.of(ctx);
      TopToast.show(
        ctx,
        message: message.length > 160
            ? '${s.playbackError}: ${message.substring(0, 160)}…'
            : '${s.playbackError}: $message',
      );
    };
    unawaited(_bootstrapPlayer());
  }

  Future<void> _bootstrapPlayer() async {
    await _player.initialize();
    await DiscordRichPresence.instance.attach(_player);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Windows minimize often reports [hidden], not only paused/inactive.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _player.onAppBackgrounded();
    }
    if (state == AppLifecycleState.resumed) {
      _player.onAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(DiscordRichPresence.instance.dispose());
    unawaited(_player.persistSession());
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expressive = AppTheme.buildExpressive();
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState()..bootstrap()),
        ChangeNotifierProvider.value(value: _player),
      ],
      child: ExpressiveTheme(
        data: expressive,
        child: MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'Nazrin',
          debugShowCheckedModeBanner: false,
          theme: expressive.materialTheme,
          darkTheme: expressive.materialDarkTheme,
          themeMode: ThemeMode.dark,
          localeResolutionCallback: (locale, supported) {
            if (locale == null) return const Locale('en');
            if (locale.languageCode.toLowerCase().startsWith('es')) {
              return const Locale('es');
            }
            return const Locale('en');
          },
          supportedLocales: const [
            Locale('es'),
            Locale('en'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: const NazrinLaunch(),
        ),
      ),
    );
  }
}
