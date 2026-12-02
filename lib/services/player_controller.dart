import 'dart:async';
import 'dart:typed_data';

import 'package:mpv_audio_kit/mpv_audio_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../data/history_repository.dart';
import '../data/server_repository.dart';
import '../models/playback_event.dart';
import '../models/track_item.dart';
import 'ftp_range_proxy.dart';
import 'media_uri_builder.dart';

class PlayerController extends ChangeNotifier {
  PlayerController({
    ServerRepository? servers,
    HistoryRepository? history,
    FtpRangeProxy? proxy,
  })  : _servers = servers ?? ServerRepository(),
        _history = history ?? HistoryRepository(),
        _proxy = proxy ?? FtpRangeProxy() {
    _uriBuilder = MediaUriBuilder(_proxy);
  }

  final ServerRepository _servers;
  final HistoryRepository _history;
  final FtpRangeProxy _proxy;
  late final MediaUriBuilder _uriBuilder;

  Player? _player;
  final List<StreamSubscription<dynamic>> _subs = [];

  List<TrackItem> queue = [];
  int index = -1;
  bool playing = false;
  bool buffering = false;
  bool shuffle = false;
  Loop loop = Loop.off;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  Uint8List? coverBytes;
  String? errorMessage;
  Map<String, String> metadata = {};

  TrackItem? get current =>
      index >= 0 && index < queue.length ? queue[index] : null;

  Future<void> initialize() async {
    if (_player != null) return;
    await _proxy.ensureStarted();
    _player = Player();
    await _player!.setMediaSession(const MediaSession());
    _subs.addAll([
      _player!.stream.playWhenReady.listen((value) {
        playing = value;
        notifyListeners();
      }),
      _player!.stream.buffering.listen((value) {
        buffering = value;
        notifyListeners();
      }),
      _player!.stream.position.listen((value) {
        position = value;
        notifyListeners();
      }),
      _player!.stream.duration.listen((value) {
        duration = value;
        notifyListeners();
      }),
      _player!.stream.loop.listen((value) {
        loop = value;
        notifyListeners();
      }),
      _player!.stream.shuffle.listen((value) {
        shuffle = value;
        notifyListeners();
      }),
      _player!.stream.metadata.listen((value) {
        metadata = Map<String, String>.from(value);
        notifyListeners();
      }),
      _player!.stream.coverArt.listen((art) {
        coverBytes = art?.bytes;
        notifyListeners();
      }),
      _player!.stream.playlist.listen((playlist) {
        if (playlist.index != index &&
            playlist.index >= 0 &&
            playlist.index < queue.length) {
          _commitHistory();
          index = playlist.index;
          notifyListeners();
        }
      }),
      _player!.stream.error.listen((error) {
        errorMessage = error.toString();
        notifyListeners();
      }),
    ]);
  }

  Future<void> playTracks(List<TrackItem> tracks, {int startIndex = 0}) async {
    await initialize();
    if (tracks.isEmpty) return;
    _commitHistory();
    queue = List.of(tracks);
    index = startIndex.clamp(0, queue.length - 1);
    coverBytes = null;
    metadata = {};
    errorMessage = null;
    notifyListeners();

    final medias = <Media>[];
    for (final track in queue) {
      final server = await _servers.getServer(track.serverId);
      if (server == null) {
        throw StateError('Servidor no encontrado para ${track.title}');
      }
      final password = await _servers.passwordFor(server.id);
      final uri = await _uriBuilder.build(
        server: server,
        password: password,
        track: track,
      );
      medias.add(
        Media(
          uri.toString(),
          extras: {
            'title': track.title,
            'artist': track.displayArtist,
            'album': track.displayAlbum,
            'trackId': track.id,
          },
        ),
      );
    }

    await _player!.openAll(medias, index: index, play: true);
    notifyListeners();
  }

  Future<void> playPause() async {
    if (_player == null) return;
    if (playing) {
      await _player!.pause();
    } else {
      await _player!.play();
    }
  }

  Future<void> seek(Duration value) async {
    await _player?.seek(value);
  }

  Future<void> next() async {
    _commitHistory();
    await _player?.next(force: true);
  }

  Future<void> previous() async {
    if (position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    _commitHistory();
    await _player?.previous(force: true);
  }

  Future<void> toggleShuffle() async {
    await _player?.setShuffle(!shuffle);
  }

  Future<void> cycleLoop() async {
    final nextLoop = switch (loop) {
      Loop.off => Loop.playlist,
      Loop.playlist => Loop.file,
      Loop.file => Loop.off,
    };
    await _player?.setLoop(nextLoop);
  }

  Future<void> jumpTo(int newIndex) async {
    if (newIndex < 0 || newIndex >= queue.length) return;
    await playTracks(queue, startIndex: newIndex);
  }

  String get displayTitle {
    final track = current;
    return metadata['title'] ??
        metadata['media-title'] ??
        track?.title ??
        'Nada en reproducción';
  }

  String get displayArtist {
    final track = current;
    return metadata['artist'] ?? track?.displayArtist ?? '';
  }

  String get displayAlbum {
    final track = current;
    return metadata['album'] ?? track?.displayAlbum ?? '';
  }

  DateTime? _historyStartedAt;
  Duration _listened = Duration.zero;
  Duration _lastPosition = Duration.zero;

  void _commitHistory() {
    final track = current;
    if (track == null) return;
    if (position > _lastPosition) {
      _listened += position - _lastPosition;
    }
    _lastPosition = Duration.zero;
    final listenedMs = _listened.inMilliseconds;
    _listened = Duration.zero;
    _historyStartedAt = DateTime.now();
    if (listenedMs < 5000) return;
    unawaited(
      _history.record(
        PlaybackEvent(
          serverId: track.serverId,
          trackPath: track.path,
          title: displayTitle,
          artist: displayArtist,
          album: displayAlbum,
          listenedMs: listenedMs,
          playedAt: DateTime.now(),
        ),
      ),
    );
  }

  @override
  void notifyListeners() {
    final track = current;
    if (track != null) {
      _historyStartedAt ??= DateTime.now();
      if (position >= _lastPosition) {
        // accumulate continuously via commit boundaries
      }
      _lastPosition = position;
    }
    super.notifyListeners();
  }

  @override
  void dispose() {
    _commitHistory();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    unawaited(_player?.dispose() ?? Future.value());
    unawaited(_proxy.dispose());
    super.dispose();
  }
}
