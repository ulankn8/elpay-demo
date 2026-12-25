import 'package:local_auth/local_auth.dart';

import 'logger.dart';
import 'platform.dart';

/// Чем закончилась проверка по лицу или отпечатку.
enum DeviceAuthResult {
  ok,

  /// Человек нажал «Отмена» или ввёл код вместо биометрии в системном окне.
  cancelled,

  /// Биометрия есть, но не прошла: чужое лицо, мокрый палец, блокировка.
  failed,

  /// На устройстве нет биометрии или она не настроена.
  unavailable,
}

/// Биометрия устройства. Контракт, а не класс: в тестах и в вебе —
/// [NoDeviceAuth], на телефоне — [LocalDeviceAuth].
abstract class DeviceAuth {
  /// Есть ли на устройстве настроенный Face ID, Touch ID или отпечаток.
  Future<bool> available();

  /// Показать системное окно биометрии с причиной [reason].
  Future<DeviceAuthResult> authenticate(String reason);

  /// На этой платформе биометрии нет вообще (веб, компьютер, тесты).
  static DeviceAuth forPlatform() =>
      runsOnPhone ? LocalDeviceAuth() : const NoDeviceAuth();
}

class NoDeviceAuth implements DeviceAuth {
  const NoDeviceAuth();

  @override
  Future<bool> available() async => false;

  @override
  Future<DeviceAuthResult> authenticate(String reason) async => DeviceAuthResult.unavailable;
}

/// Боевая реализация поверх пакета local_auth.
class LocalDeviceAuth implements DeviceAuth {
  LocalDeviceAuth([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> available() async {
    try {
      return await _auth.canCheckBiometrics && (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (e) {
      Log.w('bio', 'не удалось проверить биометрию: $e');
      return false;
    }
  }

  @override
  Future<DeviceAuthResult> authenticate(String reason) async {
    try {
      // biometricOnly: системный код устройства здесь не заменяет код-пароль
      // ElTolom — его знает любой, кому дали разблокировать телефон.
      final ok = await _auth.authenticate(localizedReason: reason, biometricOnly: true);
      return ok ? DeviceAuthResult.ok : DeviceAuthResult.cancelled;
    } on LocalAuthException catch (e) {
      Log.w('bio', 'биометрия: ${e.code.name}');
      return switch (e.code) {
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable =>
          DeviceAuthResult.unavailable,
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.userRequestedFallback ||
        LocalAuthExceptionCode.timeout =>
          DeviceAuthResult.cancelled,
        _ => DeviceAuthResult.failed,
      };
    } catch (e) {
      Log.w('bio', 'биометрия: $e');
      return DeviceAuthResult.failed;
    }
  }
}
