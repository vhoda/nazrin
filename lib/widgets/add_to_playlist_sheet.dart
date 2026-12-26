import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/track_item.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'inset_group.dart';
import 'nazrin_dialog.dart';
import 'top_toast.dart';

Future<String?> promptPlaylistName(
  BuildContext context, {
  required String title,
  String initial = '',
}) async {
  final s = AppStrings.of(context);
  final controller = TextEditingController(text: initial);
  final result = await NazrinDialog.show<String>(
    context: context,
    builder: (ctx) {
      return NazrinDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(ctx, name);
            },
            child: Text(initial.isEmpty ? s.create : s.save),
          ),
        ],
        child: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: s.playlistName,
            counterText: '',
          ),
          onSubmitted: (value) {
            final name = value.trim();
            if (name.isEmpty) return;
            Navigator.pop(ctx, name);
          },
        ),
      );
    },
  );
  controller.dispose();
  return result;
}

Future<void> showAddToPlaylistSheet(
  BuildContext context,
  TrackItem track,
) async {
  final s = AppStrings.of(context);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppTheme.missingCover,
    showDragHandle: true,
    isScrollControlled: true,
    shape: AppTheme.sheetShape,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
          child: Consumer<AppState>(
            builder: (sheetContext, state, _) {
              return ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: Text(
                          s.addToPlaylist,
                          style: Theme.of(ctx).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      InsetGroup(
                        children: [
                          InsetTile(
                            title: s.newPlaylist,
                            leading: const Icon(Icons.add_rounded),
                            onTap: () async {
                              final name = await promptPlaylistName(
                                ctx,
                                title: s.newPlaylist,
                              );
                              if (name == null || !ctx.mounted) return;
                              final state = ctx.read<AppState>();
                              try {
                                final created = await state.createPlaylist(name);
                                final added =
                                    await state.addToPlaylist(created.id, track);
                                if (!ctx.mounted) return;
                                Navigator.pop(ctx);
                                if (context.mounted) {
                                  TopToast.show(
                                    context,
                                    message: added
                                        ? s.addedToPlaylist
                                        : s.alreadyInPlaylist,
                                    isError: false,
                                  );
                                }
                              } catch (error) {
                                if (context.mounted) {
                                  TopToast.show(context, message: '$error');
                                }
                              }
                            },
                          ),
                          for (final playlist in state.playlists)
                            InsetTile(
                              title: playlist.name,
                              subtitle:
                                  s.playlistTrackCount(playlist.trackCount),
                              leading: const Icon(Icons.queue_music_rounded),
                              onTap: () async {
                                final state = ctx.read<AppState>();
                                try {
                                  final added = await state.addToPlaylist(
                                    playlist.id,
                                    track,
                                  );
                                  if (!ctx.mounted) return;
                                  Navigator.pop(ctx);
                                  if (context.mounted) {
                                    TopToast.show(
                                      context,
                                      message: added
                                          ? s.addedToPlaylist
                                          : s.alreadyInPlaylist,
                                      isError: false,
                                    );
                                  }
                                } catch (error) {
                                  if (context.mounted) {
                                    TopToast.show(context, message: '$error');
                                  }
                                }
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    },
  );
}

Future<void> showTrackActionsSheet(
  BuildContext context,
  TrackItem track,
) async {
  final s = AppStrings.of(context);
  final liked = context.read<AppState>().isTrackLiked(track);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppTheme.missingCover,
    showDragHandle: true,
    shape: AppTheme.sheetShape,
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InsetGroup(
                children: [
                  InsetTile(
                    title: liked ? s.unlike : s.like,
                    leading: Icon(
                      liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: liked ? const Color(0xFFE85D75) : null,
                    ),
                    trailing: null,
                    onTap: () async {
                      Navigator.pop(ctx);
                      await context.read<AppState>().toggleLike(track);
                    },
                  ),
                  InsetTile(
                    title: s.addToPlaylist,
                    leading: const Icon(Icons.playlist_add_rounded),
                    trailing: null,
                    onTap: () async {
                      Navigator.pop(ctx);
                      if (context.mounted) {
                        await showAddToPlaylistSheet(context, track);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
