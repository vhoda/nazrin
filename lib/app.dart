import 'package:material_expressive/material_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'screens/shell_screen.dart';
import 'services/player_controller.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';

class AuraApp extends StatelessWidget {
  const AuraApp({super.key});

  @override
  Widget build(BuildContext context) {
    final expressive = AppTheme.buildExpressive();
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => AppState()..bootstrap(),
        ),
        ChangeNotifierProvider(
          create: (_) => PlayerController()..initialize(),
        ),
      ],
      child: ExpressiveTheme(
        data: expressive,
        child: MaterialApp(
          title: 'Aura Player',
          debugShowCheckedModeBanner: false,
          theme: expressive.materialTheme,
          darkTheme: expressive.materialDarkTheme,
          themeMode: ThemeMode.dark,
          home: const ShellScreen(),
        ),
      ),
    );
  }
}
