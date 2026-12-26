import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/remote_entry.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/audio_extensions.dart';
import '../services/cover_art_service.dart';
import '../services/library_play_all_service.dart';
import '../services/player_controller.dart';
import '../services/track_duration_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/album_folder_header.dart';
import '../widgets/alphabet_index_bar.dart';
import '../widgets/app_page_route.dart';
import '../widgets/cover_placeholder.dart';
import '../widgets/folder_cover_leading.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/inset_group.dart';
import '../widgets/like_button.dart';
import '../widgets/play_all_mode_sheet.dart';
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
  final _scroll = ScrollController();

  List<String> _shares = [];
  List<RemoteEntry> _entries = [];
  bool _loading = true;
  String? _error;
  Uint8List? _folderCover;
  String? _folderCoverUrl;
  bool _coverLoading = false;
  bool _didInitialScroll = false;
  bool _buildingPlayAll = false;
  final Map<String, int> _durations = {};
  int _totalDurationMs = 0;
  bool _durationsLoading = false;

  String? get _share => widget.share ?? widget.server.share;

  bool get _hasAudio => _entries.any((e) => e.isAudio);
  bool get _hasDirectories => _entries.any((e) => e.isDirectory);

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
      _folderCoverUrl = null;
      _durations.clear();
      _totalDurationMs = 0;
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
      // Seed known HTTPS durations.
      for (final e in _entries) {
        if (e.isAudio && e.durationMs != null && e.durationMs! > 0) {
          _durations[e.path] = e.durationMs!;
        }
      }
      _recomputeTotalDuration();
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        // Only load cover inside album folders (track list). Parent dirs keep icons.
        if (_hasAudio) unawaited(_loadFolderCover());
        unawaited(_probeDurations());
      }
    }
  }

  void _recomputeTotalDuration() {
    var sum = 0;
    for (final e in _entries.where((e) => e.isAudio)) {
      final ms = _durations[e.path] ?? e.durationMs;
      if (ms != null && ms > 0) sum += ms;
    }
    _totalDurationMs = sum;
  }

  bool get _isDesktop =>
      !kIsWeb &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  Future<void> _loadFolderCover() async {
    if (widget.server.isSmb &&
        !widget.server.isLocal &&
        (_share == null || _share!.isEmpty)) {
      return;
    }
    // Album folders (audio/cover) or HTTPS trees (public /v1/public/covers).
    if (!_hasAudio &&
        !_entries.any((e) => e.isCover) &&
        !(widget.server.isHttps && _hasDirectories)) {
      return;
    }
    setState(() => _coverLoading = true);
    try {
      final folderPath = widget.server.isLocal && widget.path.isEmpty
          ? widget.server.localRootPath
          : widget.path;

      // HTTPS: use public cover URL directly — no download/save.
      if (widget.server.isHttps) {
        String? url;
        for (final e in _entries) {
          final u = e.coverUrl?.trim();
          if (u != null && u.startsWith('https://')) {
            url = u;
            break;
          }
        }
        url ??= await CoverArtService.instance.urlForFolder(
          serverId: widget.server.id,
          folderPath: folderPath,
          share: _share,
        );
        if (!mounted) return;
        setState(() {
          _folderCoverUrl = url;
          _folderCover = null;
          _coverLoading = false;
        });
        return;
      }

      final bytes = await CoverArtService.instance.coverForFolder(
        serverId: widget.server.id,
        folderPath: folderPath,
        share: _share,
      );
      if (!mounted) return;
      setState(() {
        _folderCover = bytes;
        _folderCoverUrl = null;
        _coverLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _coverLoading = false);
    }
  }

  Future<void> _probeDurations() async {
    final audios = _entries.where((e) => e.isAudio).toList();
    if (audios.isEmpty) return;
    // HTTPS / API: use listed duration_ms only — never download for probe.
    if (widget.server.isHttps) {
      for (final e in audios) {
        final ms = e.durationMs;
        if (ms != null && ms > 0) _durations[e.path] = ms;
      }
      _recomputeTotalDuration();
      if (mounted) setState(() {});
      return;
    }
    if (audios.every((e) => (e.durationMs ?? 0) > 0)) {
      _recomputeTotalDuration();
      if (mounted) setState(() {});
      return;
    }
    // Cap probe work: first 24 tracks, low concurrency (RAM/CPU).
    final sample = audios.take(24).toList();
    setState(() => _durationsLoading = true);
    try {
      await TrackDurationService.instance.probeMany(
        server: widget.server,
        entries: sample,
        share: _share,
        onEach: (path, ms) {
          if (!mounted) return;
          if (ms != null && ms > 0) {
            setState(() {
              _durations[path] = ms;
              _recomputeTotalDuration();
            });
          }
        },
      );
    } catch (_) {
    } finally {
      if (mounted) setState(() => _durationsLoading = false);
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

  TrackItem _trackFromEntry(RemoteEntry audio) {
    final folderLabel =
        fileNameOf(widget.path).isEmpty ? null : fileNameOf(widget.path);
    final parsed = parseTrackName(audio.name);
    final apiTitle = audio.title?.trim();
    final apiArtist = audio.artist?.trim();
    final apiAlbum = audio.album?.trim();
    return TrackItem(
      id: '${widget.server.id}:${audio.path}',
      serverId: widget.server.id,
      protocol: widget.server.protocol,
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
      coverUrl: audio.coverUrl,
    );
  }

  List<TrackItem> _tracksInFolder() {
    final audios = _entries.where((e) => e.isAudio).toList();
    final tracks = <TrackItem>[];
    for (final audio in audios) {
      tracks.add(_trackFromEntry(audio));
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

  Future<void> _playAllFolder() async {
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

  Future<void> _playAllDeep() async {
    final s = AppStrings.of(context);
    if (_buildingPlayAll) return;
    final mode = await showPlayAllModeSheet(context);
    if (!mounted || mode == null) return;
    setState(() => _buildingPlayAll = true);
    var lastShown = 0;
    if (_isDesktop) {
      TopToast.showProgress(context, message: s.buildingPlayAllCount(0));
    } else {
      TopToast.show(context, message: s.buildingPlayAll, isError: false);
    }
    try {
      final state = context.read<AppState>();
      final tracks = await LibraryPlayAllService(state).collect(
        server: widget.server,
        share: _share,
        path: widget.path,
        onProgress: _isDesktop
            ? (count) {
                if (count == 1 || count - lastShown >= 5) {
                  lastShown = count;
                  TopToast.update(s.buildingPlayAllCount(count));
                }
              }
            : null,
      );
      if (!mounted) return;
      if (tracks.isEmpty) {
        TopToast.show(context, message: s.noAudioInFolder, isError: false);
        return;
      }
      if (_isDesktop) {
        TopToast.update(s.buildingPlayAllCount(tracks.length));
      }
      await context.read<PlayerController>().playTracks(
            tracks,
            startIndex: 0,
            shuffleEnabled: mode == PlayAllMode.shuffleAll,
          );
      TopToast.hide();
    } catch (error) {
      if (mounted) {
        TopToast.show(context, message: '$error');
      }
    } finally {
      if (mounted) setState(() => _buildingPlayAll = false);
      if (_isDesktop) TopToast.hide();
    }
  }

  String _albumTitle(AppStrings s) {
    final fromMeta = _entries
        .where((e) => e.isAudio)
        .map((e) => e.album?.trim())
        .whereType<String>()
        .where((v) => v.isNotEmpty);
    final common = _commonValue(fromMeta);
    if (common != null) return common;
    final name = fileNameOf(widget.path);
    if (name.isNotEmpty) return name;
    return widget.server.name;
  }

  String _albumArtist(AppStrings s) {
    final fromMeta = _entries
        .where((e) => e.isAudio)
        .map((e) => e.artist?.trim())
        .whereType<String>()
        .where((v) => v.isNotEmpty);
    final commonMeta = _commonValue(fromMeta);
    if (commonMeta != null) return commonMeta;

    final fromNames = _entries
        .where((e) => e.isAudio)
        .map((e) => parseTrackName(e.name).artist?.trim())
        .whereType<String>()
        .where((v) => v.isNotEmpty);
    final commonName = _commonValue(fromNames);
    if (commonName != null) return commonName;
    return s.unknownArtist;
  }

  String? _commonValue(Iterable<String> values) {
    String? first;
    for (final v in values) {
      if (first == null) {
        first = v;
      } else if (first.toLowerCase() != v.toLowerCase()) {
        return null;
      }
    }
    return first;
  }

  String _formatTotalDuration(AppStrings s) {
    if (_totalDurationMs <= 0) {
      return _durationsLoading ? s.calculatingDuration : '';
    }
    final total = Duration(milliseconds: _totalDurationMs);
    final hours = total.inHours;
    final minutes = total.inMinutes.remainder(60);
    final seconds = total.inSeconds.remainder(60);
    if (hours > 0) {
      return s.durationHoursMinutes(hours, minutes);
    }
    if (minutes > 0) {
      return s.durationMinutesSeconds(minutes, seconds);
    }
    return s.durationSeconds(seconds);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    // select — never watch: position ticks used to rebuild every tile/cover.
    final highlightPath = context.select((PlayerController p) {
      final t = p.current ?? p.lastPlayed;
      if (t == null || t.serverId != widget.server.id) return null;
      return t.path;
    });
    if (!_loading && _error == null && highlightPath != null) {
      _scrollOnceToPlaying(highlightPath);
    }

    final title = widget.server.isLocal
        ? (widget.path.isEmpty ? widget.server.name : fileNameOf(widget.path))
        : widget.server.isSmb && (_share == null || _share!.isEmpty)
            ? s.shares
            : (widget.path.isEmpty
                ? (_share ?? widget.server.name)
                : fileNameOf(widget.path));

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (_coverLoading || _buildingPlayAll || _durationsLoading)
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
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: FilledButton.tonalIcon(
                              onPressed:
                                  _buildingPlayAll ? null : _playAllDeep,
                              icon: const Icon(Icons.playlist_play_rounded),
                              label: Text(s.playEverything),
                            ),
                          ),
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

    final showAlbumHeader = _hasAudio;
    final showDeepPlayAll = _hasDirectories;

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
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showAlbumHeader)
                      AlbumFolderHeader(
                        coverBytes: _folderCover,
                        coverUrl: _folderCoverUrl,
                        coverLoading: _coverLoading,
                        albumTitle: _albumTitle(s),
                        artist: _albumArtist(s),
                        trackCountLabel: s.trackCount(
                          _entries.where((e) => e.isAudio).length,
                        ),
                        totalDurationLabel: _formatTotalDuration(s),
                        onPlayAll: _playAllFolder,
                      )
                    else if (showDeepPlayAll)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: FilledButton.tonalIcon(
                          onPressed: _buildingPlayAll ? null : _playAllDeep,
                          icon: const Icon(Icons.playlist_play_rounded),
                          label: Text(s.playEverything),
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
                                ? FolderCoverLeading(
                                    serverId: widget.server.id,
                                    folderPath: entry.path,
                                    share: _share,
                                    protocol: widget.server.protocol,
                                    coverUrl: entry.coverUrl,
                                  )
                                : CoverArtView(
                                    bytes: _folderCover,
                                    url: entry.coverUrl?.startsWith('https://') ==
                                            true
                                        ? entry.coverUrl
                                        : _folderCoverUrl,
                                    size: 44,
                                    borderRadius: 10,
                                    fallbackColor: AppTheme.missingCover,
                                    formatBadge: (_folderCover == null &&
                                            _folderCoverUrl == null &&
                                            (entry.coverUrl == null ||
                                                !entry.coverUrl!
                                                    .startsWith('https://')))
                                        ? '.${extensionOf(entry.name)}'
                                        : null,
                                  ),
                            trailing: entry.isAudio
                                ? LikeButton(track: _trackFromEntry(entry))
                                : const Icon(Icons.chevron_right_rounded),
                            onTap: () {
                              if (entry.isDirectory) {
                                _openDirectory(entry);
                              } else if (entry.isAudio) {
                                _playFrom(entry);
                              }
                            },
                            onLongPress: entry.isAudio
                                ? () => showTrackActionsSheet(
                                      context,
                                      _trackFromEntry(entry),
                                    )
                                : null,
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
    final ms = _durations[entry.path] ?? entry.durationMs;
    final dur = ms != null && ms > 0 ? _formatTrackDuration(ms) : null;
    if (parsed.artist != null && parsed.artist!.isNotEmpty) {
      if (dur != null) return '${parsed.artist} · $dur';
      return '${parsed.artist} · ${_sizeLabel(entry.size)}';
    }
    final folder = fileNameOf(widget.path);
    if (folder.isNotEmpty) {
      if (dur != null) return '$folder · $dur';
      return '$folder · ${_sizeLabel(entry.size)}';
    }
    return dur ?? _sizeLabel(entry.size);
  }

  String _formatTrackDuration(int ms) {
    final total = Duration(milliseconds: ms);
    final minutes = total.inMinutes;
    final seconds = total.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _sizeLabel(int size) {
    if (size <= 0) return 'Audio';
    if (size < 1024 * 1024) {
      return '${(size / 1024).toStringAsFixed(0)} KB';
    }
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
