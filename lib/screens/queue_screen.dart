import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/audio_extensions.dart';
import '../services/cover_art_service.dart';
import '../services/player_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/cover_placeholder.dart';
import '../widgets/inset_group.dart';
import '../widgets/like_button.dart';
import '../widgets/playing_indicator.dart';

class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  final _scroll = ScrollController();
  bool _didInitialScroll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollOnceToActive());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollOnceToActive() {
    if (_didInitialScroll || !mounted) return;
    final player = context.read<PlayerController>();
    final index = player.index;
    if (!_scroll.hasClients || index < 0) return;
    _didInitialScroll = true;
    const approxTile = 72.0;
    final target = (index * approxTile).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    _scroll.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerController>();
    final s = AppStrings.of(context);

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
  String? _url;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _QueueTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.path != widget.track.path ||
        oldWidget.track.serverId != widget.track.serverId ||
        oldWidget.track.coverUrl != widget.track.coverUrl) {
      _bytes = null;
      _url = null;
      _load();
    }
  }

  Future<void> _load() async {
    if (isModuleFile(widget.track.path)) {
      if (mounted) {
        setState(() {
          _bytes = null;
          _url = null;
        });
      }
      return;
    }
    try {
      if (widget.track.protocol == ServerProtocol.https) {
        final url =
            await CoverArtService.instance.urlForTrack(widget.track);
        if (!mounted) return;
        setState(() {
          _url = url;
          _bytes = null;
        });
        return;
      }
      final bytes =
          await CoverArtService.instance.coverForTrack(widget.track);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _url = null;
      });
    } catch (_) {}
  }

  String get _title {
    if (widget.track.title.trim().isNotEmpty) return widget.track.title;
    return titleFromFileName(fileNameOf(widget.track.path));
  }

  String get _artist {
    final fromTrack = widget.track.artist?.trim();
    final fileName = fileNameOf(widget.track.path);
    if (fromTrack != null &&
        fromTrack.isNotEmpty &&
        fromTrack != fileName) {
      return fromTrack;
    }
    if (needsWavTranscode(widget.track.path)) {
      return fileName;
    }
    final parsed = parseTrackName(fileName);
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
        url: _url,
        size: 44,
        borderRadius: 10,
        fallbackColor: AppTheme.missingCover,
        formatBadge: (_bytes == null && (_url == null || _url!.isEmpty))
            ? '.${extensionOf(widget.track.path)}'
            : null,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LikeButton(track: widget.track, size: 20),
          widget.active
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
        ],
      ),
      onTap: widget.onTap,
      onLongPress: () => showTrackActionsSheet(context, widget.track),
    );
  }
}
