import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../services/saved_playback.dart';
import '../state/app_state.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/inset_group.dart';
import '../widgets/large_title.dart';
import '../widgets/like_button.dart';
import '../widgets/saved_track_cover.dart';

class LikedScreen extends StatelessWidget {
  const LikedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LargeTitle(s.liked),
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
          if (state.liked.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.favorite_border_rounded,
                        size: 48,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        s.noLikedYet,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.noLikedHint,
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
          else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: FilledButton.tonalIcon(
                  onPressed: () => playSavedTracks(context, state.liked),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(s.playAll),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: InsetGroup(
                children: [
                  for (var i = 0; i < state.liked.length; i++)
                    InsetTile(
                      title: state.liked[i].title,
                      subtitle: state.liked[i].artist?.trim().isNotEmpty == true
                          ? state.liked[i].artist
                          : s.unknownArtist,
                      leading: SavedTrackCover(track: state.liked[i]),
                      trailing: LikeButton(
                        track: state.resolveSavedTrack(state.liked[i]) ??
                            state.liked[i].toTrackItem(),
                      ),
                      onTap: () => playSavedTracks(
                        context,
                        state.liked,
                        startIndex: i,
                      ),
                      onLongPress: () {
                        final track = state.resolveSavedTrack(state.liked[i]) ??
                            state.liked[i].toTrackItem();
                        showTrackActionsSheet(context, track);
                      },
                    ),
                ],
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ],
      ),
    );
  }
}
