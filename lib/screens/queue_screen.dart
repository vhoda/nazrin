import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/track_item.dart';
import '../services/audio_extensions.dart';
import '../services/cover_art_service.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/cover_placeholder.dart';
import '../widgets/inset_group.dart';
import '../widgets/playing_indicator.dart';

class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  final _scroll = ScrollController();
  int? _lastScrolledIndex;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToActive(int index) {
    if (_lastScrolledIndex == index) return;
    _lastScrolledIndex = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || index < 0) return;
      const approxTile = 72.0;
      final target = (index * approxTile).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final s = AppStrings.of(context);
    if (player.queue.isNotEmpty && player.index >= 0) {
      _scrollToActive(player.index);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(s.queue),
        foregroundColor: AppTheme.playerPrimarySoft,
      ),
      body: player.queue.isEmpty
          ? Center(child: Text(s.emptyQueue))
          : ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.only(bottom: 100),
              itemCount: 1,
              itemBuilder: (context, _) {
                return InsetGroup(
                  children: [
                    for (var i = 0; i < player.queue.length; i++)
                      _QueueTile(
                        track: player.queue[i],
                        index: i,
                        active: i == player.index,
                        playing: i == player.index && player.playing,
                        unknownArtist: s.unknownArtist,
                        onTap: () => player.jumpTo(i),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

class _QueueTile extends StatefulWidget {
  const _QueueTile({
    required this.track,
    required this.index,
    required this.active,
    required this.playing,
    required this.unknownArtist,
    required this.onTap,
  });

  final TrackItem track;
  final int index;
  final bool active;
  final bool playing;
  final String unknownArtist;
  final VoidCallback onTap;

  @override
  State<_QueueTile> createState() => _QueueTileState();
}

class _QueueTileState extends State<_QueueTile> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _QueueTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.path != widget.track.path ||
        oldWidget.track.serverId != widget.track.serverId) {
      _bytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    if (isModuleFile(widget.track.path)) {
      if (mounted) setState(() => _bytes = null);
      return;
    }
    try {
      final bytes = await CoverArtService.instance.coverForFolder(
        serverId: widget.track.serverId,
        folderPath: parentRemotePath(widget.track.path),
        share: widget.track.share,
        force: false,
      );
      if (!mounted) return;
      setState(() => _bytes = bytes);
    } catch (_) {}
  }

  String get _title {
    if (widget.track.title.trim().isNotEmpty) return widget.track.title;
    return titleFromFileName(fileNameOf(widget.track.path));
  }

  String get _artist {
    if (isModuleFile(widget.track.path)) {
      return fileNameOf(widget.track.path);
    }
    final fromTrack = widget.track.artist?.trim();
    if (fromTrack != null && fromTrack.isNotEmpty) return fromTrack;
    final parsed = parseTrackName(fileNameOf(widget.track.path));
    if (parsed.artist != null && parsed.artist!.isNotEmpty) {
      return parsed.artist!;
    }
    final album = widget.track.album?.trim();
    if (album != null && album.isNotEmpty) return album;
    return widget.unknownArtist;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InsetTile(
      title: _title,
      subtitle: _artist,
      tileColor: widget.active
          ? AppTheme.playerPrimary.withValues(alpha: 0.16)
          : null,
      titleColor: widget.active ? AppTheme.playerPrimarySoft : null,
      subtitleColor: widget.active
          ? AppTheme.playerPrimarySoft.withValues(alpha: 0.85)
          : null,
      leading: CoverArtView(
        bytes: _bytes,
        size: 44,
        borderRadius: 10,
        fallbackColor: AppTheme.missingCover,
        formatBadge: _bytes == null
            ? '.${extensionOf(widget.track.path)}'
            : null,
      ),
      trailing: widget.active
          ? (widget.playing
              ? const PlayingIndicator()
              : const Icon(
                  Icons.pause_rounded,
                  color: AppTheme.playerPrimarySoft,
                ))
          : Text(
              '${widget.index + 1}',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
      onTap: widget.onTap,
    );
  }
}
