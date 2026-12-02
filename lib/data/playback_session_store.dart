import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/track_item.dart';

class PlaybackSession {
  const PlaybackSession({
    required this.queue,
    required this.index,
    required this.positionMs,
    required this.wasPlaying,
  });

  final List<TrackItem> queue;
  final int index;
  final int positionMs;
  final bool wasPlaying;

  Map<String, Object?> toJson() => {
        'queue': queue.map((t) => t.toJson()).toList(),
        'index': index,
        'positionMs': positionMs,
        'wasPlaying': wasPlaying,
      };

  factory PlaybackSession.fromJson(Map<String, Object?> json) {
    final rawQueue = json['queue'];
    final queue = <TrackItem>[];
    if (rawQueue is List) {
      for (final item in rawQueue) {
        if (item is Map) {
          queue.add(TrackItem.fromJson(Map<String, Object?>.from(item)));
        }
      }
    }
    return PlaybackSession(
      queue: queue,
      index: json['index'] as int? ?? 0,
      positionMs: json['positionMs'] as int? ?? 0,
      wasPlaying: json['wasPlaying'] as bool? ?? false,
    );
  }
}

class PlaybackSessionStore {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'nazrin_session.json'));
  }

  Future<void> save(PlaybackSession session) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(session.toJson()), flush: true);
  }

  Future<PlaybackSession?> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return null;
      final session = PlaybackSession.fromJson(Map<String, Object?>.from(raw));
      if (session.queue.isEmpty) return null;
      return session;
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    try {
      final file = await _file();
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
