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

  /// Банк ответил: платёж перешёл в другое состояние.
  void turn(String key, String status) {
    orders[key]!['status'] = status;
    if (status == 'paid') orders[key]!['paidAt'] = _utc(clock());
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
    final now = clock();
    return _json(orders.putIfAbsent(
      key,
      () => {
        'id': key,
        'status': status,
        'providerId': body['providerId'],
        'account': body['account'],
        'title': 'Ошводоканал',
        'amount': double.parse(body['amount'] as String),
        'receiptNo': '260310-00000${orders.length + 1}',
        'test': test,
        'checkoutUrl': 'https://pay.example/$key',
        'qrData': null,
        'banks': banks,
        'createdAt': _utc(now),
        'expiresAt': _utc(now.add(const Duration(minutes: 30))),
        'paidAt': null,
      },
    ));
  }

  static String _utc(DateTime t) => '${t.toUtc().toIso8601String().split('.').first}Z';

  static http.Response _json(Object body, [int code = 200]) =>
      http.Response(jsonEncode(body), code, headers: const {'content-type': 'application/json; charset=utf-8'});
}
