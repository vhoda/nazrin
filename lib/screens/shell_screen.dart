import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/library_play_all_service.dart';
import '../services/player_controller.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page_route.dart';
import '../widgets/mini_player.dart';
import '../widgets/play_all_mode_sheet.dart';
import '../widgets/player_route.dart';
import '../widgets/top_toast.dart';
import 'browser_screen.dart';
import 'home_screen.dart';
import 'liked_screen.dart';
import 'playlists_screen.dart';
import 'servers_screen.dart';
import 'settings_screen.dart';

/// Lets Home jump to the Library tab without pushing a duplicate stack.
class ShellController extends InheritedWidget {
  const ShellController({
    super.key,
    required this.goToTab,
    required this.openLibraryServer,
    required this.playLibraryEverything,
    required super.child,
  });

  final void Function(int tab) goToTab;
  final Future<void> Function(ServerConfig server) openLibraryServer;
  final Future<void> Function(ServerConfig server) playLibraryEverything;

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
  bool _buildingPlayAll = false;
  AppLifecycleState? _lastLifecycle;
  final _homeNavKey = GlobalKey<NavigatorState>();
  final _serversNavKey = GlobalKey<NavigatorState>();
  final _likedNavKey = GlobalKey<NavigatorState>();
  final _playlistsNavKey = GlobalKey<NavigatorState>();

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
    // Windows minimize → [hidden]; still flush listen clock + keep session.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      player.onAppBackgrounded();
    }
    if (state == AppLifecycleState.resumed) {
      player.onAppResumed();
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
      2 => _likedNavKey.currentState,
      3 => _playlistsNavKey.currentState,
      _ => null,
    };
    if (nav != null && nav.canPop()) {
      nav.pop();
      return false;
    }
    return true;
  }

  void _goToTab(int tab) {
    if (tab < 0 || tab > 4) return;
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

  bool get _isDesktop =>
      !kIsWeb &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  Future<void> _playLibraryEverything(ServerConfig server) async {
    if (_buildingPlayAll) return;
    final mode = await showPlayAllModeSheet(context);
    if (!mounted || mode == null) return;
    final s = AppStrings.of(context);
    setState(() => _buildingPlayAll = true);
    var lastShown = 0;
    if (_isDesktop) {
      TopToast.showProgress(context, message: s.buildingPlayAllCount(0));
    } else {
      TopToast.show(context, message: s.buildingPlayAll, isError: false);
    }
    try {
      final state = context.read<AppState>();
      final tracks = await LibraryPlayAllService(state).collect(
        server: server,
        onProgress: _isDesktop
            ? (count) {
                if (count == 1 || count - lastShown >= 5) {
                  lastShown = count;
                  TopToast.update(s.buildingPlayAllCount(count));
                }
              }
            : null,
      );
      if (!mounted) return;
      if (tracks.isEmpty) {
        TopToast.show(context, message: s.noAudioInFolder, isError: false);
        return;
      }
      if (_isDesktop) {
        TopToast.update(s.buildingPlayAllCount(tracks.length));
      }
      await context.read<PlayerController>().playTracks(
            tracks,
            startIndex: 0,
            shuffleEnabled: mode == PlayAllMode.shuffleAll,
          );
      TopToast.hide();
    } catch (error) {
      if (mounted) {
        TopToast.show(context, message: '$error');
      }
    } finally {
      if (mounted) setState(() => _buildingPlayAll = false);
      if (_isDesktop) TopToast.hide();
    }
  }

  void _onTabSelected(int value) {
    if (value == _index) {
      final nav = switch (value) {
        0 => _homeNavKey.currentState,
        1 => _serversNavKey.currentState,
        2 => _likedNavKey.currentState,
        3 => _playlistsNavKey.currentState,
        _ => null,
      };
      nav?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() => _index = value);
  }

  IconData _iconFor(ServerProtocol protocol) {
    return switch (protocol) {
      ServerProtocol.smb => Icons.folder_shared_rounded,
      ServerProtocol.sftp => Icons.terminal_rounded,
      ServerProtocol.ftps => Icons.lock_rounded,
      ServerProtocol.ftp => Icons.cloud_rounded,
      ServerProtocol.https => Icons.cloud_done_rounded,
      ServerProtocol.local => Icons.folder_rounded,
    };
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
      Navigator(
        key: _likedNavKey,
        onGenerateRoute: (_) => appPageRoute(
          builder: (_) => const LikedScreen(),
        ),
      ),
      Navigator(
        key: _playlistsNavKey,
        onGenerateRoute: (_) => appPageRoute(
          builder: (_) => const PlaylistsScreen(),
        ),
      ),
      const SettingsScreen(),
    ];

    final body = IndexedStack(index: _index, children: pages);
    final miniAndNav = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const MiniPlayer(),
        if (!Platform.isWindows)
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
                icon: const Icon(Icons.favorite_border_rounded),
                selectedIcon: const Icon(Icons.favorite_rounded),
                label: s.liked,
              ),
              NavigationDestination(
                icon: const Icon(Icons.queue_music_outlined),
                selectedIcon: const Icon(Icons.queue_music_rounded),
                label: s.playlists,
              ),
              NavigationDestination(
                icon: const Icon(Icons.tune_outlined),
                selectedIcon: const Icon(Icons.tune_rounded),
                label: s.settings,
              ),
            ],
          ),
      ],
    );

    return ShellController(
      goToTab: _goToTab,
      openLibraryServer: _openLibraryServer,
      playLibraryEverything: _playLibraryEverything,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          await _onWillPop();
        },
        child: Platform.isWindows
            ? Scaffold(
                body: Row(
                  children: [
                    _WindowsSidebar(
                      selectedIndex: _index,
                      servers: state.servers,
                      buildingPlayAll: _buildingPlayAll,
                      onSelectTab: _onTabSelected,
                      onOpenLibrary: _openLibraryServer,
                      onPlayEverything: _playLibraryEverything,
                      iconFor: _iconFor,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(child: body),
                          miniAndNav,
                        ],
                      ),
                    ),
                  ],
                ),
              )
            : Scaffold(
                body: body,
                bottomNavigationBar: miniAndNav,
              ),
      ),
    );
  }
}

