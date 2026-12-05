import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../l10n/app_strings.dart';
import '../models/remote_entry.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/audio_extensions.dart';
import '../services/cover_art_service.dart';
import '../services/player_controller.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/alphabet_index_bar.dart';
import '../widgets/app_page_route.dart';
import '../widgets/cover_placeholder.dart';
import '../widgets/inset_group.dart';
import '../widgets/top_toast.dart';

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({
    super.key,
    required this.server,
    this.share,
    this.path = '',
  });

  final ServerConfig server;
  final String? share;
  final String path;

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  final _uuid = const Uuid();
  final _scroll = ScrollController();

  List<String> _shares = [];
  List<RemoteEntry> _entries = [];
  bool _loading = true;
  String? _error;
  Uint8List? _folderCover;
  bool _coverLoading = false;
  bool _didInitialScroll = false;

  String? get _share => widget.share ?? widget.server.share;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollOnceToPlaying(String? path) {
    if (_didInitialScroll || path == null || path.isEmpty) return;
    final idx = _entries.indexWhere((e) => !e.isDirectory && e.path == path);
    if (idx < 0) return;
    _didInitialScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      const approxTile = 72.0;
      final target = (idx * approxTile).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      _scroll.jumpTo(target);
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _folderCover = null;
    });
    try {
      final state = context.read<AppState>();
      final password = await state.passwordFor(widget.server);
      if (widget.server.isLocal) {
        _shares = [];
        _entries = await state.local.listDirectory(
          rootPath: widget.server.localRootPath,
          path: widget.path,
          server: widget.server,
        );
      } else if (widget.server.isSmb && (_share == null || _share!.isEmpty)) {
        _shares = await state.smb.listShares(
          server: widget.server,
          password: password,
        );
        _entries = [];
      } else if (widget.server.isHttps) {
        _shares = [];
        _entries = await state.https.listDirectory(
          server: widget.server,
          password: password,
          path: widget.path,
        );
      } else if (widget.server.isSmb) {
        _entries = await state.smb.listDirectory(
          server: widget.server,
          password: password,
          share: _share!,
          path: widget.path,
        );
      } else {
        _entries = await state.ftp.listDirectory(
          server: widget.server,
          password: password,
          path: widget.path,
        );
      }
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        // Covers after the list is visible — force refresh so stale misses retry.
        unawaited(_loadFolderCover());
      }
    }
  }

  Future<void> _loadFolderCover() async {
    if (widget.server.isSmb &&
        !widget.server.isLocal &&
        (_share == null || _share!.isEmpty)) {
      return;
    }
    if (_entries.every((e) => e.isDirectory)) return;
    setState(() => _coverLoading = true);
    try {
      CoverArtService.instance.invalidateMisses();
      final bytes = await CoverArtService.instance.coverForFolder(
        serverId: widget.server.id,
        folderPath: widget.server.isLocal && widget.path.isEmpty
            ? widget.server.localRootPath
            : widget.path,
        share: _share,
        force: true,
      );
      if (!mounted) return;
      setState(() {
        _folderCover = bytes;
        _coverLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _coverLoading = false);
    }
  }

  void _openDirectory(RemoteEntry entry) {
    Navigator.of(context).push(
      appPageRoute(
        builder: (_) => BrowserScreen(
          server: widget.server,
          share: _share,
          path: entry.path,
        ),
      ),
    );
  }

  void _openShare(String share) {
    Navigator.of(context).push(
      appPageRoute(
        builder: (_) => BrowserScreen(
          server: widget.server,
          share: share,
          path: '',
        ),
      ),
    );
  }

  List<TrackItem> _tracksInFolder() {
    final audios = _entries.where((e) => e.isAudio).toList();
    final folderLabel =
        fileNameOf(widget.path).isEmpty ? null : fileNameOf(widget.path);
    final tracks = <TrackItem>[];
    for (final audio in audios) {
      final parsed = parseTrackName(audio.name);
      final apiTitle = audio.title?.trim();
      final apiArtist = audio.artist?.trim();
      final apiAlbum = audio.album?.trim();
      tracks.add(
        TrackItem(
          id: _uuid.v4(),
          serverId: widget.server.id,
          protocol: widget.server.protocol,
          // Prefer cloud/API metadata; fall back to filename parse.
          title: (apiTitle != null && apiTitle.isNotEmpty)
              ? apiTitle
              : parsed.title,
          path: audio.path,
          artist: needsWavTranscode(audio.name)
              ? null
              : ((apiArtist != null && apiArtist.isNotEmpty)
                  ? apiArtist
                  : parsed.artist),
          share: _share,
          album: (apiAlbum != null && apiAlbum.isNotEmpty)
              ? apiAlbum
              : folderLabel,
        ),
      );
    }
    return tracks;
  }

  Future<void> _playFrom(RemoteEntry entry) async {
    final tracks = _tracksInFolder();
    if (tracks.isEmpty) return;
    final start = tracks.indexWhere((t) => t.path == entry.path);
    try {
      await context.read<PlayerController>().playTracks(
            tracks,
            startIndex: start < 0 ? 0 : start,
          );
    } catch (error) {
      if (mounted) {
        TopToast.show(context, message: '$error');
      }
    }
  }

  Future<void> _playAll() async {
    final s = AppStrings.of(context);
    final tracks = _tracksInFolder();
    if (tracks.isEmpty) {
      if (mounted) {
        TopToast.show(context, message: s.noAudioInFolder, isError: false);
      }
      return;
    }
    try {
      await context.read<PlayerController>().playTracks(
            tracks,
            startIndex: 0,
          );
    } catch (error) {
      if (mounted) {
        TopToast.show(context, message: '$error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final player = context.watch<PlayerController>();
    final playingPath = player.current?.path ?? player.lastPlayed?.path;
    final playingServer = player.current?.serverId ?? player.lastPlayed?.serverId;
    final highlightPath =
        playingServer == widget.server.id ? playingPath : null;
    if (!_loading && _error == null && highlightPath != null) {
      _scrollOnceToPlaying(highlightPath);
    }

    final title = widget.server.isLocal
        ? (widget.path.isEmpty
            ? widget.server.name
            : fileNameOf(widget.path))
        : widget.server.isSmb && (_share == null || _share!.isEmpty)
            ? s.shares
            : (widget.path.isEmpty
                ? (_share ?? widget.server.name)
                : fileNameOf(widget.path));

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (_coverLoading)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(s.retry),
                        ),
                      ],
                    ),
                  ),
                )
              : widget.server.isSmb && (_share == null || _share!.isEmpty)
                  ? Scrollbar(
                      controller: _scroll,
                      thumbVisibility: true,
                      child: ListView(
                        controller: _scroll,
                        children: [
                          InsetGroup(
                            children: [
                              for (final share in _shares)
                                InsetTile(
                                  title: share,
                                  leading: const Icon(Icons.folder_rounded),
                                  onTap: () => _openShare(share),
                                ),
                            ],
                          ),
                          const SizedBox(height: 100),
                        ],
                      ),
                    )
                  : _buildEntriesBody(s, highlightPath),
    );
  }

  Widget _buildEntriesBody(AppStrings s, String? highlightPath) {
    // A–Z rail for folder-heavy or long directory listings.
    final dirCount = _entries.where((e) => e.isDirectory).length;
    final showAlpha = dirCount >= 6 || _entries.length >= 12;
    final letterIndex = <String, int>{};
    if (showAlpha) {
      for (var i = 0; i < _entries.length; i++) {
        final e = _entries[i];
        final label = e.isDirectory ? e.name : parseTrackName(e.name).title;
        final letter = AlphabetIndexBar.letterFor(label);
        letterIndex.putIfAbsent(letter, () => i);
      }
    }
    final activeLetters = [
      for (final L in AlphabetIndexBar.defaults)
        if (letterIndex.containsKey(L)) L,
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: true,
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.only(bottom: 100),
              itemCount: _entries.isEmpty ? 0 : 1,
              itemBuilder: (context, _) {
                final hasAudio = _entries.any((e) => e.isAudio);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasAudio)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: FilledButton.tonalIcon(
                          onPressed: _playAll,
                          icon: const Icon(Icons.playlist_play_rounded),
                          label: Text(s.playAll),
                        ),
                      ),
                    InsetGroup(
                      children: [
                        for (final entry in _entries)
                          InsetTile(
                            title: entry.isDirectory
                                ? entry.name
                                : parseTrackName(entry.name).title,
                            subtitle: entry.isDirectory
                                ? s.folder
                                : _subtitleFor(entry, s),
                            tileColor: !entry.isDirectory &&
                                    entry.path == highlightPath
                                ? AppTheme.playerPrimary.withValues(alpha: 0.16)
                                : null,
                            titleColor: !entry.isDirectory &&
                                    entry.path == highlightPath
                                ? AppTheme.playerPrimarySoft
                                : null,
                            subtitleColor: !entry.isDirectory &&
                                    entry.path == highlightPath
                                ? AppTheme.playerPrimarySoft
                                    .withValues(alpha: 0.85)
                                : null,
                            leading: entry.isDirectory
                                ? const Icon(Icons.folder_rounded)
                                : CoverArtView(
                                    bytes: _folderCover,
                                    size: 44,
                                    borderRadius: 10,
                                    fallbackColor: AppTheme.missingCover,
                                    formatBadge: _folderCover == null
                                        ? '.${extensionOf(entry.name)}'
                                        : null,
                                  ),
                            onTap: () {
                              if (entry.isDirectory) {
                                _openDirectory(entry);
                              } else if (entry.isAudio) {
                                _playFrom(entry);
                              }
                            },
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        if (showAlpha && activeLetters.isNotEmpty)
          SizedBox(
            width: 22,
            child: AlphabetIndexBar(
              letters: activeLetters,
              onSelect: (letter) {
                final idx = letterIndex[letter];
                if (idx == null || !_scroll.hasClients) return;
                const approxTile = 72.0;
                final target = (idx * approxTile).clamp(
                  0.0,
                  _scroll.position.maxScrollExtent,
                );
                _scroll.jumpTo(target);
              },
            ),
          ),
      ],
    );
  }

  String _subtitleFor(RemoteEntry entry, AppStrings s) {
    if (isModuleFile(entry.name)) {
      return entry.name;
    }
    final parsed = parseTrackName(entry.name);
    if (parsed.artist != null && parsed.artist!.isNotEmpty) {
      return '${parsed.artist} · ${_sizeLabel(entry.size)}';
    }
    final folder = fileNameOf(widget.path);
    if (folder.isNotEmpty) {
      return '$folder · ${_sizeLabel(entry.size)}';
    }
    return _sizeLabel(entry.size);
  }

  String _sizeLabel(int size) {
    if (size <= 0) return 'Audio';
    if (size < 1024 * 1024) {
      return '${(size / 1024).toStringAsFixed(0)} KB';
    }
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
