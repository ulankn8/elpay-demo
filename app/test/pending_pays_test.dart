import 'dart:async';

import 'package:eltolom/core/cache/local_store.dart';
import 'package:eltolom/core/failure.dart';
import 'package:eltolom/core/result.dart';
import 'package:eltolom/data/bills_repository.dart';
import 'package:eltolom/data/models.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/env.dart';
import 'support/fixtures.dart';
import 'support/pay_server.dart';
import 'support/probe_api.dart';

/// Начисления долго читаются и не прочитываются.
class _SlowBills extends ProbeElTolomApi {
  _SlowBills(super.inner);
  final gate = Completer<void>();

  @override
  Future<List<Bill>> bills({String? objectId, String? cursor, int limit = 100}) async {
    await gate.future;
    throw const AppFailure.network();
  }
}

/// Незаконченный платёж: переживает перезапуск, доводится до конца один раз
/// и не даёт завести второй по тому же счёту.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const water = PayRecipient(providerId: 'p-water', account: '31-00562', title: 'Холодная вода');

  Payment record(double amount) => Payment(
        id: 'p',
        title: 'Водоканал',
        cat: 'water',
        amount: amount,
        date: testNow,
        methodId: '',
        receiptNo: '',
        account: '31-00562',
      );

  late TestEnv env;
  late PayServer server;
  setUp(() {
    env = makeEnv();
    server = PayServer(() => env.now);
  });

  /// Приложение поверх того же хранилища и того же сервера.
  Future<ProviderContainer> open(TestEnv env, {BillsRepository? bills}) async {
    addTearDown(env.dispose);
    final c = await env.container(paymentsRepo: server.repo, billsRepo: bills, session: testSession);
    await c.read(billsProvider.future);
    return c;
  }

  Future<Result<PendingPay>> pay(ProviderContainer c, {double amount = 205}) =>
      c.read(pendingPaysProvider.notifier).start(to: water, record: record(amount), billId: 'water-1');

  Bill bill(ProviderContainer c) => c.read(billsProvider).value!.billById('water-1')!;

  /// Квитанции этого платежа: в демо-истории есть и чужие.
  List<Payment> receipts(ProviderContainer c) =>
      [for (final p in c.read(historyProvider)) if (p.methodId == Payment.viaBank) p];

  test('оплатили, пока приложение было закрыто: счёт и история — один раз', () async {
    final first = await open(env);
    await pay(first);
    expect(bill(first).paid, isFalse);
    expect(receipts(first), isEmpty);
    server.turn('payments.pay-1', 'paid');

    final second = await open(env = env.restart());
    final pays = second.read(pendingPaysProvider.notifier);
    // Экран ожидания и обход при возврате спрашивают одновременно.
    await Future.wait([
      pays.sweep(),
      pays.refresh(second.read(pendingPaysProvider).single),
    ]);
    await pays.sweep();

    expect(bill(second).paid, isTrue);
    expect(receipts(second), hasLength(1));
    expect(receipts(second).single.receiptNo, '260310-000001');
    expect(receipts(second).single.amount, 205);
    expect(second.read(pendingPaysProvider), isEmpty);

    final third = await open(env = env.restart());
    await third.read(pendingPaysProvider.notifier).sweep();
    expect(third.read(pendingPaysProvider), isEmpty);
    expect(receipts(third), hasLength(1));
    expect(bill(third).paid, isTrue);
  });

  test('второй платёж по тому же счёту не создаётся', () async {
    final c = await open(env);
    final first = await pay(c);
    final second = await pay(c);

    expect(server.orders, hasLength(1));
    expect(server.created, hasLength(1));
    expect(second.valueOrNull!.key, first.valueOrNull!.key);

    // И после перезапуска — тоже.
    final again = await pay(await open(env = env.restart()));
    expect(server.orders, hasLength(1));
    expect(again.valueOrNull!.key, first.valueOrNull!.key);
  });

  test('разовая оплата тех же реквизитов на ту же сумму — тот же платёж', () async {
    final c = await open(env);
    await pay(c);
    final pays = c.read(pendingPaysProvider.notifier);

    await pays.start(to: water, record: record(205));
    expect(server.orders, hasLength(1));

    await pays.start(to: water, record: record(300));
    expect(server.orders, hasLength(2));
  });

  test('два месяца на одну сумму: оплата по номеру закрывает старый, счёт за новый остаётся', () async {
    server.months['31-00562'] = ['август 2026', 'сентябрь 2026'];
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final typed = (await pays.start(to: water, record: record(205))).valueOrNull!;
    final own = (await pays.start(to: water.withPeriod('сентябрь 2026'), record: record(205), billId: 'water-1'))
        .valueOrNull!;
    expect((typed.to.period, own.order!.period), ('август 2026', 'сентябрь 2026'));

    server.turn(typed.key.value, 'paid');
    await pays.sweep();
    expect(bill(c).paid, isFalse);
    server.turn(own.key.value, 'paid');
    await pays.sweep();
    expect(bill(c).paid, isTrue);
    expect(receipts(c), hasLength(2));
  });

  test('оплатили по номеру, потом нажали «Оплатить» на счёте: квитанция одна, и счёт отмечен', () async {
    server.months['31-00562'] = ['август 2026'];
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final typed = (await pays.start(to: water, record: record(205))).valueOrNull!;
    server.turn(typed.key.value, 'paid');
    await pays.sweep();
    expect((bill(c).paid, receipts(c).single.billId), (false, ''));

    for (var i = 0; i < 2; i++) {
      final again =
          await pays.start(to: water.withPeriod('август 2026'), record: record(205), billId: 'water-1');
      expect(again.valueOrNull!.order!.status, OrderStatus.paid);
    }
    expect((bill(c).paid, receipts(c).single.billId), (true, 'water-1'));
  });

  test('ответ не дошёл: повтор идёт с тем же ключом', () async {
    final c = await open(env);
    server.loseAnswers = 3; // все повторы клиента
    final lost = await pay(c);
    expect(lost.failureOrNull!.kind, FailureKind.network);
    expect(server.orders, hasLength(1));

    final second = await pay(c);
    expect(second.isOk, isTrue);
    expect(server.orders, hasLength(1));
  });

  test('сумма счёта изменилась, а ответа на первую попытку не было — новый ключ', () async {
    final c = await open(env);
    server.offline = true;
    await pay(c);
    server.offline = false;

    final next = await pay(c, amount: 230);
    expect(next.valueOrNull!.order!.amount, 230);
    expect(c.read(pendingPaysProvider), hasLength(1));
  });

  test('служба отказала — платежа не осталось', () async {
    server.ready.clear();
    final c = await open(env);
    final result = await pay(c);

    expect(result.failureOrNull!.kind, FailureKind.notFound);
    expect(c.read(pendingPaysProvider), isEmpty);
    expect(env.store.readList(CacheKeys.pendingPays), isEmpty);
  });

  test('срок вышел: новая попытка с новым ключом, а поздние деньги не теряются', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final first = (await pay(c)).valueOrNull!;
    server.turn(first.key.value, 'expired');
    await pays.refresh(first);

    final second = (await pay(c)).valueOrNull!;
    expect(second.key, isNot(first.key));
    expect(server.orders, hasLength(2));

    // Банк подтвердил первую попытку с опозданием.
    server.turn(first.key.value, 'paid');
    await pays.sweep();
    expect(bill(c).paid, isTrue);
    expect(receipts(c).single.id, first.key.value);
  });

  test('«служба проверит»: счёт не отмечен и второй раз платить не даём', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final first = (await pay(c)).valueOrNull!;
    server.turn(first.key.value, 'check');
    await pays.sweep();

    expect(bill(c).paid, isFalse);
    expect(receipts(c), isEmpty);
    expect((await pay(c)).valueOrNull!.key, first.key);
    expect(server.orders, hasLength(1));

    // Через неделю перестаём спрашивать и снова даём платить.
    env.advance(const Duration(days: 8));
    await pays.sweep();
    expect(c.read(pendingPaysProvider), isEmpty);
  });

  test('деньги пришли, а отметка не сохранилась: платёж ждёт, квитанция одна', () async {
    final broken = _NoMarkBills(env);
    final first = await open(env, bills: broken);
    await pay(first);
    server.turn('payments.pay-1', 'paid');
    await first.read(pendingPaysProvider.notifier).sweep();
    expect(bill(first).paid, isFalse);
    expect(receipts(first), hasLength(1));

    // Кнопка «Оплатить» у счёта ещё есть, но второго платежа не будет.
    await pay(first);
    expect(server.orders, hasLength(1));

    final second = await open(env = env.restart());
    await second.read(pendingPaysProvider.notifier).sweep();
    expect(bill(second).paid, isTrue);
    expect(receipts(second), hasLength(1));
  });

  test('пока платёж создаётся, обход его не теряет', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final started = pay(c);
    // Возврат в приложение раньше ответа: сервер этого ключа ещё не знает.
    await pays.sweep();
    await started;
    expect(c.read(pendingPaysProvider).single.order, isNotNull);
  });

  for (final late in [false, true]) {
    test('повтор во время вопроса о том же платеже: запись остаётся (${late ? 'ответ позже' : 'ответ раньше'})', () async {
      final c = await open(env);
      final pays = c.read(pendingPaysProvider.notifier);
      server.offline = true;
      expect((await pay(c)).isOk, isFalse);
      server.offline = false;

      // Вернулись в приложение: сервер отвечает «такого нет», ответ идёт долго.
      final slow = server.slowLooks = Completer<void>();
      final sweep = pays.sweep();
      await Future<void>.delayed(Duration.zero);
      final again = pay(c);
      if (late) await again;
      slow.complete();
      await Future.wait([sweep, again]);
      server.slowLooks = null;
      expect(c.read(pendingPaysProvider), hasLength(1));

      server.turn('payments.pay-1', 'paid');
      await pays.sweep();
      expect(bill(c).paid, isTrue);
      expect(receipts(c), hasLength(1));
    });
  }

  group('банк подтвердил закрытую попытку, а в телефоне об этом не знают', () {
    late ProviderContainer c;
    setUp(() async {
      c = await open(env);
      final first = (await pay(c)).valueOrNull!;
      server.turn(first.key.value, 'expired');
      await c.read(pendingPaysProvider.notifier).refresh(first);
    });

    test('на проверке у службы: второго платежа нет', () async {
      server.turn('payments.pay-1', 'check');
      final got = (await pay(c)).valueOrNull!;
      expect((got.key.value, got.order!.status), ('payments.pay-1', OrderStatus.check));
      expect(server.orders, hasLength(1));
    });

    test('оплачена: счёт отмечен, второго платежа нет', () async {
      server.turn('payments.pay-1', 'paid');
      final got = (await pay(c)).valueOrNull!;
      expect((got.key.value, got.order!.status), ('payments.pay-1', OrderStatus.paid));
      expect(server.orders, hasLength(1));
      expect(bill(c).paid, isTrue);
      expect(receipts(c), hasLength(1));
    });

    test('спросить не вышло: новую попытку не заводим', () async {
      server.offline = true;
      expect((await pay(c)).failureOrNull?.kind, FailureKind.network);
      server.offline = false;
      expect(server.orders, hasLength(1));
      expect((await pay(c)).valueOrNull!.key.value, 'payments.pay-2');
    });

    test('два нажатия сразу: новая попытка одна', () async {
      final both = await Future.wait([pay(c), pay(c)]);
      expect({for (final r in both) r.valueOrNull!.key.value}, {'payments.pay-2'});
      expect(server.orders, hasLength(2));
    });
  });

  test('служба вернула деньги: можно платить снова', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final first = (await pay(c)).valueOrNull!;
    server.turn(first.key.value, 'check');
    await pays.sweep();
    server.turn(first.key.value, 'refunded');
    await pays.sweep();

    expect(bill(c).paid, isFalse);
    expect(receipts(c), isEmpty);
    expect(c.read(pendingPaysProvider), isEmpty);
    expect((await pay(c)).valueOrNull!.key, isNot(first.key));
  });

  group('служба вернула деньги за оплаченное', () {
    Future<ProviderContainer> paid() async {
      final c = await open(env);
      await pay(c);
      server.turn('payments.pay-1', 'paid');
      await c.read(pendingPaysProvider.notifier).sweep();
      expect((bill(c).paid, receipts(c).single.refunded), (true, false));
      return c;
    }

    test('счёт снова не оплачен, строка истории говорит о возврате, платить можно', () async {
      await paid();
      server.turn('payments.pay-1', 'refunded');
      final c = await open(env = env.restart());
      await c.read(pendingPaysProvider.notifier).sweep();
      expect((bill(c).paid, receipts(c).single.refunded), (false, true));

      // Отметка пережила перезапуск, новая оплата её не трогает.
      final next = await open(env = env.restart());
      expect((bill(next).paid, receipts(next).single.refunded), (false, true));
      next.read(idGenProvider).key('payments.pay'); // после перезапуска счётчик ключей в тестах идёт с начала
      await pay(next);
      server.turn('payments.pay-2', 'paid');
      env.clock.value = env.now.add(const Duration(minutes: 2));
      await next.read(pendingPaysProvider.notifier).sweep();
      expect(bill(next).paid, isTrue);
      expect(receipts(next).map((p) => p.refunded), unorderedEquals([true, false]));
      env.clock.value = env.now.add(const Duration(minutes: 2));
      await next.read(pendingPaysProvider.notifier).sweep();
      expect(bill(next).paid, isTrue);
    });

    test('служба сняла отметку о возврате: всё обратно', () async {
      final c = await paid();
      for (final (status, back) in [('refunded', true), ('paid', false)]) {
        server.turn('payments.pay-1', status);
        env.clock.value = env.now.add(const Duration(minutes: 2));
        await c.read(pendingPaysProvider.notifier).sweep();
        expect((bill(c).paid, receipts(c).single.refunded), (!back, back), reason: status);
      }
    });

    test('обходы подряд — один вопрос, без связи — в следующий раз, о старом — раз в сутки', () async {
      final c = await paid();
      final pays = c.read(pendingPaysProvider.notifier);
      final before = server.asked('payments.pay-1');
      await pays.sweep();
      expect(server.asked('payments.pay-1'), before);

      server.turn('payments.pay-1', 'refunded');
      server.offline = true;
      env.clock.value = env.now.add(const Duration(minutes: 2));
      await pays.sweep();
      expect(bill(c).paid, isTrue);
      server.offline = false;
      await pays.sweep(soon: true);
      expect(bill(c).paid, isTrue);
      await pays.sweep();
      expect(bill(c).paid, isFalse);

      env.clock.value = env.now.add(const Duration(days: 31));
      await pays.sweep();
      final asked = server.asked('payments.pay-1');
      env.clock.value = env.now.add(const Duration(hours: 1));
      await pays.sweep();
      expect(server.asked('payments.pay-1'), asked);
      server.turn('payments.pay-1', 'paid');
      env.clock.value = env.now.add(const Duration(days: 1));
      await pays.sweep();
      expect(bill(c).paid, isTrue);
    });

    test('возврат увидели, пока читались начисления, а они не прочитались: счёт не оплачен', () async {
      await paid();
      server.turn('payments.pay-1', 'refunded');
      env = env.restart()..advance(const Duration(hours: 1));
      final slow = _SlowBills(env.api);
      final c = await open(env, bills: DefaultBillsRepository(api: slow, store: env.store, clock: () => env.now));
      expect(bill(c).paid, isTrue);
      await c.read(pendingPaysProvider.notifier).sweep();
      slow.gate.complete();
      await settleProviders();
      expect((bill(c).paid, receipts(c).single.refunded), (false, true));
      expect(c.read(billsProvider).value!.fromCache, isTrue);
    });

    test('счёт отключили: в истории возврат всё равно виден', () async {
      final c = await paid();
      server.turn('payments.pay-1', 'refunded');
      final account = bill(c).accountId;
      await c.read(billsRepoProvider).dropByAccount(account);
      c.invalidate(billsProvider);
      env.clock.value = env.now.add(const Duration(minutes: 2));
      await c.read(pendingPaysProvider.notifier).sweep();
      expect(receipts(c).single.refunded, isTrue);
    });
  });

  test('за счёт уже заплатили с другого телефона: счёт отмечен, квитанция та же', () async {
    server.elsewhere('31-00562', 'paid');
    final c = await open(env);
    final result = await pay(c);
    expect(result.valueOrNull!.order!.status, OrderStatus.paid);
    expect(bill(c).paid, isTrue);
    expect(receipts(c).single.receiptNo, server.orders['other-phone']!['receiptNo']);
    expect(c.read(pendingPaysProvider), isEmpty);
  });

  test('служба пересчитала счёт: записи о платеже не осталось, верная сумма проходит', () async {
    server.due['31-00562'] = 230;
    final c = await open(env);
    final refused = await pay(c);
    expect((refused.failureOrNull!.field, refused.failureOrNull!.value), ('amount', 230));
    expect(c.read(pendingPaysProvider), isEmpty);
    expect((await pay(c, amount: 230)).valueOrNull!.order!.amount, 230);
  });

  test('дата в телефоне убежала на два дня: платёж не забыт', () async {
    server = PayServer(() => env.now.subtract(const Duration(days: 2)));
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    await pay(c);
    await pays.sweep();
    expect(c.read(pendingPaysProvider), hasLength(1));

    server.turn('payments.pay-1', 'expired');
    await pays.sweep();
    expect(c.read(pendingPaysProvider), hasLength(1), reason: 'поздние деньги ждём ещё сутки');
    server.turn('payments.pay-1', 'paid');
    await pays.sweep();
    expect(bill(c).paid, isTrue);
    expect(receipts(c), hasLength(1));
  });

  test('вышли из аккаунта — поздний ответ чужую историю не пополняет', () async {
    final c = await open(env);
    final started = (await pay(c)).valueOrNull!;
    server.turn(started.key.value, 'paid');
    await c.read(signOutEverywhereProvider)();
    await c.read(pendingPaysProvider.notifier).refresh(started);

    expect(receipts(c), isEmpty);
    expect(c.read(pendingPaysProvider), isEmpty);
  });

  /// Разовая оплата по тем же реквизитам: начисления у неё нет.
  Future<Result<PendingPay>> direct(ProviderContainer c, {double amount = 205}) =>
      c.read(pendingPaysProvider.notifier).start(to: water, record: record(amount));

  for (final via in ['paid', 'check']) {
    test('поздние деньги по реквизитам закрывают счёт, с которого о них спросили ($via)', () async {
      final c = await open(env);
      final pays = c.read(pendingPaysProvider.notifier);
      final first = (await direct(c)).valueOrNull!;
      server.turn(first.key.value, 'expired');
      await pays.refresh(first);

      server.turn(first.key.value, via);
      expect((await pay(c)).valueOrNull!.key, first.key);
      server.turn(first.key.value, 'paid');
      await pays.sweep();
      expect(bill(c).paid, isTrue);
      expect(receipts(c), hasLength(1));
      expect(server.orders, hasLength(1));
    });
  }

  for (final via in ['paid', 'check']) {
    test('к счёту привязана и прошлая попытка, а не только открытая ($via)', () async {
      final c = await open(env);
      final pays = c.read(pendingPaysProvider.notifier);
      final first = (await direct(c)).valueOrNull!;
      server.turn(first.key.value, 'expired');
      await pays.refresh(first);
      final second = (await direct(c)).valueOrNull!;
      expect((await pay(c)).valueOrNull!.key, second.key);

      server.turn(first.key.value, via);
      await pays.sweep();
      server.turn(second.key.value, 'expired');
      await pays.sweep();
      server.turn(first.key.value, 'paid');
      await pays.sweep();
      expect(bill(c).paid, isTrue);
      expect(receipts(c), hasLength(1));
      expect(server.orders, hasLength(2));
    });
  }

  test('пока показан новый код разовой оплаты, о прошлых деньгах помним', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final first = (await direct(c)).valueOrNull!;
    server.turn(first.key.value, 'expired');
    await pays.refresh(first);
    final second = (await direct(c)).valueOrNull!;
    expect(second.key, isNot(first.key));

    server.turn(first.key.value, 'paid');
    await pays.sweep(soon: true);
    expect((await direct(c)).valueOrNull!.key, first.key);
    expect(receipts(c), hasLength(1));

    // Второй код сгорел — помнить больше нечего, и платить можно снова.
    server.turn(second.key.value, 'expired');
    await pays.sweep();
    expect(c.read(pendingPaysProvider).map((p) => p.key), [second.key]);
    expect((await direct(c)).valueOrNull!.key.value, 'payments.pay-3');
    expect(receipts(c), hasLength(1));
  });

  test('вышли из аккаунта, пока спрашивали о прошлой попытке: платёж не создан', () async {
    final c = await open(env);
    final first = (await pay(c)).valueOrNull!;
    server.turn(first.key.value, 'expired');
    await c.read(pendingPaysProvider.notifier).refresh(first);

    final slow = server.slowLooks = Completer<void>();
    final started = pay(c);
    await Future<void>.delayed(Duration.zero);
    await c.read(signOutEverywhereProvider)();
    slow.complete();
    expect((await started).failureOrNull?.kind, FailureKind.cancelled);
    expect(c.read(pendingPaysProvider), isEmpty);
    expect(server.orders, hasLength(1));
  });

  test('нажали без связи, а заплатили через сутки: поздние деньги ждём от платежа, не от нажатия', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    server.offline = true;
    await pay(c);
    server.offline = false;
    env.advance(const Duration(hours: 26));
    final started = (await pay(c)).valueOrNull!;
    env.advance(const Duration(minutes: 31));
    server.turn(started.key.value, 'expired');
    await pays.sweep();
    server.turn(started.key.value, 'paid');
    await pays.sweep(soon: true);
    expect(bill(c).paid, isTrue);
    expect(receipts(c), hasLength(1));
  });

  test('два нажатия с одним ключом: отказ первому не теряет второе', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final (one, two) = (Completer<int?>(), Completer<int?>());
    server.heldPays.addAll([one, two]);
    final first = pay(c);
    await Future<void>.delayed(Duration.zero);
    final second = pay(c);
    await Future<void>.delayed(Duration.zero);
    one.complete(429);
    expect((await first).isOk, isFalse);
    // Вернулись в приложение: этого ключа сервер ещё не знает.
    await pays.refresh(c.read(pendingPaysProvider).single);
    expect(c.read(pendingPaysProvider), hasLength(1));
    two.complete();
    expect((await second).isOk, isTrue);
    server.turn('payments.pay-1', 'paid');
    await pays.sweep();
    expect(bill(c).paid, isTrue);
  });

  test('платёж привязали к счёту, пока шёл вопрос о нём: счёт отмечен', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final first = (await direct(c)).valueOrNull!;
    server.turn(first.key.value, 'paid');
    final slow = server.slowLooks = Completer<void>();
    final sweep = pays.sweep(soon: true);
    await Future<void>.delayed(Duration.zero);
    await pay(c);
    slow.complete();
    await sweep;
    expect(bill(c).paid, isTrue);
    expect(receipts(c), hasLength(1));
  });

  test('вернулись в приложение посреди обхода по таймеру: спросили и об остальных', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final first = (await pay(c)).valueOrNull!;
    server.turn(first.key.value, 'check');
    await pays.refresh(first);
    await direct(c, amount: 300);

    server.turn(first.key.value, 'paid');
    final slow = server.slowLooks = Completer<void>();
    final timer = pays.sweep(soon: true);
    await Future<void>.delayed(Duration.zero);
    await pays.sweep();
    slow.complete();
    await timer;
    expect(bill(c).paid, isTrue);
  });

  test('опоздавший ответ не отменяет деньги', () async {
    final c = await open(env);
    final pays = c.read(pendingPaysProvider.notifier);
    final first = (await pay(c)).valueOrNull!;
    final slow = server.slowLooks = Completer<void>();
    server.orders[first.key.value] = {...server.orders[first.key.value]!};
    final late = pays.refresh(first); // в пути «ждём оплаты»
    await Future<void>.delayed(Duration.zero);
    server
      ..slowLooks = null
      ..turn(first.key.value, 'check');
    await pays.refresh(first);
    slow.complete();
    expect((await late).valueOrNull!.status, OrderStatus.check);
    expect(c.read(pendingPaysProvider).single.order!.status, OrderStatus.check);
  });

  test('возврат в приложение доводит платёж до конца', () async {
    final c = await open(env);
    await pay(c);
    c.listen(pendingPayWatcherProvider, (_, _) {});
    await settleProviders(rounds: 20);
    expect(bill(c).paid, isFalse);

    server.turn('payments.pay-1', 'paid');
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
    }
    await waitFor(() => c.read(pendingPaysProvider).isEmpty);

    expect(bill(c).paid, isTrue);
    expect(receipts(c), hasLength(1));
  });

  test('в демо незаконченных платежей нет и сервер никто не спрашивает', () async {
    addTearDown(env.dispose);
    final c = await env.container(session: testSession);
    expect(c.read(bankPayProvider), isFalse);
    c.read(pendingPayWatcherProvider);
    expect(c.read(pendingPaysProvider), isEmpty);
  });
}

/// Начисления, у которых не сохраняется отметка «оплачено».
class _NoMarkBills extends DefaultBillsRepository {
  _NoMarkBills(TestEnv env) : super(api: env.api, store: env.store, clock: env.clock.call);

  @override
  Future<Result<List<Bill>>> markPaid(List<String> billIds, {required String receiptNo}) async =>
      const Fail(AppFailure.server('не сохранилось'));
}
