import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'logger.dart';

/// Токен входа — в защищённом хранилище телефона (Keychain, Keystore).
/// В SharedPreferences ему нельзя: они читаются из резервной копии.
class TokenStore {
  const TokenStore([this._box = const FlutterSecureStorage()]);

  final FlutterSecureStorage _box;
  static const _key = 'login_token';

  /// Хранилище не прочиталось (так бывает после переноса на другой телефон) —
  /// это «не вошли», а не падение приложения.
  Future<String?> read() async {
    try {
      return await _box.read(key: _key);
    } catch (e) {
      Log.w('auth', 'токен не прочитать: $e');
      return null;
    }
  }

  Future<void> write(String token) => _box.write(key: _key, value: token);

  Future<void> clear() async {
    try {
      await _box.delete(key: _key);
    } catch (e) {
      Log.w('auth', 'токен не удалить: $e');
    }
  }
}
