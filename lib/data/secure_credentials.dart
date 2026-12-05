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

  static const _deviceKey = 'nazrin_device_id';

  /// Stable device id for scrobble / listening API.
  Future<String> deviceId() async {
    final existing = await _storage.read(key: _deviceKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final id =
        'nazrin-${DateTime.now().millisecondsSinceEpoch}-${_randSuffix()}';
    await _storage.write(key: _deviceKey, value: id);
    return id;
  }

  String _randSuffix() {
    final n = DateTime.now().microsecondsSinceEpoch % 1000000;
    return n.toString().padLeft(6, '0');
  }
}
