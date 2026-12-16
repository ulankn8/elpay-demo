import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Тонкая обёртка над SharedPreferences: всё, что переживает перезапуск.
class AppPrefs {
  AppPrefs(this._p);
  final SharedPreferences _p;

  static Future<AppPrefs> open() async => AppPrefs(await SharedPreferences.getInstance());

  static const _kSession = 'session';
  static const _kLocale = 'locale';
  static const _kTheme = 'theme';
  static const _kLegacyPin = 'pin';
  static const _kPinHash = 'pin_hash';
  static const _kPinSalt = 'pin_salt';
  static const _kPinFails = 'pin_fails';
  static const _kBio = 'bio';
  static const _kOnboarded = 'onboarded';

  String? get sessionJson => _p.getString(_kSession);
  Future<void> setSession(String? v) async =>
      v == null ? _p.remove(_kSession) : _p.setString(_kSession, v);

  String get locale => _p.getString(_kLocale) ?? 'ru';
  Future<void> setLocale(String v) => _p.setString(_kLocale, v);

  String get themeMode => _p.getString(_kTheme) ?? 'system';
  Future<void> setThemeMode(String v) => _p.setString(_kTheme, v);

  /// Код-пароль хранится только солёным хэшем: открытый PIN в настройках
  /// читается с любого рутованного телефона и из резервной копии.
  bool get hasPin => _p.getString(_kPinHash) != null || _p.getString(_kLegacyPin) != null;

  Future<void> setPin(String? v) async {
    await _p.remove(_kLegacyPin);
    await _p.remove(_kPinFails);
    if (v == null) {
      await _p.remove(_kPinHash);
      await _p.remove(_kPinSalt);
      return;
    }
    final rnd = Random.secure();
    final salt = base64Url.encode([for (var i = 0; i < 16; i++) rnd.nextInt(256)]);
    await _p.setString(_kPinSalt, salt);
    await _p.setString(_kPinHash, _hash(salt, v));
  }

  /// Проверка введённого кода. PIN, сохранённый прежней версией открытым
  /// текстом, при первой удачной проверке переписывается хэшем.
  Future<bool> checkPin(String v) async {
    final legacy = _p.getString(_kLegacyPin);
    if (legacy != null) {
      if (legacy != v) return false;
      await setPin(v);
      return true;
    }
    final salt = _p.getString(_kPinSalt), hash = _p.getString(_kPinHash);
    if (salt == null || hash == null) return false;
    return _hash(salt, v) == hash;
  }

  /// Неудачные попытки подряд — переживают перезапуск, иначе перебор
  /// обходится закрытием приложения.
  int get pinFails => _p.getInt(_kPinFails) ?? 0;
  Future<void> setPinFails(int v) => v == 0 ? _p.remove(_kPinFails) : _p.setInt(_kPinFails, v);

  static String _hash(String salt, String pin) {
    // 10 000 раундов: четыре цифры перебираются быстро в любом случае,
    // но не за миллисекунды из украденной копии настроек.
    List<int> d = utf8.encode('$salt:$pin');
    for (var i = 0; i < 10000; i++) {
      d = sha256.convert(d).bytes;
    }
    return base64Url.encode(d);
  }

  bool get biometrics => _p.getBool(_kBio) ?? true;
  Future<void> setBiometrics(bool v) => _p.setBool(_kBio, v);

  bool get onboarded => _p.getBool(_kOnboarded) ?? false;
  Future<void> setOnboarded(bool v) => _p.setBool(_kOnboarded, v);
}
