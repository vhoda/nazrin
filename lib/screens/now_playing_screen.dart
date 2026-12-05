import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page_route.dart';
import '../widgets/cover_placeholder.dart';
import '../widgets/meta_placeholder.dart';
import '../widgets/odometer_marquee.dart';
import '../widgets/oscilloscope_view.dart';
import 'queue_screen.dart';

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  String _format(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = value.inHours;
    if (hours > 0) return '$hours:$minutes:$seconds';
    return '${value.inMinutes}:$seconds';
  }

  Future<void> _openViewSheet(BuildContext context, PlayerController player) {
    final s = AppStrings.of(context);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.missingCover,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.playerView,
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                _ViewOption(
                  title: s.viewArtwork,
                  subtitle: s.viewArtworkHint,
                  icon: Icons.album_rounded,
                  selected: player.coverVisualMode == CoverVisualMode.artwork,
                  onTap: () {
                    player.setCoverVisualMode(CoverVisualMode.artwork);
                    Navigator.pop(ctx);
                  },
                ),
                _ViewOption(
                  title: s.viewOscilloscope,
                  subtitle: player.isCurrentModule
                      ? s.viewOscilloscopeModuleHint
                      : s.viewOscilloscopeHint,
                  icon: Icons.graphic_eq_rounded,
                  selected:
                      player.coverVisualMode == CoverVisualMode.oscilloscope,
                  onTap: () {
                    player.setCoverVisualMode(CoverVisualMode.oscilloscope);
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final trackKey = player.current?.id ?? player.lastPlayed?.id ?? 'none';
    final settling = player.switchingTrack || player.buffering;
    final title = player.displayTitle.isEmpty
        ? s.nothingPlaying
        : player.displayTitle;
    final hasArtist = player.displayArtist.trim().isNotEmpty;
    final artist = player.isCurrentModule
        ? player.displayArtist
        : (hasArtist
            ? player.displayArtist
            : (settling ? '' : s.unknownArtist));
    final album = player.displayAlbum;
    final showArtistPlaceholder =
        !player.isCurrentModule && !hasArtist && settling;
    final showAlbumPlaceholder =
        !player.isCurrentModule && album.isEmpty && settling;
    final hasCover =
        player.coverBytes != null && player.coverBytes!.isNotEmpty;
    final showScope = player.coverVisualMode == CoverVisualMode.oscilloscope &&
        player.pcmStream != null;

    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 240) {
          Navigator.of(context).maybePop();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF141118),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Row(
            children: [
              Flexible(child: Text(s.nowPlaying)),
              if (player.switchingTrack) ...[
                const SizedBox(width: 10),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.playerPrimarySoft,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            IconButton(
              onPressed: () {
                Navigator.of(context).push(
                  appPageRoute(builder: (_) => const QueueScreen()),
                );
              },
              icon: const Icon(Icons.queue_music_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final coverSize = constraints.maxWidth;
                    return Align(
                      alignment: Alignment.center,
                      child: showScope
                          ? OscilloscopeView(
                              pcm: player.pcmStream!,
                              size: coverSize,
                              borderRadius: 28,
                              moduleMode: player.isCurrentModule,
                              channelCount: player.moduleChannelCount,
                              moduleScopes: player.moduleChannelScopes,
                              latestScopes: player.latestModuleScopes,
                              mutedChannels: player.moduleMutedChannels,
                              onToggleMute: player.isCurrentModule
                                  ? player.toggleModuleChannelMute
                                  : null,
                            )
                          : Hero(
                              tag: 'nazrin-cover',
                              child: CoverArtView(
                                bytes: player.isCurrentModule
                                    ? null
                                    : player.coverBytes,
                                previousBytes: player.isCurrentModule
                                    ? null
                                    : player.previousCoverBytes,
                                size: coverSize,
                                borderRadius: 28,
                                fallbackColor: AppTheme.missingCover,
                                formatBadge:
                                    (hasCover && !player.isCurrentModule)
                                        ? null
                                        : player.formatBadge,
                                allowPreviousBlur: !player.isCurrentModule,
                              ),
                            ),
                    );
                  },
                ),
                const SizedBox(height: 28),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (currentChild, previousChildren) {
                    return currentChild ?? const SizedBox.shrink();
                  },
                  transitionBuilder: (child, animation) {
                    return FadeTransition(opacity: animation, child: child);
                  },
                  child: Column(
                    key: ValueKey('meta-$trackKey'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (settling && player.displayTitle.isEmpty)
                        const MetaPlaceholder(
                          widthFactor: 0.62,
                          height: 22,
                        )
                      else
                        OdometerMarquee(
                          text: title,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      const SizedBox(height: 8),
                      if (showArtistPlaceholder)
                        const MetaPlaceholder(
                          widthFactor: 0.42,
                          height: 18,
                        )
                      else
                        OdometerMarquee(
                          text: artist,
                          height: 24,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      if (!player.isCurrentModule &&
                          (album.isNotEmpty || showAlbumPlaceholder)) ...[
                        const SizedBox(height: 4),
                        if (showAlbumPlaceholder)
                          const MetaPlaceholder(
                            widthFactor: 0.32,
                            height: 14,
                          )
                        else
                          OdometerMarquee(
                            text: album,
                            height: 20,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _SeekBar(player: player, format: _format),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      onPressed: () async {
                        await HapticFeedback.selectionClick();
                        await player.toggleShuffle();
                      },
                      icon: Icon(
                        Icons.shuffle_rounded,
                        color: player.shuffle
                            ? AppTheme.playerPrimarySoft
                            : scheme.onSurface,
                      ),
                    ),
                    IconButton(
                      iconSize: 36,
                      onPressed: () async {
                        await HapticFeedback.lightImpact();
                        await player.previous();
                      },
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        padding: const EdgeInsets.all(18),
                        backgroundColor: AppTheme.playerPrimary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        await HapticFeedback.mediumImpact();
                        await player.playPause();
                      },
                      child: Icon(
                        player.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 36,
                      ),
                    ),
                    IconButton(
                      iconSize: 36,
                      onPressed: () async {
                        await HapticFeedback.lightImpact();
                        await player.next();
                      },
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                    IconButton(
                      onPressed: () async {
                        await HapticFeedback.selectionClick();
                        await player.cycleLoop();
                      },
                      icon: Icon(
                        switch (player.loop) {
                          Loop.file => Icons.repeat_one_rounded,
                          Loop.playlist => Icons.repeat_rounded,
                          Loop.off => Icons.repeat_rounded,
                        },
                        color: player.loop == Loop.off
                            ? scheme.onSurface
                            : AppTheme.playerPrimarySoft,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        player.displayDetails.isEmpty
                            ? player.formatBadge.replaceFirst('.', '').toUpperCase()
                            : player.displayDetails,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: AppTheme.playerPrimarySoft,
                              letterSpacing: 0.2,
                            ),
                      ),
                    ),
                    IconButton(
                      tooltip: s.playerView,
                      onPressed: () => _openViewSheet(context, player),
                      icon: const Icon(
                        Icons.settings_rounded,
                        color: AppTheme.playerPrimarySoft,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.player, required this.format});

  final PlayerController player;
  final String Function(Duration) format;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final dur = player.duration;
    final maxMs = dur.inMilliseconds <= 0 ? 1.0 : dur.inMilliseconds.toDouble();
    // Keep thumb + label on the same clock (modules: OpenMPT position/duration).
    final posMs = player.position.inMilliseconds.clamp(0, maxMs.round());
    final value = (_dragMs ?? posMs.toDouble()).clamp(0.0, maxMs);

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: AppTheme.playerPrimary,
            inactiveTrackColor: AppTheme.playerPrimary.withValues(alpha: 0.22),
            thumbColor: AppTheme.playerPrimarySoft,
            overlayColor: AppTheme.playerPrimary.withValues(alpha: 0.16),
          ),
          child: Slider(
            value: value,
            max: maxMs,
            onChanged: (next) {
              setState(() => _dragMs = next);
            },
            onChangeEnd: (next) async {
              final target = Duration(milliseconds: next.round());
              setState(() => _dragMs = next);
              await player.seek(target);
              if (mounted) setState(() => _dragMs = null);
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              widget.format(
                Duration(milliseconds: value.round()),
              ),
            ),
            Text(widget.format(player.duration)),
          ],
        ),
      ],
    );
  }
}

class _ViewOption extends StatelessWidget {
  const _ViewOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: CircleAvatar(
        backgroundColor: AppTheme.playerPrimary.withValues(alpha: 0.2),
        child: Icon(icon, color: AppTheme.playerPrimarySoft),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: selected
          ? const Icon(Icons.check_rounded, color: AppTheme.playerPrimarySoft)
          : null,
      onTap: onTap,
    );
  }
}
