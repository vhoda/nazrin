import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/playlist.dart';
import '../models/saved_track.dart';
import '../services/saved_playback.dart';
import '../state/app_state.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/inset_group.dart';
import '../widgets/like_button.dart';
import '../widgets/saved_track_cover.dart';
import '../widgets/top_toast.dart';

class PlaylistDetailScreen extends StatefulWidget {
  const PlaylistDetailScreen({super.key, required this.playlist});

  final PlaylistInfo playlist;

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  List<SavedTrack> _tracks = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final tracks =
          await context.read<AppState>().playlistTracks(widget.playlist.id);
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      TopToast.show(context, message: '$error');
    }
  }

  PlaylistInfo _current(AppState state) {
    for (final playlist in state.playlists) {
      if (playlist.id == widget.playlist.id) return playlist;
    }
    return widget.playlist;
  }

  Future<void> _rename() async {
    final s = AppStrings.of(context);
    final current = _current(context.read<AppState>());
    final name = await promptPlaylistName(
      context,
      title: s.renamePlaylist,
      initial: current.name,
    );
    if (name == null || !mounted) return;
    try {
      await context.read<AppState>().renamePlaylist(current.id, name);
      if (mounted) {
        TopToast.show(context, message: s.playlistRenamed, isError: false);
      }
    } catch (error) {
      if (mounted) TopToast.show(context, message: '$error');
    }
  }

  Future<void> _delete() async {
    final s = AppStrings.of(context);
    final current = _current(context.read<AppState>());
    final ok = await confirmAction(
      context,
      title: s.deletePlaylist,
      message: current.name,
    );
    if (!ok || !mounted) return;
    try {
      await context.read<AppState>().deletePlaylist(current.id);
      if (!mounted) return;
      TopToast.show(context, message: s.playlistDeleted, isError: false);
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) TopToast.show(context, message: '$error');
    }
  }

  Future<void> _remove(SavedTrack track) async {
    try {
      await context.read<AppState>().removeFromPlaylist(
            widget.playlist.id,
            track.serverId,
            track.path,
          );
      await _load();
    } catch (error) {
      if (mounted) TopToast.show(context, message: '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = AppStrings.of(context);
    final playlist = _current(state);

    return Scaffold(
      appBar: AppBar(
        title: Text(playlist.name),
        actions: [
          IconButton(
            tooltip: s.renamePlaylist,
            onPressed: _rename,
            icon: const Icon(Icons.edit_rounded),
          ),
          IconButton(
            tooltip: s.deletePlaylist,
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _tracks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          s.emptyPlaylist,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.emptyPlaylistHint,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 120),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: FilledButton.tonalIcon(
                        onPressed: () => playSavedTracks(context, _tracks),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(s.playAll),
                      ),
                    ),
                    InsetGroup(
                      children: [
                        for (var i = 0; i < _tracks.length; i++)
                          InsetTile(
                            title: _tracks[i].title,
                            subtitle:
                                _tracks[i].artist?.trim().isNotEmpty == true
                                    ? _tracks[i].artist
                                    : s.unknownArtist,
                            leading: SavedTrackCover(track: _tracks[i]),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                LikeButton(
                                  track: state.resolveSavedTrack(_tracks[i]) ??
                                      _tracks[i].toTrackItem(),
                                ),
                                IconButton(
                                  tooltip: s.removeFromPlaylist,
                                  onPressed: () => _remove(_tracks[i]),
                                  icon: const Icon(
                                    Icons.remove_circle_outline_rounded,
                                  ),
                                ),
                              ],
                            ),
                            onTap: () => playSavedTracks(
                              context,
                              _tracks,
                              startIndex: i,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
    );
  }
}
