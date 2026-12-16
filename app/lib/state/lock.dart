import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/device_auth.dart';
import '../core/logger.dart';
import 'providers.dart';

/// Биометрия устройства. В тестах подменяется на заглушку с нужным ответом.
final deviceAuthProvider = Provider<DeviceAuth>((ref) => DeviceAuth.forPlatform());

/// Результат ввода кода-пароля.
enum PinCheck { ok, wrong, signedOut }

/// Заблокировано ли приложение кодом-паролем.
///
/// Замок встаёт при запуске и после [relockAfter] в фоне, если у
/// вошедшего пользователя включён код-пароль. Свежий вход по SMS замок
/// не показывает: человек только что подтвердил номер.
class LockNotifier extends Notifier<bool> {
  static const maxFails = 5;
  static const relockAfter = Duration(minutes: 1);

  DateTime? _pausedAt;

  @override
  bool build() {
    ref.listen(sessionProvider, (prev, next) {
      if (next == null) state = false;
    });
    return ref.read(sessionProvider) != null && ref.read(prefsProvider).hasPin;
  }

  bool get _armed => ref.read(sessionProvider) != null && ref.read(prefsProvider).hasPin;

  int get attemptsLeft => maxFails - ref.read(prefsProvider).pinFails;

  /// Приложение ушло в фон.
  void paused() => _pausedAt = ref.read(clockProvider)();

  /// Приложение вернулось: дольше минуты в фоне — снова спрашиваем код.
  void resumed() {
    final at = _pausedAt;
    _pausedAt = null;
    if (at == null || !_armed) return;
    if (ref.read(clockProvider)().difference(at) >= relockAfter) state = true;
  }

  /// Проверка кода — и для замка, и для подтверждения платежа: счётчик
  /// неудач общий, иначе перебор шёл бы через шторку оплаты.
  Future<PinCheck> checkPin(String pin) async {
    final prefs = ref.read(prefsProvider);
    if (await prefs.checkPin(pin)) {
      await prefs.setPinFails(0);
      state = false;
      return PinCheck.ok;
    }
    final fails = prefs.pinFails + 1;
    await prefs.setPinFails(fails);
    if (fails >= maxFails) {
      Log.w('lock', 'код введён неверно $fails раз — выходим');
      await signOutEverywhere(ref);
      return PinCheck.signedOut;
    }
    return PinCheck.wrong;
  }

  /// Можно ли сейчас предложить Face ID или отпечаток.
  Future<bool> biometricsReady() async {
    final sec = ref.read(securityProvider);
    if (!sec.pinOn || !sec.biometrics) return false;
    return ref.read(deviceAuthProvider).available();
  }

  Future<DeviceAuthResult> unlockWithBiometrics(String reason) async {
    final r = await ref.read(deviceAuthProvider).authenticate(reason);
    if (r == DeviceAuthResult.ok) {
      await ref.read(prefsProvider).setPinFails(0);
      state = false;
    }
    return r;
  }

  /// «Забыли код?»: код сбрасывается вместе с сессией, вход — заново.
  Future<void> forgot() => signOutEverywhere(ref);
}

final lockProvider = NotifierProvider<LockNotifier, bool>(LockNotifier.new);
