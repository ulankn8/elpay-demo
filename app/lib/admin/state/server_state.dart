/// Сервер кабинета в состоянии: вход вслед за демо-входом, подключение
/// ElTolom и платежи из приложения. Без адреса сервера здесь всё пусто,
/// и кабинет работает как чистая демо.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/app_config.dart';
import '../../core/failure.dart';
import '../../core/logger.dart';
import '../../core/result.dart';
import '../data/cabinet_api.dart';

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

/// Вход на сервер идёт следом за входом в кабинет и никого не задерживает:
/// не ответил — кабинет всё равно открыт, а страница «Приём оплаты»
/// предложит войти ещё раз.
class ServerSession {
  ServerSession(this.ref);
  final Ref ref;

  /// Запросы строго по очереди: «выйти» и сразу «войти» не должны
  /// обогнать друг друга, иначе запоздалый выход погасит новый вход.
  Future<void> _queue = Future.value();

  /// Все начатые входы и выходы закончились.
  Future<void> get settled => _queue;

  /// Чем сервер объяснил отказ во входе; пусто — отказа не было.
  String refusal = '';

  void signIn(String email, String code) => _next((api) => api.login(email, code));
  void signOut() => _next((api) => api.logout());

  void _next(Future<Result<void>> Function(CabinetApi api) request) {
    final api = ref.read(cabinetApiProvider);
    if (api == null) return;
    _queue = _queue.then((_) async {
      final f = (await request(api)).failureOrNull;
      refusal = f?.kind == FailureKind.validation ? f!.message : '';
      if (f != null) Log.w('cabinet', 'вход или выход на сервере: $f');
    });
  }
}

final serverSessionProvider = Provider<ServerSession>(ServerSession.new);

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
