import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/playback_event.dart';
import '../models/saved_track.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/audio_extensions.dart';
import '../services/cover_art_service.dart';
import '../services/local_folder_picker.dart';
import '../services/player_controller.dart';
import '../services/saved_playback.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/add_library_sheet.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/app_page_route.dart';
import '../widgets/cover_placeholder.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';
import '../widgets/like_button.dart';
import '../widgets/saved_track_cover.dart';
import '../widgets/top_toast.dart';
import 'browser_screen.dart';
import 'playlist_detail_screen.dart';
import 'server_editor_screen.dart';
import 'shell_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;

    return CustomScrollView(
      slivers: [
          ContenedorHero(s: s, scheme: scheme),
        if (state.loading)
          const SliverFillRemaining(
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          ContenedorLibrariesHeader(s: s),
          ContenedorServers(s: s, scheme: scheme, state: state),
          ContenedorLiked(s: s),
          ContenedorPlaylists(s: s),
          SliverToBoxAdapter(child: _SectionHeader(title: s.continueListening)),
          SliverToBoxAdapter(
            child: state.continueListening.isEmpty
                ? InsetGroup(
                    children: [
                      InsetTile(
                        title: s.noHistoryYet,
                        subtitle: s.noHistoryHint,
                        leading: const Icon(Icons.headphones_rounded),
                        trailing: null,
                      ),
                    ],
                  )
                : SizedBox(
                    height: 214,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: state.continueListening.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        return _ContinueCard(
                          event: state.continueListening[index],
                          unknownArtist: s.unknownArtist,
                        );
                      },
                    ),
                  ),
          ),
          ContenedorRecientes(s: s),
          const ContenedorEspacioFinal(),
        ],
      ],
    );
  }

  static Future<void> _openEditor(BuildContext context) async {
    final choice = await showAddLibrarySheet(context);
    if (!context.mounted || choice == null) return;
    if (choice == AddLibraryChoice.local) {
      final s = AppStrings.of(context);
      try {
        final saved = await LocalFolderPicker().pickAndSave();
        if (!context.mounted) return;
        if (saved == null) {
          TopToast.show(context, message: s.localFolderMissing, isError: false);
          return;
        }
        await context.read<AppState>().refresh();
        if (!context.mounted) return;
        TopToast.show(context, message: s.localFolderSaved, isError: false);
        await _openBrowser(context, saved);
      } catch (error) {
        if (context.mounted) {
          TopToast.show(context, message: '$error');
        }
      }
      return;
    }
    await Navigator.of(context)
        .push(appPageRoute(builder: (_) => const ServerEditorScreen()));
    if (context.mounted) {
      await context.read<AppState>().refresh();
    }
  }

  static Future<void> _openBrowser(
    BuildContext context,
    ServerConfig server,
  ) async {
    await Navigator.of(context)
        .push(appPageRoute(builder: (_) => BrowserScreen(server: server)));
  }

  /// Prefer the Library bottom-tab stack instead of nesting Browser under Home.
  static Future<void> _openLibrary(
    BuildContext context,
    ServerConfig server,
  ) async {
    final shell = ShellController.maybeOf(context);
    if (shell != null) {
      await shell.openLibraryServer(server);
      return;
    }
    await _openBrowser(context, server);
  }

  static Future<void> playEvent(
    BuildContext context,
    PlaybackEvent event,
  ) async {
    try {
      await context.read<PlayerController>().playHistoryEvent(event);
    } catch (error) {
      if (context.mounted) {
        TopToast.show(context, message: '$error');
      }
    }
  }

  static IconData iconFor(ServerProtocol protocol) {
    return switch (protocol) {
      ServerProtocol.smb => Icons.folder_shared_rounded,
      ServerProtocol.sftp => Icons.terminal_rounded,
      ServerProtocol.ftps => Icons.lock_rounded,
      ServerProtocol.ftp => Icons.cloud_rounded,
      ServerProtocol.https => Icons.cloud_done_rounded,
      ServerProtocol.local => Icons.folder_rounded,
    };
  }
}

class ContenedorServers extends StatelessWidget {
  const ContenedorServers({
    super.key,
    required this.s,
    required this.scheme,
    required this.state,
  });

  final AppStrings s;
  final ColorScheme scheme;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: InsetGroup(
        children: [
          if (state.servers.isEmpty)
            InsetTile(
              title: s.addServer,
              subtitle: s.addServerHint,
              leading: CircleAvatar(
                backgroundColor: scheme.primaryContainer,
                child: Icon(Icons.add, color: scheme.onPrimaryContainer),
              ),
              onTap: () => HomeScreen._openEditor(context),
            )
          else
            for (final server in state.servers.take(8))
              InsetTile(
                title: server.name,
                subtitle: server.isLocal
                    ? '${server.protocol.label} · ${server.name}'
                    : '${server.protocol.label} · ${server.host}',
                leading: CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(
                    HomeScreen.iconFor(server.protocol),
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                trailing: IconButton(
                  tooltip: s.playEverything,
                  onPressed: () {
                    final shell = ShellController.maybeOf(context);
                    if (shell != null) {
                      shell.playLibraryEverything(server);
                    }
                  },
                  icon: const Icon(Icons.play_circle_outline_rounded),
                ),
                onTap: () => HomeScreen._openLibrary(context, server),
              ),
        ],
      ),
    );
  }
}

