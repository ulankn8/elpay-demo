import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logger.dart';
import '../core/push.dart';
import '../data/api/eltolom_api.dart';
import 'providers.dart';

/// Push телефона. Боевая сборка подставляет сюда реализацию на Firebase.
final pushServiceProvider = Provider<PushService>((ref) => const NoPushService());

/// Регистрирует телефон на сервере после входа и снимает регистрацию
/// при выходе: иначе напоминания прежнего пользователя продолжили бы
/// приходить на телефон, отданный другому.
class PushRegistrar {
  PushRegistrar(this._ref);
  final Ref _ref;

  String? _token;

  /// Токен, с которым телефон зарегистрирован сейчас.
  String? get token => _token;

  Future<void> register() async {
    final push = _ref.read(pushServiceProvider);
    if (push.platform.isEmpty) return;
    if (!await push.requestPermission()) {
      Log.i('push', 'уведомления не разрешены');
      return;
    }
    final token = await push.token();
    if (token == null || token == _token) return;
    try {
      await _ref.read(apiProvider).registerDevice(DeviceRegistration(
            token: token,
            platform: push.platform,
            locale: _ref.read(prefsProvider).locale,
          ));
      _token = token;
      Log.i('push', 'телефон зарегистрирован');
    } catch (e) {
      // Не повод мешать входу: попробуем при следующем запуске.
      Log.w('push', 'регистрация не прошла: $e');
    }
  }

  Future<void> unregister() async {
    final token = _token;
    _token = null;
    if (token == null) return;
    try {
      await _ref.read(apiProvider).unregisterDevice(token);
    } catch (e) {
      // Выход не ждёт сеть: сервер снимет токен, когда тот перестанет отвечать.
      Log.w('push', 'снять регистрацию не удалось: $e');
    }
  }
}

final pushRegistrarProvider = Provider<PushRegistrar>(PushRegistrar.new);

/// Слушатель входа: вошли и прошли знакомство — регистрируем телефон.
/// Подключается одной строкой в ElTolomApp, как syncWatcher.
final pushWatcherProvider = Provider<void>((ref) {
  void check() {
    if (ref.read(sessionProvider) != null && ref.read(prefsProvider).onboarded) {
      ref.read(pushRegistrarProvider).register();
    }
  }

  ref.listen(sessionProvider, (_, _) => check());
  check();
});

/// Уведомления, по которым нажали: ElTolomApp ведёт на экран из `link`.
final pushMessagesProvider = StreamProvider<PushMessage>((ref) => ref.watch(pushServiceProvider).messages);
