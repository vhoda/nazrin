import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/playlist.dart';
import '../state/app_state.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/app_page_route.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';
import '../widgets/top_toast.dart';
import 'playlist_detail_screen.dart';

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  Future<void> _create(BuildContext context) async {
    final s = AppStrings.of(context);
    final name = await promptPlaylistName(context, title: s.newPlaylist);
    if (name == null || !context.mounted) return;
    try {
      final created = await context.read<AppState>().createPlaylist(name);
      if (!context.mounted) return;
      TopToast.show(context, message: s.playlistCreated, isError: false);
      await Navigator.of(context).push(
        appPageRoute(builder: (_) => PlaylistDetailScreen(playlist: created)),
      );
    } catch (error) {
      if (context.mounted) {
        TopToast.show(context, message: '$error');
      }
    }
  }

  Future<void> _rename(BuildContext context, PlaylistInfo playlist) async {
    final s = AppStrings.of(context);
    final name = await promptPlaylistName(
      context,
      title: s.renamePlaylist,
      initial: playlist.name,
    );
    if (name == null || !context.mounted) return;
    try {
      await context.read<AppState>().renamePlaylist(playlist.id, name);
      if (context.mounted) {
        TopToast.show(context, message: s.playlistRenamed, isError: false);
      }
    } catch (error) {
      if (context.mounted) {
        TopToast.show(context, message: '$error');
      }
    }
  }

  Future<void> _delete(BuildContext context, PlaylistInfo playlist) async {
    final s = AppStrings.of(context);
    final ok = await confirmAction(
      context,
      title: s.deletePlaylist,
      message: playlist.name,
    );
    if (!ok || !context.mounted) return;
    try {
      await context.read<AppState>().deletePlaylist(playlist.id);
      if (context.mounted) {
        TopToast.show(context, message: s.playlistDeleted, isError: false);
      }
    } catch (error) {
      if (context.mounted) {
        TopToast.show(context, message: '$error');
      }
    }
  }

  Future<void> _open(BuildContext context, PlaylistInfo playlist) async {
    await Navigator.of(context).push(
      appPageRoute(builder: (_) => PlaylistDetailScreen(playlist: playlist)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: () => _create(context),
        tooltip: s.newPlaylist,
        child: const Icon(Icons.add),
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LargeTitle(s.playlists),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text(
                      s.localOnlyHint,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (state.playlists.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.queue_music_rounded,
                        size: 48,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        s.noPlaylistsYet,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.noPlaylistsHint,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: InsetGroup(
                children: [
                  for (final playlist in state.playlists)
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
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          if (value == 'rename') {
                            _rename(context, playlist);
                          } else if (value == 'delete') {
                            _delete(context, playlist);
                          }
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'rename',
                            child: Text(s.renamePlaylist),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(s.deletePlaylist),
                          ),
                        ],
                      ),
                      onTap: () => _open(context, playlist),
                    ),
                ],
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}
