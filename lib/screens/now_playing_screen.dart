import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:provider/provider.dart';

import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/cover_placeholder.dart';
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

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final scheme = Theme.of(context).colorScheme;
    final maxMs = player.duration.inMilliseconds <= 0
        ? 1.0
        : player.duration.inMilliseconds.toDouble();
    final value = player.position.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 240) {
          Navigator.of(context).maybePop();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF100E16),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: const Text('Sonando'),
          actions: [
            IconButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const QueueScreen()),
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
              children: [
                const Spacer(),
                CoverArtView(
                  bytes: player.coverBytes,
                  size: MediaQuery.sizeOf(context).width - 72,
                  borderRadius: 28,
                ),
                const SizedBox(height: 28),
                Text(
                  player.displayTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  player.displayArtist,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                Text(
                  player.displayAlbum,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 18),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: AppTheme.nowPlayingAmber,
                    thumbColor: AppTheme.nowPlayingAmber,
                  ),
                  child: Slider(
                    value: value,
                    max: maxMs,
                    onChanged: (next) {
                      player.seek(Duration(milliseconds: next.round()));
                    },
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_format(player.position)),
                    Text(_format(player.duration)),
                  ],
                ),
                const SizedBox(height: 8),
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
                            ? AppTheme.nowPlayingAmber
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
                        backgroundColor: AppTheme.nowPlayingAmber,
                        foregroundColor: Colors.black,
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
                            : AppTheme.nowPlayingAmber,
                      ),
                    ),
                  ],
                ),
                if (player.buffering) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (player.errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    player.errorMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.error),
                  ),
                ],
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
