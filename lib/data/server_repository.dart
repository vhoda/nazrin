import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/server_config.dart';
import 'app_database.dart';
import 'secure_credentials.dart';

class ServerRepository {
  ServerRepository({
    AppDatabase? database,
    SecureCredentials? credentials,
  })  : _database = database ?? AppDatabase.instance,
        _credentials = credentials ?? SecureCredentials();

  final AppDatabase _database;
  final SecureCredentials _credentials;
  final _uuid = const Uuid();

  Future<List<ServerConfig>> listServers() async {
    final db = await _database.database;
    final rows = await db.query('servers', orderBy: 'created_at DESC');
    return rows.map(ServerConfig.fromMap).toList();
  }

  Future<ServerConfig?> getServer(String id) async {
    final db = await _database.database;
    final rows = await db.query('servers', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return ServerConfig.fromMap(rows.first);
  }

  Future<ServerConfig> saveServer({
    ServerConfig? existing,
    required String name,
    required ServerProtocol protocol,
    required String host,
    required int port,
    required String username,
    required String password,
    String? share,
    String initialPath = '',
  }) async {
    final db = await _database.database;
    final config = ServerConfig(
      id: existing?.id ?? _uuid.v4(),
      name: name.trim(),
      protocol: protocol,
      host: host.trim(),
      port: port,
      username: username.trim(),
      share: share?.trim().isEmpty == true ? null : share?.trim(),
      initialPath: initialPath.trim(),
      createdAt: existing?.createdAt ?? DateTime.now(),
    );

    await db.insert(
      'servers',
      config.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _credentials.savePassword(config.id, password);
    return config;
  }

  Future<void> deleteServer(String id) async {
    final db = await _database.database;
    await db.delete('servers', where: 'id = ?', whereArgs: [id]);
    await _credentials.deletePassword(id);
  }

  Future<String> passwordFor(String serverId) async {
    return await _credentials.readPassword(serverId) ?? '';
  }
}
