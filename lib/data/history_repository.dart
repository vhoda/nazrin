import '../models/playback_event.dart';
import 'app_database.dart';

class HistoryRepository {
  HistoryRepository({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<void> record(PlaybackEvent event) async {
    final db = await _database.database;
    await db.insert('playback_history', event.toMap()..remove('id'));
  }

  Future<List<PlaybackEvent>> recent({int limit = 40}) async {
    final db = await _database.database;
    final rows = await db.query(
      'playback_history',
      orderBy: 'played_at DESC',
      limit: limit,
    );
    return rows.map(PlaybackEvent.fromMap).toList();
  }

  Future<void> clear() async {
    final db = await _database.database;
    await db.delete('playback_history');
  }

  Future<List<PlaybackEvent>> continueListening({int limit = 12}) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT h.*
      FROM playback_history h
      INNER JOIN (
        SELECT track_path, server_id, MAX(played_at) AS max_played
        FROM playback_history
        GROUP BY server_id, track_path
      ) latest
        ON latest.track_path = h.track_path
       AND latest.server_id = h.server_id
       AND latest.max_played = h.played_at
      ORDER BY h.played_at DESC
      LIMIT ?
    ''',
      [limit],
    );
    return rows.map(PlaybackEvent.fromMap).toList();
  }
}
