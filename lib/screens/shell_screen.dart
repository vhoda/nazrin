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
import '../widgets/player_route.dart';
import 'browser_screen.dart';
import 'home_screen.dart';
import 'servers_screen.dart';
import 'settings_screen.dart';

/// Lets Home jump to the Library tab without pushing a duplicate stack.
class ShellController extends InheritedWidget {
  const ShellController({
    super.key,
    required this.goToTab,
    required this.openLibraryServer,
    required super.child,
  });

  final void Function(int tab) goToTab;
  final Future<void> Function(ServerConfig server) openLibraryServer;

  static ShellController? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ShellController>();
  }

  static ShellController of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'ShellController not found');
    return scope!;
  }

  @override
  bool updateShouldNotify(covariant ShellController oldWidget) => false;
}

class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> with WidgetsBindingObserver {
  int _index = 0;
  bool _restoredFooter = false;
  bool _openingNowPlaying = false;
  AppLifecycleState? _lastLifecycle;
  final _homeNavKey = GlobalKey<NavigatorState>();
  final _serversNavKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final player = context.read<PlayerController>();
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      player.onAppBackgrounded();
    }
    if (state == AppLifecycleState.resumed) {
      player.onAppResumed();
      unawaited(player.refreshCovers());
      unawaited(player.flushPendingScrobbles());
      _openNowPlayingIfNeeded();
    }
    _lastLifecycle = state;
  }

  void _openNowPlayingIfNeeded() {
    if (_openingNowPlaying || !mounted) return;
    final player = context.read<PlayerController>();
    final fromBackground = _lastLifecycle == AppLifecycleState.paused ||
        _lastLifecycle == AppLifecycleState.inactive ||
        _lastLifecycle == AppLifecycleState.hidden;
    if (!fromBackground || player.footerTrack == null) return;
    // Already on Now Playing (root navigator).
    final root = Navigator.of(context, rootNavigator: true);
    if (root.canPop()) return;
    _openingNowPlaying = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _openingNowPlaying = false;
        return;
      }
      if (player.footerTrack != null &&
          !Navigator.of(context, rootNavigator: true).canPop()) {
        await openNowPlaying(context);
      }
      _openingNowPlaying = false;
    });
  }

  Future<void> _maybeRestoreSession() async {
    if (_restoredFooter) return;
    final state = context.read<AppState>();
    if (state.loading) return;
    _restoredFooter = true;
    final player = context.read<PlayerController>();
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

  void _goToTab(int tab) {
    if (tab < 0 || tab > 2) return;
    setState(() => _index = tab);
  }

  Future<void> _openLibraryServer(ServerConfig server) async {
    _goToTab(1);
    await Future<void>.delayed(Duration.zero);
    final nav = _serversNavKey.currentState;
    if (nav == null) return;
    nav.popUntil((route) => route.isFirst);
    await nav.push(
      appPageRoute(builder: (_) => BrowserScreen(server: server)),
    );
  }

  void _onTabSelected(int value) {
    if (value == _index) {
      final nav = switch (value) {
        0 => _homeNavKey.currentState,
        1 => _serversNavKey.currentState,
        _ => null,
      };
      nav?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() => _index = value);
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

    return ShellController(
      goToTab: _goToTab,
      openLibraryServer: _openLibraryServer,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          await _onWillPop();
        },
        // Flat shell under MaterialApp so footer→Now Playing Hero works again.
        child: Scaffold(
          body: IndexedStack(index: _index, children: pages),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayer(),
              NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _onTabSelected,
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
      ),
    );
  }
}
