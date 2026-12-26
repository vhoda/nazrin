import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/track_item.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

class LikeButton extends StatelessWidget {
  const LikeButton({
    super.key,
    required this.track,
    this.size = 22,
    this.padding = const EdgeInsets.all(8),
  });

  final TrackItem track;
  final double size;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final liked = context.select(
      (AppState s) => s.isLiked(track.serverId, track.path),
    );
    final s = AppStrings.of(context);
    return IconButton(
      tooltip: liked ? s.unlike : s.like,
      padding: padding,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      visualDensity: VisualDensity.compact,
      onPressed: () async {
        await HapticFeedback.selectionClick();
        if (!context.mounted) return;
        await context.read<AppState>().toggleLike(track);
      },
      icon: Icon(
        liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        size: size,
        color: liked ? const Color(0xFFE85D75) : null,
      ),
    );
  }
}

class PlaylistAddButton extends StatelessWidget {
  const PlaylistAddButton({
    super.key,
    required this.onPressed,
    this.size = 22,
  });

  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return IconButton(
      tooltip: s.addToPlaylist,
      padding: const EdgeInsets.all(8),
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: Icon(
        Icons.playlist_add_rounded,
        size: size,
        color: AppTheme.playerPrimarySoft,
      ),
    );
  }
}