class _WindowsSidebar extends StatelessWidget {
  const _WindowsSidebar({
    required this.selectedIndex,
    required this.servers,
    required this.buildingPlayAll,
    required this.onSelectTab,
    required this.onOpenLibrary,
    required this.onPlayEverything,
    required this.iconFor,
  });

  final int selectedIndex;
  final List<ServerConfig> servers;
  final bool buildingPlayAll;
  final void Function(int) onSelectTab;
  final Future<void> Function(ServerConfig) onOpenLibrary;
  final Future<void> Function(ServerConfig) onPlayEverything;
  final IconData Function(ServerProtocol) iconFor;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: const Color(0xFF0E0C14),
      child: SizedBox(
        width: 248,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 16, 12),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/brand/nazrin_icon.png',
                        width: 32,
                        height: 32,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.album_rounded,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      s.appName,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ],
                ),
              ),
              _SideItem(
                icon: Icons.home_rounded,
                label: s.home,
                selected: selectedIndex == 0,
                onTap: () => onSelectTab(0),
              ),
              _SideItem(
                icon: Icons.library_music_rounded,
                label: s.libraries,
                selected: selectedIndex == 1,
                onTap: () => onSelectTab(1),
              ),
              _SideItem(
                icon: Icons.favorite_rounded,
                label: s.liked,
                selected: selectedIndex == 2,
                onTap: () => onSelectTab(2),
              ),
              _SideItem(
                icon: Icons.queue_music_rounded,
                label: s.playlists,
                selected: selectedIndex == 3,
                onTap: () => onSelectTab(3),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 16, 6),
                child: Text(
                  s.libraries.toUpperCase(),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    if (servers.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 8,
                        ),
                        child: Text(
                          s.connectNas,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      )
                    else
                      for (final server in servers)
                        _SideLibraryItem(
                          title: server.name,
                          subtitle: server.protocol.label,
                          icon: iconFor(server.protocol),
                          busy: buildingPlayAll,
                          onOpen: () => onOpenLibrary(server),
                          onPlayEverything: () => onPlayEverything(server),
                        ),
                  ],
                ),
              ),
              _SideItem(
                icon: Icons.tune_rounded,
                label: s.settings,
                selected: selectedIndex == 4,
                onTap: () => onSelectTab(4),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: selected
            ? AppTheme.seed.withValues(alpha: 0.22)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SideLibraryItem extends StatelessWidget {
  const _SideLibraryItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.busy,
    required this.onOpen,
    required this.onPlayEverything,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onPlayEverything;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
            child: Row(
              children: [
                Icon(icon, size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: s.playEverything,
                  onPressed: busy ? null : onPlayEverything,
                  icon: const Icon(Icons.play_circle_outline_rounded, size: 22),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
