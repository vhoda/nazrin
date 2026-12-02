import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureCredentials {
  SecureCredentials({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _key(String serverId) => 'server_password_$serverId';

  Future<void> savePassword(String serverId, String password) {
    return _storage.write(key: _key(serverId), value: password);
  }

  Future<String?> readPassword(String serverId) {
    return _storage.read(key: _key(serverId));
  }

  Future<void> deletePassword(String serverId) {
    return _storage.delete(key: _key(serverId));
  }
}
