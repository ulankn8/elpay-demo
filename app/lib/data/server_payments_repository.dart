import '../core/failure.dart';
import '../core/ids.dart';
import '../core/result.dart';
import 'api/api_client.dart';
import 'models.dart';
import 'payments_repository.dart';

/// Настоящая оплата через сервер приложения. Контракт — `server/README.md`,
/// раздел «Для приложения».
///
/// Денег здесь нет: сервер создаёт платёж в пользу службы и отдаёт ссылки
/// банков и QR, а платит человек в приложении своего банка. Исход узнают
/// по ключу попытки — [status].
class ServerPaymentsRepository extends PaymentsRepository {
  ServerPaymentsRepository(this._client);

  final ApiClient _client;

  @override
  bool get isStub => false;

  /// Кошелька и карт у сервера нет, а без получателя платёж не создать.
  @override
  Future<Result<PayResult>> charge({
    required List<Bill> bills,
    required String methodId,
    required IdempotencyKey key,
    double? partialAmount,
  }) async =>
      const Fail(AppFailure.validation('платёж через сервер создаётся на службу: payTo'));

  /// `POST /payments`
  @override
  Future<Result<PayResult>> payTo(
    PayRecipient to, {
    required double amount,
    required IdempotencyKey key,
  }) async {
    final result = await guard(() async => _result(await _client.postJson(
          '/payments',
          headers: {ApiClient.idempotencyHeader: key.value},
          body: {
            'providerId': to.providerId,
            'account': to.account,
            // Строкой с копейками: double в JSON превратил бы 564.44
            // в то, что решит округление.
            'amount': amount.toStringAsFixed(2),
            'title': to.title,
            'period': to.period,
          },
        )));
    // 409 — служба не подключила приём оплаты, 404 — сервер о ней не знает.
    // Для человека это одно и то же: здесь ей не заплатить. Остальное экран
    // объясняет сам: другая сумма, счёт без начислений, старая сумма в работе.
    if (result case Fail(:final failure)
        when failure.code == '409' && !const ['amount', 'account', 'started'].contains(failure.field)) {
      return const Fail(AppFailure.notFound('служба не принимает оплату'));
    }
    return result;
  }

  /// `GET /payments/{ключ}`
  @override
  Future<Result<PayResult>> status(IdempotencyKey key) =>
      guard(() async => _result(await _client.getJson('/payments/${Uri.encodeComponent(key.value)}')));

  /// `GET /pay/services`
  @override
  Future<Result<Set<String>>> readyServices() => guard(() async => {
        for (final s in await _client.getList('/pay/services'))
          if (s case {'providerId': final String id, 'ready': true}) id,
      });

  static PayResult _result(Map<String, dynamic> json) => PayResult.of(PayOrder.fromJson(json));
}
