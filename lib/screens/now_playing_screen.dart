import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/track_item.dart';
import '../services/instagram_story_share.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/app_page_route.dart';
import '../widgets/cover_placeholder.dart';
import '../widgets/like_button.dart';
import '../widgets/meta_placeholder.dart';
import '../widgets/odometer_marquee.dart';
import '../widgets/oscilloscope_view.dart';
import '../widgets/story_background_sheet.dart';
import '../widgets/top_toast.dart';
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

  Future<void> _openMenuSheet(BuildContext context, PlayerController player) {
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
                if (player.footerTrack != null)
                  _ViewOption(
                    title: s.addToPlaylist,
                    subtitle: s.localOnlyHint,
                    icon: Icons.playlist_add_rounded,
                    selected: false,
                    onTap: () {
                      Navigator.pop(ctx);
                      final track = player.footerTrack;
                      if (track != null) {
                        showAddToPlaylistSheet(context, track);
                      }
                    },
                  ),
                if (InstagramStoryShare.isSupported)
                  _ViewOption(
                    title: s.shareToStories,
                    subtitle: s.shareToStoriesHint,
                    icon: CupertinoIcons.share,
                    selected: false,
                    onTap: () {
                      Navigator.pop(ctx);
                      _openStoryModeSheet(context, player);
                    },
                  ),
                _ViewOption(
                  title: s.playerOptions,
                  subtitle: s.playerOptionsHint,
                  icon: Icons.tune_rounded,
                  selected: false,
                  onTap: () {
                    Navigator.pop(ctx);
                    _openViewSheet(context, player);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openStoryModeSheet(
    BuildContext context,
    PlayerController player,
  ) {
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
                  s.shareToStories,
                  style: Theme.of(ctx).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                _ViewOption(
                  title: s.storyModeImage,
                  subtitle: s.storyModeImageHint,
                  icon: Icons.image_rounded,
                  selected: false,
                  onTap: () {
                    Navigator.pop(ctx);
                    _shareToStories(context, player, withAudio: false);
                  },
                ),
                _ViewOption(
                  title: s.storyModeAudio,
                  subtitle: s.storyModeAudioHint,
                  icon: Icons.graphic_eq_rounded,
                  selected: false,
                  onTap: () {
                    Navigator.pop(ctx);
                    _shareToStories(context, player, withAudio: true);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _shareToStories(
    BuildContext context,
    PlayerController player, {
    required bool withAudio,
  }) async {
    final s = AppStrings.of(context);
    await HapticFeedback.selectionClick();
    if (!context.mounted) return;
    final background = await askStoryBackground(context);
    if (background == null || !context.mounted) return;
    if (withAudio) {
      TopToast.show(context, message: s.storiesPreparing, isError: false);
    }
    final outcome = await InstagramStoryShare.shareNowPlaying(
      player,
      withAudio: withAudio,
      customBackground: background.photoBytes,
      photoFit: background.fit,
    );
    final message = switch (outcome.result) {
      StoryShareResult.shared => outcome.backgroundFallback
          ? s.storyBackgroundFallback
          : null,
      StoryShareResult.sharedWithoutAudio => outcome.backgroundFallback
          ? '${s.storiesSharedWithoutAudio(outcome.detail)}. ${s.storyBackgroundFallback}'
          : s.storiesSharedWithoutAudio(outcome.detail),
      StoryShareResult.appIdMissing => s.storiesAppIdMissing,
      StoryShareResult.instagramMissing => s.storiesInstagramMissing,
      StoryShareResult.nothingPlaying => s.storiesNothingPlaying,
      StoryShareResult.failed => s.storiesShareFailed,
    };
    if (message != null && context.mounted) {
      TopToast.show(
        context,
        message: message,
        isError: outcome.result != StoryShareResult.shared,
      );
    } else if (outcome.backgroundFallback && context.mounted) {
      TopToast.show(
        context,
        message: s.storyBackgroundFallback,
        isError: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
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
    final coverUrl = context.select(
      (PlayerController p) => isModule ? null : p.coverUrl,
    );
    final previousCover = context.select(
      (PlayerController p) => isModule ? null : p.previousCoverBytes,
    );
    final previousCoverUrl = context.select(
      (PlayerController p) => isModule ? null : p.previousCoverUrl,
    );
    final hasCover = context.select(
      (PlayerController p) => !isModule && p.hasCoverArt,
    );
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
    final currentTrack = context.select(
      (PlayerController p) => p.current ?? p.lastPlayed,
    );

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
          toolbarHeight: 48,
          leading: IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  s.nowPlaying,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              if (settling) ...[
                const SizedBox(width: 10),
                const SizedBox(
                  width: 14,
                  height: 14,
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
          child: LayoutBuilder(
            builder: (context, constraints) {
              final landscape = constraints.maxWidth >= 720 &&
                  constraints.maxWidth > constraints.maxHeight * 0.95;

              if (landscape) {
                // Fill 16:9: big cover left, dense controls right (Spotify desktop).
                final coverSize = math
                    .min(constraints.maxHeight - 24, constraints.maxWidth * 0.36)
                    .clamp(260.0, 420.0);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(28, 4, 36, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: _CoverBlock(
                          size: coverSize,
                          showScope: showScope,
                          pcm: pcm,
                          coverBytes: coverBytes,
                          coverUrl: coverUrl,
                          previousCover: previousCover,
                          previousCoverUrl: previousCoverUrl,
                          hasCover: hasCover,
                          isModule: isModule,
                          settling: settling,
                          formatBadge: formatBadge,
                        ),
                      ),
                      const SizedBox(width: 36),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Spacer(flex: 2),
                            _MetaBlock(
                              settling: settling,
                              titleRaw: titleRaw,
                              title: title,
                              showArtistPlaceholder: showArtistPlaceholder,
                              artist: artist,
                              isModule: isModule,
                              album: album,
                              showAlbumPlaceholder: showAlbumPlaceholder,
                              scheme: scheme,
                              track: currentTrack,
                              large: true,
                            ),
                            const SizedBox(height: 28),
                            _ControlsBlock(
                              format: _format,
                              player: player,
                              playing: playing,
                              shuffle: shuffle,
                              loop: loop,
                              details: details,
                              scheme: scheme,
                              onOpenMenu: () =>
                                  _openMenuSheet(context, player),
                              menuTooltip: s.playerMenu,
                              large: true,
                            ),
                            const Spacer(flex: 3),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }

              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(
                  children: [
                    Expanded(
                      // Cover fills the free area (Apple Music-like), square.
                      child: LayoutBuilder(
                        builder: (context, area) => Center(
                          child: _CoverBlock(
                            size: math
                                .min(area.maxWidth, area.maxHeight - 8)
                                .clamp(160.0, 560.0),
                            showScope: showScope,
                            pcm: pcm,
                            coverBytes: coverBytes,
                            coverUrl: coverUrl,
                            previousCover: previousCover,
                            previousCoverUrl: previousCoverUrl,
                            hasCover: hasCover,
                            isModule: isModule,
                            settling: settling,
                            formatBadge: formatBadge,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _MetaBlock(
                      settling: settling,
                      titleRaw: titleRaw,
                      title: title,
                      showArtistPlaceholder: showArtistPlaceholder,
                      artist: artist,
                      isModule: isModule,
                      album: album,
                      showAlbumPlaceholder: showAlbumPlaceholder,
                      scheme: scheme,
                      track: currentTrack,
                    ),
                    const SizedBox(height: 10),
                    _ControlsBlock(
                      format: _format,
                      player: player,
                      playing: playing,
                      shuffle: shuffle,
                      loop: loop,
                      details: details,
                      scheme: scheme,
                      onOpenMenu: () => _openMenuSheet(context, player),
                      menuTooltip: s.playerMenu,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CoverBlock extends StatelessWidget {
  const _CoverBlock({
    required this.size,
    required this.showScope,
    required this.pcm,
    required this.coverBytes,
    required this.coverUrl,
    required this.previousCover,
    required this.previousCoverUrl,
    required this.hasCover,
    required this.isModule,
    required this.settling,
    required this.formatBadge,
  });

  final double size;
  final bool showScope;
  final Stream<PcmFrame>? pcm;
  final List<int>? coverBytes;
  final String? coverUrl;
  final List<int>? previousCover;
  final String? previousCoverUrl;
  final bool hasCover;
  final bool isModule;
  final bool settling;
  final String formatBadge;

  @override
  Widget build(BuildContext context) {
    final stream = pcm;
    final hasPrevious = previousCover != null ||
        (previousCoverUrl != null && previousCoverUrl!.isNotEmpty);
    return RepaintBoundary(
      child: showScope && stream != null
          ? OscilloscopeView(
              pcm: stream,
              size: size,
              borderRadius: 16,
              moduleMode: false,
            )
          : Hero(
              tag: 'nazrin-cover',
              child: CoverArtView(
                bytes: coverBytes,
                url: coverUrl,
                previousBytes: previousCover,
                previousUrl: previousCoverUrl,
                size: size,
                borderRadius: 16,
                fallbackColor: AppTheme.missingCover,
                formatBadge: (!isModule &&
                        !hasCover &&
                        !hasPrevious &&
                        !settling)
                    ? formatBadge
                    : null,
                allowPreviousBlur: !isModule,
              ),
            ),
    );
  }
}

class _MetaBlock extends StatelessWidget {
  const _MetaBlock({
    required this.settling,
    required this.titleRaw,
    required this.title,
    required this.showArtistPlaceholder,
    required this.artist,
    required this.isModule,
    required this.album,
    required this.showAlbumPlaceholder,
    required this.scheme,
    this.track,
    this.large = false,
  });

  final bool settling;
  final String titleRaw;
  final String title;
  final bool showArtistPlaceholder;
  final String artist;
  final bool isModule;
  final String album;
  final bool showAlbumPlaceholder;
  final ColorScheme scheme;
  final TrackItem? track;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final titleStyle = large
        ? Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              height: 1.1,
            )
        : Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              height: 1.15,
            );
    final artistStyle = large
        ? Theme.of(context).textTheme.titleMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              height: 1.15,
            )
        : Theme.of(context).textTheme.titleSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              height: 1.15,
            );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: settling && titleRaw.isEmpty
                  ? MetaPlaceholder(widthFactor: 0.62, height: large ? 28 : 22)
                  : OdometerMarquee(
                      text: title,
                      textAlign: TextAlign.start,
                      height: large ? 34 : 26,
                      style: titleStyle,
                    ),
            ),
            if (track != null) ...[
              LikeButton(track: track!, size: large ? 26 : 22),
              PlaylistAddButton(
                size: large ? 26 : 22,
                onPressed: () => showAddToPlaylistSheet(context, track!),
              ),
            ],
          ],
        ),
        SizedBox(height: large ? 10 : 6),
        if (showArtistPlaceholder)
          MetaPlaceholder(widthFactor: 0.42, height: large ? 20 : 16)
        else if (artist.isNotEmpty || settling)
          OdometerMarquee(
            text: artist.isEmpty && settling ? ' ' : artist,
            textAlign: TextAlign.start,
            height: large ? 24 : 20,
            style: artistStyle,
          ),
        if (!isModule &&
            (album.isNotEmpty || showAlbumPlaceholder || settling)) ...[
          SizedBox(height: large ? 6 : 2),
          if (showAlbumPlaceholder)
            const MetaPlaceholder(widthFactor: 0.32, height: 14)
          else
            OdometerMarquee(
              text: album.isEmpty && settling ? ' ' : album,
              textAlign: TextAlign.start,
              height: large ? 20 : 18,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.15,
                  ),
            ),
        ],
      ],
    );
  }
}

class _ControlsBlock extends StatelessWidget {
  const _ControlsBlock({
    required this.format,
    required this.player,
    required this.playing,
    required this.shuffle,
    required this.loop,
    required this.details,
    required this.scheme,
    required this.onOpenMenu,
    required this.menuTooltip,
    this.large = false,
  });

  final String Function(Duration) format;
  final PlayerController player;
  final bool playing;
  final bool shuffle;
  final Loop loop;
  final String details;
  final ColorScheme scheme;
  final VoidCallback onOpenMenu;
  final String menuTooltip;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final skipSize = large ? 40.0 : 32.0;
    final playPad = large ? 18.0 : 14.0;
    final playIcon = large ? 36.0 : 30.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SeekBar(format: format),
        SizedBox(height: large ? 10 : 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
              iconSize: skipSize,
              onPressed: () async {
                await HapticFeedback.lightImpact();
                await player.previous();
              },
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                shape: const CircleBorder(),
                padding: EdgeInsets.all(playPad),
                backgroundColor: AppTheme.playerPrimary,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                await HapticFeedback.mediumImpact();
                await player.playPause();
              },
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: playIcon,
              ),
            ),
            IconButton(
              iconSize: skipSize,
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
        SizedBox(height: large ? 8 : 0),
        Row(
          children: [
            Expanded(
              child: Text(
                details,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppTheme.playerPrimarySoft,
                      letterSpacing: 0.2,
                    ),
              ),
            ),
            IconButton(
              tooltip: menuTooltip,
              onPressed: onOpenMenu,
              icon: const Icon(
                Icons.menu_rounded,
                color: AppTheme.playerPrimarySoft,
              ),
            ),
          ],
        ),
      ],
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
    final duration = context.select((PlayerController p) => p.duration);
    // positionListenable — scrubber only, no PlayerController rebuild flood.
    return ValueListenableBuilder<Duration>(
      valueListenable: player.positionListenable,
      builder: (context, position, _) {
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
                trackHeight: 3,
                activeTrackColor: AppTheme.playerPrimary,
                inactiveTrackColor:
                    AppTheme.playerPrimary.withValues(alpha: 0.22),
                thumbColor: AppTheme.playerPrimarySoft,
                overlayColor: AppTheme.playerPrimary.withValues(alpha: 0.12),
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 6),
              ),
              child: Slider(
                value: value,
                max: maxMs,
                onChanged: (next) => setState(() => _dragMs = next),
                onChangeEnd: (next) async {
                  final target = Duration(milliseconds: next.round());
                  setState(() => _dragMs = next);
                  await player.seek(target);
                  if (mounted) setState(() => _dragMs = null);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.format(Duration(milliseconds: value.round())),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    widget.format(Duration(milliseconds: endMs)),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ),
            ),
          ],
        );
      },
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
