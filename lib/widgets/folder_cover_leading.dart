import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../models/server_config.dart';
import '../services/cover_art_service.dart';
import '../theme/app_theme.dart';
import 'cover_placeholder.dart';

/// Lazy cover for a directory tile. Shows folder icon until art arrives.
class FolderCoverLeading extends StatefulWidget {
  const FolderCoverLeading({
    super.key,
    required this.serverId,
    required this.folderPath,
    this.share,
    this.size = 44,
    this.protocol,
    this.coverUrl,
  });

  final String serverId;
  final String folderPath;
  final String? share;
  final double size;
  final ServerProtocol? protocol;
  /// HTTPS browse may already include a public cover_url.
  final String? coverUrl;

  @override
  State<FolderCoverLeading> createState() => _FolderCoverLeadingState();
}

class _FolderCoverLeadingState extends State<FolderCoverLeading> {
  Uint8List? _bytes;
  String? _url;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    scheduleMicrotask(_load);
  }

  @override
  void didUpdateWidget(covariant FolderCoverLeading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serverId != widget.serverId ||
        oldWidget.folderPath != widget.folderPath ||
        oldWidget.share != widget.share ||
        oldWidget.coverUrl != widget.coverUrl) {
      _loaded = false;
      _bytes = null;
      _url = null;
      scheduleMicrotask(_load);
    }
  }

  Future<void> _load() async {
    try {
      if (widget.protocol == ServerProtocol.https) {
        final explicit = widget.coverUrl?.trim();
        if (explicit != null && explicit.startsWith('https://')) {
          if (!mounted) return;
          setState(() {
            _url = explicit;
            _bytes = null;
            _loaded = true;
          });
          return;
        }
        final url = await CoverArtService.instance.urlForFolder(
          serverId: widget.serverId,
          folderPath: widget.folderPath,
          share: widget.share,
        );
        if (!mounted) return;
        setState(() {
          _url = url;
          _bytes = null;
          _loaded = true;
        });
        return;
      }

      final bytes = await CoverArtService.instance.coverForFolder(
        serverId: widget.serverId,
        folderPath: widget.folderPath,
        share: widget.share,
      );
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
    final hasArt = (_url != null && _url!.isNotEmpty) ||
        (_bytes != null && _bytes!.isNotEmpty);
    if (_loaded && hasArt) {
      return CoverArtView(
        bytes: _bytes,
        url: _url,
        size: widget.size,
        borderRadius: 10,
        fallbackColor: AppTheme.missingCover,
      );
    }
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Icon(
        Icons.folder_rounded,
        size: widget.size * 0.72,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}
