/// Сервер кабинета в состоянии: вход, подключение ElTolom и платежи из
/// приложения. Без адреса сервера здесь всё пусто,
/// и кабинет работает как чистая демо.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/app_config.dart';
import '../../core/logger.dart';
import '../../core/result.dart';
import '../data/cabinet_api.dart';
import '../data/fixtures.dart' show demoCode;
import '../data/models.dart' show Staff;

/// Адрес сервера из сборки (--dart-define=API_BASE_URL). Пусто — сервера нет.
final apiBaseUrlProvider = Provider<String>((ref) => AppConfig.current.apiBaseUrl);

/// Подменяется в тестах.
final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// null — сервера нет.
final cabinetApiProvider = Provider<CabinetApi?>((ref) {
  final base = ref.watch(apiBaseUrlProvider).trim();
  return base.isEmpty ? null : CabinetApi(baseUrl: base, client: ref.watch(httpClientProvider));
});

/// Вход на сервере. Есть сервер — решает он: не ответил или отказал,
/// значит в кабинет не пускаем.
class ServerSession {
  ServerSession(this.ref);
  final Ref ref;

  /// Запросы строго по очереди: «выйти» и сразу «войти» не должны
  /// обогнать друг друга, иначе запоздалый выход погасит новый вход.
  Future<void> _queue = Future.value();

  /// Все начатые входы и выходы закончились.
  Future<void> get settled => _queue;

  Future<Result<Staff>> signIn(CabinetApi api, String email, String code) => _next(() => api.login(email, code));

  void signOut() {
    if (ref.read(cabinetApiProvider) case final api?) _next(api.logout);
  }

  Future<Result<T>> _next<T>(Future<Result<T>> Function() request) {
    final answer = _queue.then((_) => request());
    _queue = answer.then((r) {
      if (r.failureOrNull case final f?) Log.w('cabinet', 'вход или выход на сервере: $f');
    });
    return answer;
  }
}

final serverSessionProvider = Provider<ServerSession>(ServerSession.new);

/// Как сейчас входят в кабинет. Без сервера вход всегда демонстрационный.
final loginInfoProvider = FutureProvider.autoDispose<Result<LoginInfo>>((ref) async =>
    await ref.watch(cabinetApiProvider)?.loginInfo() ?? const Ok((demoCode: demoCode, codeLength: demoCode.length)));

/// Подключение ElTolom у службы. Ошибка — значение, а не исключение: иначе
/// Riverpod сам повторял бы запрос, а решает человек кнопкой «Повторить».
final eltolomLinkProvider = FutureProvider.autoDispose.family<Result<EltolomLink>, String>((ref, org) async {
  final api = ref.watch(cabinetApiProvider)!;
  await ref.read(serverSessionProvider).settled;
  return api.link(org);
});

/// Последние платежи из приложения.
final appPaymentsProvider = FutureProvider.autoDispose.family<Result<List<AppPayment>>, String>((ref, org) async {
  final api = ref.watch(cabinetApiProvider)!;
  await ref.read(serverSessionProvider).settled;
  return api.payments(org);
});
