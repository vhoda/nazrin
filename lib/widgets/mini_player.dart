import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import 'cover_placeholder.dart';
import 'odometer_marquee.dart';
import 'player_route.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final track = player.footerTrack;
    if (track == null) return const SizedBox.shrink();

    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final title = player.displayTitle.isEmpty ? track.title : player.displayTitle;
    final artist = player.isCurrentModule
        ? player.displayArtist
        : (player.displayArtist.isEmpty
            ? s.unknownArtist
            : player.displayArtist);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Material(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.72),
            child: InkWell(
              onTap: () => openNowPlaying(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Hero(
                      tag: 'nazrin-cover',
                      child: CoverArtView(
                        bytes: player.isCurrentModule ? null : player.coverBytes,
                        previousBytes: player.isCurrentModule
                            ? null
                            : player.previousCoverBytes,
                        size: 48,
                        fallbackColor: AppTheme.missingCover,
                        formatBadge: (!player.isCurrentModule &&
                                (player.coverBytes == null ||
                                    player.coverBytes!.isEmpty) &&
                                player.previousCoverBytes == null)
                            ? player.formatBadge
                            : (player.isCurrentModule
                                ? player.formatBadge
                                : null),
                        allowPreviousBlur: !player.isCurrentModule,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          OdometerMarquee(
                            text: title,
                            height: 20,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          OdometerMarquee(
                            text: artist,
                            height: 18,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () async {
                        await HapticFeedback.lightImpact();
                        await player.playPause();
                      },
                      icon: Icon(
                        player.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: AppTheme.playerPrimarySoft,
                      ),
                    ),
                    IconButton(
                      onPressed: () async {
                        await HapticFeedback.selectionClick();
                        await player.next();
                      },
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
