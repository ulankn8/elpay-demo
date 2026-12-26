import 'dart:convert';

import 'package:eltolom/core/app_config.dart';
import 'package:eltolom/core/failure.dart';
import 'package:eltolom/core/ids.dart';
import 'package:eltolom/core/logger.dart';
import 'package:eltolom/data/models.dart';
import 'package:eltolom/data/payments_repository.dart';
import 'package:eltolom/data/server_payments_repository.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/env.dart';
import 'support/fixtures.dart';
import 'support/pay_server.dart';

/// Оплата через сервер: что уходит, как понимается ответ и что второй платёж
/// от повтора не появляется.
void main() {
  Log.enabled = false;

  const water = PayRecipient(
    providerId: 'p-water',
    account: '31-00562',
    title: 'Холодная вода',
    period: 'сентябрь 2026',
  );
  const key = IdempotencyKey.raw('payments.pay-1');

  late PayServer server;
  setUp(() => server = PayServer(() => testNow));

  test('платёж создаётся на службу и лицевой счёт, ответ разбирается целиком', () async {
    final result = (await server.repo.payTo(water, amount: 205, key: key)).valueOrNull!;

    final request = server.created.single;
    expect(request.url.toString(), 'https://test.eltolom.local/api/payments');
    expect(request.headers['Idempotency-Key'], 'payments.pay-1');
    expect(jsonDecode(request.body), {
      'providerId': 'p-water',
      'account': '31-00562',
      // Копейки — строкой: так их не портит двоичная дробь.
      'amount': '205.00',
      'title': 'Холодная вода',
      'period': 'сентябрь 2026',
    });

    // Деньги ещё не пришли: это не успех, и номера квитанции нет.
    expect(result.status, PayStatus.pending);
    expect(result.ok, isFalse);
    expect(result.receiptNo, isNull);

    final order = result.order!;
    expect(order.status, OrderStatus.waiting);
    expect(order.title, 'Ошводоканал');
    expect(order.amount, 205);
    expect(order.checkoutUrl, 'https://pay.example/payments.pay-1');
    expect(order.qrData, isNull);
    expect(order.banks.map((b) => '${b.id} ${b.title} ${b.url}').first, 'mbank MBank https://mbank.example/pay/1');
    expect(order.expiresAt!.isUtc, isTrue);
    expect(order.expiresAt!.toLocal(), testNow.add(const Duration(minutes: 30)));
    expect(order.paidAt, isNull);
  });

  test('повтор с тем же ключом — тот же платёж', () async {
    final first = await server.repo.payTo(water, amount: 205, key: key);
    final second = await server.repo.payTo(water, amount: 205, key: key);

    expect(server.orders, hasLength(1));
    expect(second.valueOrNull!.order!.receiptNo, first.valueOrNull!.order!.receiptNo);
  });

  test('ответ потерялся — клиент повторяет с тем же ключом, платёж один', () async {
    server.loseAnswers = 1;
    final result = await server.repo.payTo(water, amount: 205, key: key);

    expect(result.isOk, isTrue);
    expect(server.created, hasLength(2));
    expect(server.orders, hasLength(1));
  });

  test('409 и 404 — служба не принимает оплату, 429 — слишком часто', () async {
    server.ready.clear();
    final notReady = await server.repo.payTo(water, amount: 205, key: key);
    expect(notReady.failureOrNull!.kind, FailureKind.notFound);

    server.refuseWith = 404;
    final unknown = await server.repo.payTo(water, amount: 205, key: key);
    expect(unknown.failureOrNull!.kind, FailureKind.notFound);

    server.refuseWith = 429;
    final often = await server.repo.payTo(water, amount: 205, key: key);
    expect(often.failureOrNull!.code, '429');
    expect(server.orders, isEmpty);
  });

  test('другая сумма и счёт без начислений — не «служба не принимает оплату»', () async {
    server.due['31-00562'] = 230.5;
    final other = (await server.repo.payTo(water, amount: 205, key: key)).failureOrNull!;
    expect((other.kind, other.field, other.value), (FailureKind.validation, 'amount', 230.5));

    server.due['31-00562'] = 0;
    final none = (await server.repo.payTo(water, amount: 205, key: key)).failureOrNull!;
    expect((none.kind, none.field, none.value), (FailureKind.validation, 'account', null));

    server.due.clear();
    server.oldAmount.add('31-00562');
    final busy = (await server.repo.payTo(water, amount: 205, key: key)).failureOrNull!;
    expect((busy.kind, busy.field), (FailureKind.validation, 'started'));
    expect(server.orders, isEmpty);
  });

  test('каждое состояние платежа', () async {
    await server.repo.payTo(water, amount: 205, key: key);
    const expected = {
      'creating': (PayStatus.pending, OrderStatus.creating),
      'waiting': (PayStatus.pending, OrderStatus.waiting),
      'paid': (PayStatus.success, OrderStatus.paid),
      // Деньги пришли, но оплатой это станет только после проверки службой.
      'check': (PayStatus.pending, OrderStatus.check),
      'expired': (PayStatus.declined, OrderStatus.expired),
      'failed': (PayStatus.declined, OrderStatus.failed),
      'refunded': (PayStatus.declined, OrderStatus.refunded),
      // Сервер новее приложения: ждём, а не объявляем неудачу.
      'refunding': (PayStatus.pending, OrderStatus.waiting),
    };
    for (final MapEntry(key: raw, value: (pay, order)) in expected.entries) {
      server.turn(key.value, raw);
      final result = (await server.repo.status(key)).valueOrNull!;
      expect((result.status, result.order!.status), (pay, order), reason: raw);
      expect(result.receiptNo, raw == 'paid' ? '260310-000001' : null, reason: raw);
    }
  });

  test('обрыв связи и незнакомый ключ — разные ответы', () async {
    final unknown = await server.repo.status(key);
    expect(unknown.failureOrNull!.kind, FailureKind.notFound);

    server.offline = true;
    final lost = await server.repo.status(key);
    expect(lost.failureOrNull!.isRetryable, isTrue);
  });

  test('подключённые службы: только ready=true', () async {
    server.ready
      ..clear()
      ..add('p-water');
    expect((await server.repo.readyServices()).valueOrNull, {'p-water'});
  });

  test('без получателя через сервер не заплатить', () async {
    final result = await server.repo.charge(bills: [charge(id: 'b1')], methodId: 'visa', key: key);
    expect(result.isFail, isTrue);
    expect(server.requests, isEmpty);
  });

  test('сборка выбирает оплату: без флага — заглушка, с флагом — сервер', () {
    PaymentsRepository repoFor({required bool payments}) {
      final c = ProviderContainer(overrides: [
        configProvider.overrideWithValue(AppConfig(
          apiBaseUrl: 'https://test.eltolom.local/api',
          useMockData: true,
          paymentsEnabled: payments,
          realAuthEnabled: false,
          requestTimeout: const Duration(seconds: 1),
          verboseLogs: false,
        )),
      ]);
      addTearDown(c.dispose);
      return c.read(paymentsRepoProvider);
    }

    expect(repoFor(payments: false), isA<StubPaymentsRepository>());
    final real = repoFor(payments: true);
    expect(real, isA<ServerPaymentsRepository>());
    // Плашки «заглушка» у настоящей оплаты быть не должно.
    expect(real.isStub, isFalse);
  });
}