class ContenedorLibrariesHeader extends StatelessWidget {
  const ContenedorLibrariesHeader({super.key, required this.s});

  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: _SectionHeader(
        title: s.libraries,
        onTrailing: () {
          ShellController.maybeOf(context)?.goToTab(1);
        },
      ),
    );
  }
}

class ContenedorHero extends StatelessWidget {
  const ContenedorHero({super.key, required this.s, required this.scheme});

  final AppStrings s;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return ContenedorSafe(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LargeTitle(s.appName),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              s.tagline,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class ContenedorSafe extends StatelessWidget {
  const ContenedorSafe({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(child: SafeArea(bottom: false, child: child));
  }
}

class ContenedorEspacioFinal extends StatelessWidget {
  const ContenedorEspacioFinal({super.key});

  @override
  Widget build(BuildContext context) {
    return const ContenedorEspacio();
  }
}

class ContenedorEspacio extends StatelessWidget {
  const ContenedorEspacio({super.key});

  @override
  Widget build(BuildContext context) {
    return const SliverToBoxAdapter(child: SizedBox(height: 120));
  }
}

class ContenedorLiked extends StatelessWidget {
  const ContenedorLiked({super.key, required this.s});

  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return ContenedorBloque(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            title: s.liked,
            onTrailing: () => ShellController.maybeOf(context)?.goToTab(2),
          ),
          if (state.liked.isEmpty)
            InsetGroup(
              children: [
                InsetTile(
                  title: s.noLikedYet,
                  subtitle: s.noLikedHint,
                  leading: const Icon(Icons.favorite_border_rounded),
                  trailing: null,
                  onTap: () => ShellController.maybeOf(context)?.goToTab(2),
                ),
              ],
            )
          else
            SizedBox(
              height: 214,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: state.liked.take(12).length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  return _LikedCard(
                    track: state.liked[index],
                    unknownArtist: s.unknownArtist,
                    onPlay: () => playSavedTracks(
                      context,
                      state.liked,
                      startIndex: index,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class ContenedorPlaylists extends StatelessWidget {
  const ContenedorPlaylists({super.key, required this.s});

  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    return ContenedorBloque(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            title: s.playlists,
            onTrailing: () => ShellController.maybeOf(context)?.goToTab(3),
          ),
          InsetGroup(
            children: state.playlists.isEmpty
                ? [
                    InsetTile(
                      title: s.noPlaylistsYet,
                      subtitle: s.noPlaylistsHint,
                      leading: const Icon(Icons.queue_music_rounded),
                      trailing: null,
                      onTap: () =>
                          ShellController.maybeOf(context)?.goToTab(3),
                    ),
                  ]
                : [
                    for (final playlist in state.playlists.take(6))
                      InsetTile(
                        title: playlist.name,
                        subtitle: s.playlistTrackCount(playlist.trackCount),
                        leading: CircleAvatar(
                          backgroundColor: scheme.primaryContainer,
                          child: Icon(
                            Icons.queue_music_rounded,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        onTap: () {
                          Navigator.of(context).push(
                            appPageRoute(
                              builder: (_) =>
                                  PlaylistDetailScreen(playlist: playlist),
                            ),
                          );
                        },
                      ),
                  ],
          ),
        ],
      ),
    );
  }
}

class ContenedorBloque extends StatelessWidget {
  const ContenedorBloque({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(child: child);
  }
}

class ContenedorRecientes extends StatelessWidget {
  const ContenedorRecientes({super.key, required this.s});

  final AppStrings s;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(title: s.recent),
          InsetGroup(
            children: state.recent.isEmpty
                ? [
                    InsetTile(
                      title: s.noRecentPlays,
                      subtitle: s.wrappedHint,
                      leading: const Icon(Icons.history_rounded),
                      trailing: null,
                    ),
                  ]
                : [
                    for (final event in state.recent.take(12))
                      InsetTile(
                        title: event.title,
                        subtitle:
                            '${event.artist ?? s.unknownArtist} · ${_formatDuration(event.listenedMs)}',
                        leading: _HistoryCoverThumb(event: event),
                        trailing: LikeButton(
                          track: state.trackFromEvent(event),
                        ),
                        onTap: () => HomeScreen.playEvent(context, event),
                        onLongPress: () => showTrackActionsSheet(
                          context,
                          state.trackFromEvent(event),
                        ),
                      ),
                  ],
          ),
        ],
      ),
    );
  }

  static String _formatDuration(int ms) {
    final total = Duration(milliseconds: ms);
    final minutes = total.inMinutes;
    final seconds = total.inSeconds % 60;
    return '${minutes}m ${seconds.toString().padLeft(2, '0')}s';
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.onTrailing});

  final String title;
  final VoidCallback? onTrailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (onTrailing != null)
            IconButton(
              onPressed: onTrailing,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
        ],
      ),
    );
  }
}

