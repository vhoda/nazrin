import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/player_controller.dart';
import '../state/app_state.dart';
import '../widgets/mini_player.dart';
import 'home_screen.dart';
import 'servers_screen.dart';
import 'settings_screen.dart';

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _index = 0;
  bool _restoredFooter = false;

  void _maybeRestoreFooter() {
    if (_restoredFooter) return;
    final state = context.read<AppState>();
    if (state.loading) return;
    _restoredFooter = true;
    final event = state.continueListening.isNotEmpty
        ? state.continueListening.first
        : (state.recent.isNotEmpty ? state.recent.first : null);
    if (event == null) return;
    context.read<PlayerController>().restoreLastPlayed(
          TrackItem(
            id: 'history-${event.serverId}-${event.trackPath}',
            serverId: event.serverId,
            protocol: ServerProtocol.smb,
            title: event.title,
            path: event.trackPath,
            artist: event.artist,
            album: event.album,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final state = context.watch<AppState>();
    if (!state.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeRestoreFooter());
    }

    final pages = const [
      HomeScreen(),
      ServersScreen(),
      SettingsScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (value) => setState(() => _index = value),
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home_rounded),
                label: s.home,
              ),
              NavigationDestination(
                icon: const Icon(Icons.dns_outlined),
                selectedIcon: const Icon(Icons.dns_rounded),
                label: s.servers,
              ),
              NavigationDestination(
                icon: const Icon(Icons.tune_outlined),
                selectedIcon: const Icon(Icons.tune_rounded),
                label: s.settings,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
