import 'dart:async';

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
    final track = context.select((PlayerController p) => p.footerTrack);
    if (track == null) return const SizedBox.shrink();

    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final title = context.select((PlayerController p) => p.displayTitle.isEmpty
        ? track.title
        : p.displayTitle);
    final isModule = context.select((PlayerController p) => p.isCurrentModule);
    final artistRaw = context.select((PlayerController p) => p.displayArtist);
    final artist = isModule
        ? artistRaw
        : (artistRaw.isEmpty ? s.unknownArtist : artistRaw);
    final playing = context.select((PlayerController p) => p.playing);
    final coverBytes =
        context.select((PlayerController p) => isModule ? null : p.coverBytes);
    final coverUrl =
        context.select((PlayerController p) => isModule ? null : p.coverUrl);
    final previous =
        context.select((PlayerController p) => isModule ? null : p.previousCoverBytes);
    final previousUrl =
        context.select((PlayerController p) => isModule ? null : p.previousCoverUrl);
    final badge = context.select((PlayerController p) {
      if (isModule) return p.formatBadge;
      if (!p.hasCoverArt &&
          p.previousCoverBytes == null &&
          (p.previousCoverUrl == null || p.previousCoverUrl!.isEmpty)) {
        return p.formatBadge;
      }
      return null;
    });

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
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
                    bytes: coverBytes,
                    previousBytes: previous,
                    url: coverUrl,
                    previousUrl: previousUrl,
                    size: 48,
                    fallbackColor: AppTheme.missingCover,
                    formatBadge: badge,
                    allowPreviousBlur: !isModule,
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
                        textAlign: TextAlign.start,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                      ),
                      const SizedBox(height: 2),
                      OdometerMarquee(
                        text: artist,
                        height: 18,
                        textAlign: TextAlign.start,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.15,
                            ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () {
                    final ctrl = context.read<PlayerController>();
                    HapticFeedback.lightImpact();
                    unawaited(ctrl.playPause());
                  },
                  icon: Icon(
                    playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
                ),
                IconButton(
                  onPressed: () {
                    final ctrl = context.read<PlayerController>();
                    HapticFeedback.selectionClick();
                    unawaited(ctrl.next());
                  },
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
