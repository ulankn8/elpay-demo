import 'dart:async';
import 'dart:convert';

import 'package:eltolom/core/app_config.dart';
import 'package:eltolom/core/clock.dart';
import 'package:eltolom/data/api/api_client.dart';
import 'package:eltolom/data/server_payments_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Сервер оплаты в памяти, по разделу «Для приложения» из server/README.md.
///
/// Подменяется он, а не репозиторий: так тесты состояния и экранов проходят
/// через настоящий HTTP-клиент с его повторами, кодами и ключами.
class PayServer {
  PayServer(this.clock);

  final Clock clock;

  /// Службы, подключившие приём оплаты.
  final ready = {'p-water', 'p-power', 'p-trash'};

  /// Платежи по ключу попытки — как их держит сервер.
  final orders = <String, Map<String, dynamic>>{};

  /// Сколько служба начислила по лицевому счёту; 0 — начислений нет.
  /// Счёта здесь нет — сумму не проверяем.
  final due = <String, double>{};

  /// За какие месяцы начислено по счёту, старые сначала. Месяц — один платёж
  /// на всех. Счёта здесь нет — месяцев сервер не знает.
  final months = <String, List<String>>{};

  /// По этому счёту служба поменяла сумму, а кто-то ещё платит по старой.
  final oldAmount = <String>{};

  final requests = <http.Request>[];

  /// Связи нет: запрос до сервера не доходит.
  bool offline = false;

  /// Сколько следующих ответов потеряется по дороге: платёж уже создан,
  /// а приложение об этом не узнает.
  int loseAnswers = 0;

  /// Ответы на вопросы о платеже идут долго: сервер уже ответил, а мы ещё не знаем.
  Completer<void>? slowLooks;

  /// Просьбы создать платёж, которые ждут в пути: код — чем ответить отказом,
  /// null — принять. По одному на запрос.
  final heldPays = <Completer<int?>>[];

  /// Каким сервер создаёт платёж.
  bool test = false;
  String status = 'waiting';
  List<Map<String, String>> banks = const [
    {'id': 'mbank', 'title': 'MBank', 'url': 'https://mbank.example/pay/1'},
    {'id': 'odengi', 'title': 'О!Деньги', 'url': 'https://odengi.example/pay/1'},
  ];

  /// Ответить на любой запрос этим кодом.
  int? refuseWith;

  late final repo = ServerPaymentsRepository(ApiClient(
    config: const AppConfig(
      apiBaseUrl: 'https://test.eltolom.local/api',
      useMockData: true,
      paymentsEnabled: true,
      realAuthEnabled: false,
      requestTimeout: Duration(seconds: 5),
      verboseLogs: false,
    ),
    client: MockClient(_answer),
  ));

  List<http.Request> get created => [
        for (final r in requests)
          if (r.method == 'POST') r,
      ];

  int asked(String key) => requests.where((r) => r.method == 'GET' && r.url.path.endsWith('/payments/$key')).length;

  /// По тому же счёту уже платят или заплатили с другого телефона: сервер
  /// отдаст этот платёж вместо нового.
  void elsewhere(String account, String status) {
    orders['other-phone'] = _order('other-phone', {'providerId': 'p-water', 'account': account, 'amount': '205.00'});
    turn('other-phone', status);
  }

  /// Банк ответил: платёж перешёл в другое состояние.
  void turn(String key, String status) {
    for (final o in orders.values.where((o) => o['receiptNo'] == orders[key]!['receiptNo'])) {
      o['status'] = status;
      if (status == 'paid') o['paidAt'] = _utc(clock());
    }
  }

  Future<http.Response> _answer(http.Request request) async {
    if (offline) throw http.ClientException('Failed host lookup');
    requests.add(request);
    if (request.method == 'POST' && heldPays.isNotEmpty) {
      final code = await heldPays.removeAt(0).future;
      if (code != null) return _json({'field': '', 'message': 'отказ'}, code);
    }
    final response = _handle(request);
    if (request.method == 'GET') await slowLooks?.future;
    if (loseAnswers > 0) {
      loseAnswers--;
      throw http.ClientException('Connection closed');
    }
    return response;
  }

  http.Response _handle(http.Request request) {
    if (refuseWith case final code?) return _json({'field': '', 'message': 'отказ'}, code);
    final path = request.url.path.replaceFirst('/api', '');
    if (path == '/pay/services') {
      return _json({
        'items': [
          for (final id in const ['p-water', 'p-power', 'p-trash', 'p-kid'])
            {'providerId': id, 'title': id, 'ready': ready.contains(id)},
        ],
      });
    }
    if (request.method == 'GET') {
      final order = orders[Uri.decodeComponent(path.split('/').last)];
      return order == null ? _json({'field': 'id', 'message': 'Такого платежа нет'}, 404) : _json(order);
    }
    final key = request.headers['Idempotency-Key']!;
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    if (!ready.contains(body['providerId'])) {
      return _json({'field': 'providerId', 'message': 'приём оплаты ещё не подключён'}, 409);
    }
    if (orders['other-phone'] case final shared? when shared['account'] == body['account']) {
      return _json(orders[key] = {...shared, 'id': key});
    }
    final sum = due[body['account']];
    if (sum == 0) return _json({'field': 'account', 'message': 'начислений по этому счёту нет'}, 409);
    if (sum != null && sum != double.parse(body['amount'] as String)) {
      return _json({'field': 'amount', 'message': 'К оплате $sum сом', 'value': sum}, 409);
    }
    if (oldAmount.contains(body['account'])) return _json({'field': 'started', 'message': 'уже оплачивают'}, 409);
    if (months[body['account']] case final all? when !orders.containsKey(key)) {
      Iterable<Map<String, dynamic>> of(String month, List<String> statuses) => orders.values.where((o) =>
          o['account'] == body['account'] && o['period'] == month && statuses.contains(o['status']));
      if (body['period'] == '') {
        body['period'] = all.firstWhere((m) => of(m, const ['paid', 'check']).isEmpty, orElse: () => all.last);
      }
      if (of(body['period'] as String, const ['paid', 'check', 'waiting']).firstOrNull case final shared?) {
        return _json(orders[key] = {...shared, 'id': key});
      }
    }
    return _json(orders.putIfAbsent(key, () => _order(key, body)));
  }

  Map<String, dynamic> _order(String key, Map<String, dynamic> body) {
    final now = clock();
    return {
      'id': key,
      'status': status,
      'providerId': body['providerId'],
      'account': body['account'],
      'title': 'Ошводоканал',
      'amount': double.parse(body['amount'] as String),
      'receiptNo': '260310-00000${orders.length + 1}',
      'period': body['period'] ?? '',
      'test': test,
      'checkoutUrl': 'https://pay.example/$key',
      'qrData': null,
      'banks': banks,
      'createdAt': _utc(now),
      'expiresAt': _utc(now.add(const Duration(minutes: 30))),
      'paidAt': null,
    };
  }

  static String _utc(DateTime t) => '${t.toUtc().toIso8601String().split('.').first}Z';

  static http.Response _json(Object body, [int code = 200]) =>
      http.Response(jsonEncode(body), code, headers: const {'content-type': 'application/json; charset=utf-8'});
}
