import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/playlist.dart';
import '../models/saved_track.dart';
import '../models/track_item.dart';
import 'app_database.dart';

class LibraryStore {
  LibraryStore({AppDatabase? database})
      : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;
  final _uuid = const Uuid();

  static const int maxPlaylistName = 80;

  Future<List<SavedTrack>> listLiked() async {
    final db = await _database.database;
    final rows = await db.query(
      'liked_tracks',
      orderBy: 'liked_at DESC',
    );
    return [
      for (final row in rows)
        SavedTrack.fromMap(
          row,
          savedAt: DateTime.tryParse(row['liked_at'] as String? ?? ''),
        ),
    ];
  }

  Future<Set<String>> likedKeys() async {
    final db = await _database.database;
    final rows = await db.query(
      'liked_tracks',
      columns: ['server_id', 'track_path'],
    );
    return {
      for (final row in rows)
        '${row['server_id']}|${row['track_path']}',
    };
  }

  Future<bool> isLiked(String serverId, String path) async {
    final db = await _database.database;
    final rows = await db.query(
      'liked_tracks',
      columns: ['server_id'],
      where: 'server_id = ? AND track_path = ?',
      whereArgs: [serverId, path],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Returns `true` when the track is liked after the toggle.
  Future<bool> toggleLike(TrackItem track) async {
    final db = await _database.database;
    final liked = await isLiked(track.serverId, track.path);
    if (liked) {
      await db.delete(
        'liked_tracks',
        where: 'server_id = ? AND track_path = ?',
        whereArgs: [track.serverId, track.path],
      );
      return false;
    }
    final saved = SavedTrack.fromTrack(track);
    await db.insert(
      'liked_tracks',
      {
        ...saved.toMap(),
        'liked_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return true;
  }

  Future<List<PlaylistInfo>> listPlaylists() async {
    final db = await _database.database;
    final rows = await db.rawQuery('''
      SELECT p.id, p.name, p.created_at, p.updated_at,
             COUNT(t.id) AS track_count
      FROM playlists p
      LEFT JOIN playlist_tracks t ON t.playlist_id = p.id
      GROUP BY p.id
      ORDER BY p.updated_at DESC
    ''');
    return rows.map(PlaylistInfo.fromMap).toList();
  }

  Future<PlaylistInfo?> getPlaylist(String id) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '''
      SELECT p.id, p.name, p.created_at, p.updated_at,
             COUNT(t.id) AS track_count
      FROM playlists p
      LEFT JOIN playlist_tracks t ON t.playlist_id = p.id
      WHERE p.id = ?
      GROUP BY p.id
      ''',
      [id],
    );
    if (rows.isEmpty) return null;
    return PlaylistInfo.fromMap(rows.first);
  }

  Future<PlaylistInfo> createPlaylist(String name) async {
    final trimmed = _normalizeName(name);
    final db = await _database.database;
    final now = DateTime.now().toIso8601String();
    final id = _uuid.v4();
    await db.insert('playlists', {
      'id': id,
      'name': trimmed,
      'created_at': now,
      'updated_at': now,
    });
    return PlaylistInfo(
      id: id,
      name: trimmed,
      createdAt: DateTime.parse(now),
      updatedAt: DateTime.parse(now),
    );
  }

  Future<void> renamePlaylist(String id, String name) async {
    final trimmed = _normalizeName(name);
    final db = await _database.database;
    await db.update(
      'playlists',
      {
        'name': trimmed,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deletePlaylist(String id) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete(
        'playlist_tracks',
        where: 'playlist_id = ?',
        whereArgs: [id],
      );
      await txn.delete('playlists', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<SavedTrack>> playlistTracks(String playlistId) async {
    final db = await _database.database;
    final rows = await db.query(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
      orderBy: 'position ASC, id ASC',
    );
    return rows.map(SavedTrack.fromMap).toList();
  }

  /// Returns `false` when the track was already in the playlist.
  Future<bool> addToPlaylist(String playlistId, TrackItem track) async {
    final db = await _database.database;
    final existing = await db.query(
      'playlist_tracks',
      columns: ['id'],
      where: 'playlist_id = ? AND server_id = ? AND track_path = ?',
      whereArgs: [playlistId, track.serverId, track.path],
      limit: 1,
    );
    if (existing.isNotEmpty) return false;

    final maxRows = await db.rawQuery(
      'SELECT MAX(position) AS max_pos FROM playlist_tracks WHERE playlist_id = ?',
      [playlistId],
    );
    final nextPos = ((maxRows.first['max_pos'] as int?) ?? -1) + 1;
    final saved = SavedTrack.fromTrack(track);
    await db.insert('playlist_tracks', {
      'playlist_id': playlistId,
      'position': nextPos,
      ...saved.toMap(),
    });
    await db.update(
      'playlists',
      {'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
    return true;
  }

  Future<void> removeFromPlaylist(
    String playlistId,
    String serverId,
    String path,
  ) async {
    final db = await _database.database;
    await db.delete(
      'playlist_tracks',
      where: 'playlist_id = ? AND server_id = ? AND track_path = ?',
      whereArgs: [playlistId, serverId, path],
    );
    await db.update(
      'playlists',
      {'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  String _normalizeName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('empty playlist name');
    }
    if (trimmed.length > maxPlaylistName) {
      return trimmed.substring(0, maxPlaylistName);
    }
    return trimmed;
  }
}
