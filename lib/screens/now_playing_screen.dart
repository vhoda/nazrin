import 'dart:math' as math;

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
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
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
    // Select fields — never watch the whole controller (position ticks janked
    // cover blur + odometer on iPhone).
    final player = context.read<PlayerController>();
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final settling = context.select(
      (PlayerController p) => p.switchingTrack || p.buffering,
    );
    final isModule = context.select((PlayerController p) => p.isCurrentModule);
    final titleRaw = context.select((PlayerController p) => p.displayTitle);
    final title = titleRaw.isEmpty ? s.nothingPlaying : titleRaw;
    final artistRaw = context.select((PlayerController p) => p.displayArtist);
    final hasArtist = artistRaw.trim().isNotEmpty;
    final artist = isModule
        ? artistRaw
        : (hasArtist ? artistRaw : (settling ? '' : s.unknownArtist));
    final album = context.select((PlayerController p) => p.displayAlbum);
    final showArtistPlaceholder = !isModule && !hasArtist && settling;
    final showAlbumPlaceholder = !isModule && album.isEmpty && settling;
    final coverBytes = context.select(
      (PlayerController p) => isModule ? null : p.coverBytes,
    );
    final previousCover = context.select(
      (PlayerController p) => isModule ? null : p.previousCoverBytes,
    );
    final hasCover = coverBytes != null && coverBytes.isNotEmpty;
    final formatBadge = context.select((PlayerController p) => p.formatBadge);
    final showScope = context.select(
      (PlayerController p) =>
          p.coverVisualMode == CoverVisualMode.oscilloscope &&
          p.pcmStream != null,
    );
    final pcm = context.select((PlayerController p) => p.pcmStream);
    final playing = context.select((PlayerController p) => p.playing);
    final shuffle = context.select((PlayerController p) => p.shuffle);
    final loop = context.select((PlayerController p) => p.loop);
    final details = context.select((PlayerController p) {
      if (p.displayDetails.isEmpty) {
        return p.formatBadge.replaceFirst('.', '').toUpperCase();
      }
      return p.displayDetails;
    });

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
              if (settling) ...[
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
                Navigator.of(context)
                    .push(appPageRoute(builder: (_) => const QueueScreen()));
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
                      child: showScope && pcm != null
                          ? OscilloscopeView(
                              pcm: pcm,
                              size: coverSize,
                              borderRadius: 28,
                              // Modules too: master stereo scope (not per-channel).
                              moduleMode: false,
                            )
                          : Hero(
                              tag: 'nazrin-cover',
                              child: CoverArtView(
                                bytes: coverBytes,
                                previousBytes: previousCover,
                                size: coverSize,
                                borderRadius: 28,
                                fallbackColor: AppTheme.missingCover,
                                formatBadge: (!isModule &&
                                        !hasCover &&
                                        previousCover == null &&
                                        !settling)
                                    ? formatBadge
                                    : null,
                                allowPreviousBlur: !isModule,
                              ),
                            ),
                    );
                  },
                ),
                const SizedBox(height: 28),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (settling && titleRaw.isEmpty)
                      const MetaPlaceholder(widthFactor: 0.62, height: 22)
                    else
                      OdometerMarquee(
                        text: title,
                        textAlign: TextAlign.start,
                        height: 28,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                      ),
                    const SizedBox(height: 8),
                    if (showArtistPlaceholder)
                      const MetaPlaceholder(widthFactor: 0.42, height: 18)
                    else if (artist.isNotEmpty || settling)
                      OdometerMarquee(
                        text: artist.isEmpty && settling ? ' ' : artist,
                        textAlign: TextAlign.start,
                        height: 22,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              height: 1.15,
                            ),
                      ),
                    if (!isModule &&
                        (album.isNotEmpty || showAlbumPlaceholder || settling)) ...[
                      const SizedBox(height: 4),
                      if (showAlbumPlaceholder)
                        const MetaPlaceholder(widthFactor: 0.32, height: 14)
                      else
                        OdometerMarquee(
                          text: album.isEmpty && settling ? ' ' : album,
                          textAlign: TextAlign.start,
                          height: 20,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.15,
                              ),
                        ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                _SeekBar(format: _format),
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
                        color: shuffle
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
                        playing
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
                        switch (loop) {
                          Loop.file => Icons.repeat_one_rounded,
                          Loop.playlist => Icons.repeat_rounded,
                          Loop.off => Icons.repeat_rounded,
                        },
                        color: loop == Loop.off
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
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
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
  const _SeekBar({required this.format});

  final String Function(Duration) format;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerController>();
    final position = context.select((PlayerController p) => p.position);
    final duration = context.select((PlayerController p) => p.duration);
    // Module duration estimates are often short — keep max ≥ position so the
    // thumb never sits at 100% while audio is still going.
    final endMs = duration.inMilliseconds <= 0
        ? math.max(position.inMilliseconds, 1)
        : math.max(duration.inMilliseconds, position.inMilliseconds);
    final maxMs = endMs < 1 ? 1.0 : endMs.toDouble();
    final posMs = position.inMilliseconds.clamp(0, endMs);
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
            Text(widget.format(Duration(milliseconds: value.round()))),
            Text(
              widget.format(
                Duration(milliseconds: endMs),
              ),
            ),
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
