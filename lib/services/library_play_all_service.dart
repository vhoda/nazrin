import 'package:uuid/uuid.dart';

import '../models/remote_entry.dart';
import '../models/server_config.dart';
import '../models/track_item.dart';
import '../state/app_state.dart';
import 'audio_extensions.dart';

/// Walks a library / folder tree album-by-album and builds a play-all queue.
class LibraryPlayAllService {
  LibraryPlayAllService(this._state);

  final AppState _state;
  final _uuid = const Uuid();
  static const int _maxDepth = 6;
  static const int _maxTracks = 2500;

  Future<List<TrackItem>> collect({
    required ServerConfig server,
    String? share,
    String path = '',
    void Function(int count)? onProgress,
  }) async {
    final password = await _state.passwordFor(server);
    final effectiveShare = share ?? server.share;
    final tracks = <TrackItem>[];
    await _walk(
      server: server,
      password: password,
      share: effectiveShare,
      path: path,
      depth: 0,
      out: tracks,
      onProgress: onProgress,
    );
    return tracks;
  }

  Future<void> _walk({
    required ServerConfig server,
    required String password,
    required String? share,
    required String path,
    required int depth,
    required List<TrackItem> out,
    void Function(int count)? onProgress,
  }) async {
    if (depth > _maxDepth || out.length >= _maxTracks) return;

    // SMB share picker root: walk each share in order.
    if (server.isSmb &&
        !server.isLocal &&
        (share == null || share.isEmpty) &&
        path.isEmpty) {
      final shares = await _state.smb.listShares(
        server: server,
        password: password,
      );
      shares.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      for (final s in shares) {
        if (out.length >= _maxTracks) return;
        await _walk(
          server: server,
          password: password,
          share: s,
          path: '',
          depth: depth + 1,
          out: out,
          onProgress: onProgress,
        );
      }
      return;
    }

    final entries = await _list(
      server: server,
      password: password,
      share: share,
      path: path,
    );

    final dirs = entries.where((e) => e.isDirectory).toList();
    final audios = entries.where((e) => e.isAudio).toList();

    // Album folder: append its tracks first (album 1, then nested albums).
    if (audios.isNotEmpty) {
      final folderLabel =
          fileNameOf(path).isEmpty ? server.name : fileNameOf(path);
      for (final audio in audios) {
        if (out.length >= _maxTracks) return;
        out.add(_toTrack(server, audio, share, folderLabel));
        onProgress?.call(out.length);
      }
    }

    for (final dir in dirs) {
      if (out.length >= _maxTracks) return;
      await _walk(
        server: server,
        password: password,
        share: share,
        path: dir.path,
        depth: depth + 1,
        out: out,
        onProgress: onProgress,
      );
    }
  }

  Future<List<RemoteEntry>> _list({
    required ServerConfig server,
    required String password,
    required String? share,
    required String path,
  }) async {
    if (server.isLocal) {
      return _state.local.listDirectory(
        rootPath: server.localRootPath,
        path: path,
        server: server,
      );
    }
    if (server.isHttps) {
      return _state.https.listDirectory(
        server: server,
        password: password,
        path: path,
      );
    }
    if (server.isSmb) {
      return _state.smb.listDirectory(
        server: server,
        password: password,
        share: share!,
        path: path,
      );
    }
    return _state.ftp.listDirectory(
      server: server,
      password: password,
      path: path,
    );
  }

  TrackItem _toTrack(
    ServerConfig server,
    RemoteEntry audio,
    String? share,
    String folderLabel,
  ) {
    final parsed = parseTrackName(audio.name);
    final apiTitle = audio.title?.trim();
    final apiArtist = audio.artist?.trim();
    final apiAlbum = audio.album?.trim();
    return TrackItem(
      id: _uuid.v4(),
      serverId: server.id,
      protocol: server.protocol,
      title: (apiTitle != null && apiTitle.isNotEmpty)
          ? apiTitle
          : parsed.title,
      path: audio.path,
      artist: needsWavTranscode(audio.name)
          ? null
          : ((apiArtist != null && apiArtist.isNotEmpty)
              ? apiArtist
              : parsed.artist),
      share: share,
      album: (apiAlbum != null && apiAlbum.isNotEmpty) ? apiAlbum : folderLabel,
      coverUrl: audio.coverUrl,
    );
  }
}
