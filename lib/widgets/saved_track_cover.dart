import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../models/saved_track.dart';
import '../models/server_config.dart';
import '../services/audio_extensions.dart';
import '../services/cover_art_service.dart';
import '../theme/app_theme.dart';
import 'cover_placeholder.dart';

class SavedTrackCover extends StatefulWidget {
  const SavedTrackCover({
    super.key,
    required this.track,
    this.size = 44,
    this.borderRadius = 10,
  });

  final SavedTrack track;
  final double size;
  final double borderRadius;

  @override
  State<SavedTrackCover> createState() => _SavedTrackCoverState();
}

class _SavedTrackCoverState extends State<SavedTrackCover> {
  Uint8List? _bytes;
  String? _url;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SavedTrackCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.path != widget.track.path ||
        oldWidget.track.serverId != widget.track.serverId) {
      _loaded = false;
      _bytes = null;
      _url = null;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final item = widget.track.toTrackItem();
      if (item.protocol == ServerProtocol.https) {
        final url = await CoverArtService.instance.urlForTrack(item);
        if (!mounted) return;
        setState(() {
          _url = url;
          _bytes = null;
          _loaded = true;
        });
        return;
      }
      final bytes = await CoverArtService.instance.coverForTrack(item);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _url = null;
        _loaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _bytes = null;
        _url = null;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isModule = needsWavTranscode(widget.track.path);
    final hasArt =
        (_url != null && _url!.isNotEmpty) || (_bytes != null && _bytes!.isNotEmpty);
    return CoverArtView(
      bytes: _bytes,
      url: _url,
      size: widget.size,
      borderRadius: widget.borderRadius,
      fallbackColor: AppTheme.missingCover,
      formatBadge: (_loaded && !hasArt) || isModule
          ? '.${extensionOf(widget.track.path)}'
          : null,
    );
  }
}