TrackItem _historyTrack(BuildContext context, PlaybackEvent event) {
  final state = context.read<AppState>();
  final server = state.servers.cast<ServerConfig?>().firstWhere(
        (s) => s?.id == event.serverId,
        orElse: () => null,
      );
  final protocol = server?.protocol ?? ServerProtocol.local;
  return TrackItem(
    id: 'history-cover-${event.serverId}-${event.trackPath}',
    serverId: event.serverId,
    protocol: protocol,
    title: event.title,
    path: event.trackPath,
    artist: event.artist,
    album: event.album,
    share: server?.share,
  );
}

Future<({Uint8List? bytes, String? url})> _historyCover(
  BuildContext context,
  PlaybackEvent event,
) async {
  final track = _historyTrack(context, event);
  if (track.protocol == ServerProtocol.https) {
    final url = await CoverArtService.instance.urlForTrack(track);
    return (bytes: null, url: url);
  }
  final bytes = await CoverArtService.instance.coverForTrack(track);
  return (bytes: bytes, url: null);
}

class _HistoryCoverThumb extends StatefulWidget {
  const _HistoryCoverThumb({required this.event});

  final PlaybackEvent event;

  @override
  State<_HistoryCoverThumb> createState() => _HistoryCoverThumbState();
}

class _HistoryCoverThumbState extends State<_HistoryCoverThumb> {
  Uint8List? _bytes;
  String? _url;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _HistoryCoverThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.trackPath != widget.event.trackPath ||
        oldWidget.event.serverId != widget.event.serverId) {
      _loaded = false;
      _bytes = null;
      _url = null;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final art = await _historyCover(context, widget.event);
      if (!mounted) return;
      setState(() {
        _bytes = art.bytes;
        _url = art.url;
        _loaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _bytes = null;
        _url = null;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isModule = needsWavTranscode(widget.event.trackPath);
    final hasArt =
        (_url != null && _url!.isNotEmpty) || (_bytes != null && _bytes!.isNotEmpty);
    return CoverArtView(
      bytes: _bytes,
      url: _url,
      size: 44,
      borderRadius: 10,
      fallbackColor: AppTheme.missingCover,
      formatBadge: (_loaded && !hasArt) || isModule
          ? '.${extensionOf(widget.event.trackPath)}'
          : null,
    );
  }
}

class _LikedCard extends StatelessWidget {
  const _LikedCard({
    required this.track,
    required this.unknownArtist,
    required this.onPlay,
  });

  final SavedTrack track;
  final String unknownArtist;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    const coverSize = 148.0;
    final scheme = Theme.of(context).colorScheme;
    final resolved =
        context.read<AppState>().resolveSavedTrack(track) ?? track.toTrackItem();
    return SizedBox(
      width: coverSize,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onPlay,
          onLongPress: () => showTrackActionsSheet(context, resolved),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  SavedTrackCover(
                    track: track,
                    size: coverSize,
                    borderRadius: 18,
                  ),
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: const CircleBorder(),
                      child: LikeButton(
                        track: resolved,
                        size: 18,
                        padding: const EdgeInsets.all(6),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                (track.artist == null || track.artist!.trim().isEmpty)
                    ? unknownArtist
                    : track.artist!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContinueCard extends StatefulWidget {
  const _ContinueCard({required this.event, required this.unknownArtist});

  final PlaybackEvent event;
  final String unknownArtist;

  @override
  State<_ContinueCard> createState() => _ContinueCardState();
}

class _ContinueCardState extends State<_ContinueCard> {
  Uint8List? _bytes;
  String? _url;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _ContinueCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.trackPath != widget.event.trackPath ||
        oldWidget.event.serverId != widget.event.serverId) {
      _loaded = false;
      _bytes = null;
      _url = null;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final art = await _historyCover(context, widget.event);
      if (!mounted) return;
      setState(() {
        _bytes = art.bytes;
        _url = art.url;
        _loaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _bytes = null;
        _url = null;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const coverSize = 148.0;
    final scheme = Theme.of(context).colorScheme;
    final hasArt =
        (_url != null && _url!.isNotEmpty) || (_bytes != null && _bytes!.isNotEmpty);
    return SizedBox(
      width: coverSize,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => HomeScreen.playEvent(context, widget.event),
          onLongPress: () {
            final track =
                context.read<AppState>().trackFromEvent(widget.event);
            showTrackActionsSheet(context, track);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  CoverArtView(
                    bytes: _bytes,
                    url: _url,
                    size: coverSize,
                    borderRadius: 18,
                    fallbackColor: AppTheme.missingCover,
                    formatBadge: _loaded && !hasArt
                        ? '.${extensionOf(widget.event.trackPath)}'
                        : null,
                  ),
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: const CircleBorder(),
                      child: LikeButton(
                        track: context
                            .read<AppState>()
                            .trackFromEvent(widget.event),
                        size: 18,
                        padding: const EdgeInsets.all(6),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.event.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                widget.event.artist ?? widget.unknownArtist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
