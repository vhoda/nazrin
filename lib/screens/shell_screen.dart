import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/player_controller.dart';
import '../state/app_state.dart';
import '../widgets/app_page_route.dart';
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
  final _homeNavKey = GlobalKey<NavigatorState>();
  final _serversNavKey = GlobalKey<NavigatorState>();

  Future<void> _maybeRestoreSession() async {
    if (_restoredFooter) return;
    final state = context.read<AppState>();
    if (state.loading) return;
    _restoredFooter = true;
    final player = context.read<PlayerController>();
    // Cold start / return to app: restore queue silently — never auto-play.
    await player.restoreSession(autoplay: false);
    if (player.footerTrack != null) return;

    final event = state.continueListening.isNotEmpty
        ? state.continueListening.first
        : (state.recent.isNotEmpty ? state.recent.first : null);
    if (event == null) return;
    final server = state.servers.cast<ServerConfig?>().firstWhere(
          (s) => s?.id == event.serverId,
          orElse: () => null,
        );
    player.restoreLastPlayed(
      TrackItem(
        id: 'history-${event.serverId}-${event.trackPath}',
        serverId: event.serverId,
        protocol: server?.protocol ?? ServerProtocol.smb,
        title: event.title,
        path: event.trackPath,
        artist: event.artist,
        album: event.album,
        share: server?.share,
      ),
    );
  }

  Future<bool> _onWillPop() async {
    final nav = switch (_index) {
      0 => _homeNavKey.currentState,
      1 => _serversNavKey.currentState,
      _ => null,
    };
    if (nav != null && nav.canPop()) {
      nav.pop();
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final state = context.watch<AppState>();
    if (!state.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_maybeRestoreSession());
      });
    }

    final pages = [
      Navigator(
        key: _homeNavKey,
        onGenerateRoute: (_) => appPageRoute(
          builder: (_) => const HomeScreen(),
        ),
      ),
      Navigator(
        key: _serversNavKey,
        onGenerateRoute: (_) => appPageRoute(
          builder: (_) => const ServersScreen(),
        ),
      ),
      const SettingsScreen(),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && context.mounted) {
          // Root shell — ignore further pops.
        }
      },
      child: Scaffold(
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
                  icon: const Icon(Icons.library_music_outlined),
                  selectedIcon: const Icon(Icons.library_music_rounded),
                  label: s.libraries,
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
      ),
    );
  }
}
