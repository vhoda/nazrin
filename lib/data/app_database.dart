import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'aura_player.db');
    return openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await _createCoreTables(db);
        await _createLibraryTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createLibraryTables(db);
        }
      },
    );
  }

  Future<void> _createCoreTables(Database db) async {
    await db.execute('''
      CREATE TABLE servers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        protocol TEXT NOT NULL,
        host TEXT NOT NULL,
        port INTEGER NOT NULL,
        username TEXT NOT NULL,
        share TEXT,
        initial_path TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE playback_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id TEXT NOT NULL,
        track_path TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT,
        album TEXT,
        listened_ms INTEGER NOT NULL,
        played_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_history_played_at
      ON playback_history(played_at DESC)
    ''');
  }

  Future<void> _createLibraryTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS liked_tracks (
        server_id TEXT NOT NULL,
        track_path TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT,
        album TEXT,
        protocol TEXT,
        share TEXT,
        cover_url TEXT,
        liked_at TEXT NOT NULL,
        PRIMARY KEY (server_id, track_path)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_liked_at
      ON liked_tracks(liked_at DESC)
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playlist_tracks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        playlist_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        server_id TEXT NOT NULL,
        track_path TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT,
        album TEXT,
        protocol TEXT,
        share TEXT,
        cover_url TEXT,
        UNIQUE(playlist_id, server_id, track_path)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_playlist_tracks_pos
      ON playlist_tracks(playlist_id, position ASC)
    ''');
  }
}
