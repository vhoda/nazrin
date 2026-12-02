import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../l10n/app_strings.dart';
import '../models/remote_entry.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../services/audio_extensions.dart';
import '../services/player_controller.dart';
import '../state/app_state.dart';
import '../widgets/inset_group.dart';
import '../widgets/top_toast.dart';

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key, required this.server});

  final ServerConfig server;

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  final _uuid = const Uuid();
  late String? _share = widget.server.share;
  late String _path = widget.server.initialPath;
  List<String> _shares = [];
  List<RemoteEntry> _entries = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final state = context.read<AppState>();
      final password = await state.passwordFor(widget.server);
      if (widget.server.isSmb && (_share == null || _share!.isEmpty)) {
        _shares = await state.smb.listShares(
          server: widget.server,
          password: password,
        );
        _entries = [];
      } else if (widget.server.isSmb) {
        _entries = await state.smb.listDirectory(
          server: widget.server,
          password: password,
          share: _share!,
          path: _path,
        );
      } else {
        _entries = await state.ftp.listDirectory(
          server: widget.server,
          password: password,
          path: _path,
        );
      }
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openDirectory(RemoteEntry entry) async {
    setState(() => _path = entry.path);
    await _load();
  }

  Future<void> _openShare(String share) async {
    setState(() {
      _share = share;
      _path = '';
    });
    await _load();
  }

  Future<void> _playFrom(RemoteEntry entry) async {
    final audios = _entries.where((e) => e.isAudio).toList();
    final start = audios.indexWhere((e) => e.path == entry.path);
    final tracks = [
      for (final audio in audios)
        TrackItem(
          id: _uuid.v4(),
          serverId: widget.server.id,
          protocol: widget.server.protocol,
          title: titleFromFileName(audio.name),
          path: audio.path,
          share: _share,
          album: fileNameOf(_path).isEmpty ? null : fileNameOf(_path),
        ),
    ];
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

  Future<bool> _onWillPop() async {
    if (widget.server.isSmb &&
        _share != null &&
        _share!.isNotEmpty &&
        _path.isEmpty &&
        (widget.server.share == null || widget.server.share!.isEmpty)) {
      setState(() {
        _share = null;
        _shares = [];
      });
      await _load();
      return false;
    }
    if (_path.isNotEmpty) {
      setState(() => _path = parentRemotePath(_path));
      await _load();
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final title = widget.server.isSmb && (_share == null || _share!.isEmpty)
        ? s.shares
        : (_path.isEmpty ? (_share ?? widget.server.name) : fileNameOf(_path));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          actions: [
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
                    ? ListView(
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
                        ],
                      )
                    : ListView(
                        children: [
                          InsetGroup(
                            children: [
                              for (final entry in _entries)
                                InsetTile(
                                  title: entry.name,
                                  subtitle: entry.isDirectory
                                      ? s.folder
                                      : _sizeLabel(entry.size),
                                  leading: Icon(
                                    entry.isDirectory
                                        ? Icons.folder_rounded
                                        : Icons.audiotrack_rounded,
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
                          const SizedBox(height: 100),
                        ],
                      ),
      ),
    );
  }

  String _sizeLabel(int size) {
    if (size <= 0) return 'Audio';
    if (size < 1024 * 1024) {
      return '${(size / 1024).toStringAsFixed(0)} KB';
    }
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
