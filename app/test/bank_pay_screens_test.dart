import 'dart:async';

import 'package:eltolom/app.dart';
import 'package:eltolom/core/ids.dart';
import 'package:eltolom/core/widgets.dart';
import 'package:eltolom/data/demo_data.dart';
import 'package:eltolom/data/models.dart';
import 'package:eltolom/features/payments/direct_pay_sheet.dart';
import 'package:eltolom/features/payments/new_payment_page.dart';
import 'package:eltolom/features/payments/pay_flow.dart';
import 'package:eltolom/features/payments/pay_wait_page.dart';
import 'package:eltolom/features/payments/success_page.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'support/env.dart';
import 'support/fixtures.dart';
import 'support/pay_server.dart';
import 'support/widget_harness.dart';

/// Оплата через банк глазами человека: приложение целиком, на узком телефоне.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnv env;
  late PayServer server;
  late List<String> opened;
  setUp(() {
    server = PayServer(() => env.now);
    opened = [];
  });

  /// Стенд собирается внутри теста, а не в setUp: демо-бэкенд запоминает зону
  /// времени, в которой создан, и из setUp фальшивые часы его не двигают.
  void open() {
    env = makeEnv();
    addTearDown(env.dispose);
  }

  /// `pumpAndSettle` здесь не подходит: на экране ожидания всегда крутится
  /// кружок. Шаги короче трёх секунд опроса.
  Future<void> steps(WidgetTester tester, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<ProviderContainer> openApp(WidgetTester tester) async {
    open();
    phoneSurface(tester, size: const Size(360, 640));
    await tester.pumpWidget(ProviderScope(
      overrides: await env.overrides(
        paymentsRepo: server.repo,
        session: testSession,
        extra: [
          openLinkProvider.overrideWithValue((url) async {
            opened.add(url);
            return true;
          }),
        ],
      ),
      child: const ElTolomApp(),
    ));
    await steps(tester);
    return ProviderScope.containerOf(tester.element(find.byType(ElTolomApp)));
  }

  Bill billOf(ProviderContainer c, String id) => c.read(billsProvider).value!.billById(id)!;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(finder);
    await steps(tester);
  }

  /// Со страницы счёта — в шторку оплаты.
  Future<ProviderContainer> openBill(WidgetTester tester, {String id = 'water-1'}) async {
    final c = await openApp(tester);
    c.read(routerProvider).push('/bill', extra: billOf(c, id));
    await steps(tester);
    await tap(tester, find.textContaining('Оплатить').last);
    return c;
  }

  Finder inSheet(String text) => find.descendant(of: find.byType(DirectPaySheet), matching: find.text(text));

  testWidgets('один счёт: шторка → банк → деньги пришли → квитанция', (tester) async {
    final c = await openBill(tester);

    // Кошелька и карт нет: деньги идут службе напрямую.
    expect(find.byType(DirectPaySheet), findsOneWidget);
    expect(find.text('Деньги идут сразу службе через приложение вашего банка'), findsOneWidget);
    expect(inSheet('Ошводоканал'), findsOneWidget);
    expect(inSheet('31-00562'), findsOneWidget);

    await tap(tester, inSheet('Оплатить 205 сом'));
    expect(find.byType(PayWaitPage), findsOneWidget);
    expect(find.text('Оплатите до 10:00'), findsOneWidget);
    expect(find.text('Ждём подтверждения банка'), findsOneWidget);
    expect(find.text('Тестовый платёж, деньги не спишутся'), findsNothing);

    await tap(tester, find.text('MBank'));
    expect(opened, ['https://mbank.example/pay/1']);

    server.turn('payments.pay-1', 'paid');
    await steps(tester, 16);
    expect(find.byType(SuccessPage), findsOneWidget);
    expect(find.text('№ 260310-000001'), findsOneWidget);
    expect(find.text('Банк подтвердил оплату, деньги идут службе'), findsOneWidget);
    expect(find.textContaining('заглушк'), findsNothing);

    expect(billOf(c, 'water-1').paid, isTrue);
    final receipt = c.read(historyProvider).firstWhere((p) => p.methodId == Payment.viaBank);
    expect((receipt.account, receipt.amount, receipt.test), ('31-00562', 205.0, false));
    expect(tester.takeException(), isNull);
  });

  testWidgets('несколько счетов: у каждого своя кнопка и свой платёж', (tester) async {
    final c = await openApp(tester);
    c.read(routerProvider).push('/object', extra: 'o1');
    await steps(tester);
    await tap(tester, find.textContaining('Оплатить всё').last);

    expect(find.text('Каждая служба получает деньги на свой счёт, поэтому платежи раздельные'), findsOneWidget);
    // Садик оплату в приложении не подключил: сказано прямо, не нажать.
    expect(inSheet('Эта служба пока не принимает оплату в приложении'), findsOneWidget);
    final kid = tester.widget<FilledButton>(find.ancestor(
      of: inSheet('Оплатить 3 500 сом'),
      matching: find.byType(FilledButton),
    ));
    expect(kid.onPressed, isNull);

    await tap(tester, inSheet('Оплатить 205 сом'));
    server.turn('payments.pay-1', 'paid');
    await steps(tester, 16);
    await tap(tester, find.text('Готово'));

    // Вернулись к оставшимся счетам, а не на главную.
    expect(find.byType(DirectPaySheet), findsOneWidget);
    expect(inSheet('Оплачено'), findsOneWidget);
    expect(inSheet('Оплатить 205 сом'), findsNothing);

    await tap(tester, inSheet('Оплатить 180 сом'));
    expect(find.byType(PayWaitPage), findsOneWidget);
    expect(server.orders.values.map((o) => (o['providerId'], o['account'], o['amount'])), [
      ('p-water', '31-00562', 205.0),
      ('p-trash', '04-118725', 180.0),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('закрыли ожидание и нажали «Оплатить» снова — второго платежа нет', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    await tap(tester, find.byType(BackButton).last);
    expect(find.byType(PayWaitPage), findsNothing);

    await tap(tester, find.textContaining('Оплатить').last);
    expect(inSheet('Платёж уже начат, второй не нужен'), findsOneWidget);
    await tap(tester, inSheet('Открыть платёж'));

    expect(find.byType(PayWaitPage), findsOneWidget);
    expect(server.orders, hasLength(1));
    expect(server.created, hasLength(1));
  });

  testWidgets('служба отказала уже на платёж — сказано у счёта', (tester) async {
    await openBill(tester);
    server.ready.clear();
    await tap(tester, inSheet('Оплатить 205 сом'));

    expect(find.byType(PayWaitPage), findsNothing);
    expect(inSheet('Эта служба пока не принимает оплату в приложении'), findsOneWidget);
  });

  testWidgets('нет связи при оплате: видно в шторке, повтор — тот же платёж', (tester) async {
    await openBill(tester);
    server.loseAnswers = 3;
    await tap(tester, inSheet('Оплатить 205 сом'));
    expect(inSheet('Нет связи с сервером'), findsOneWidget);

    await tap(tester, inSheet('Оплатить 205 сом'));
    expect(find.byType(PayWaitPage), findsOneWidget);
    expect(server.orders, hasLength(1));
  });

  testWidgets('тестовый платёж: одна кнопка, QR со страницы оплаты и честные слова', (tester) async {
    server
      ..test = true
      ..banks = const [];
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));

    expect(find.text('Тестовый платёж, деньги не спишутся'), findsOneWidget);
    await tap(tester, find.text('Открыть страницу оплаты'));
    expect(opened, ['https://pay.example/payments.pay-1']);
    expect(find.byKey(const ValueKey('https://pay.example/payments.pay-1')), findsOneWidget);

    server.turn('payments.pay-1', 'paid');
    await steps(tester, 16);
    expect(find.text('Это был тестовый платёж: деньги не списаны'), findsOneWidget);
  });

  testWidgets('QR банка важнее адреса страницы', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server.orders['payments.pay-1']!['qrData'] = '00020101021232';
    await steps(tester, 16);
    expect(find.byKey(const ValueKey('00020101021232'), skipOffstage: false), findsOneWidget);
  });

  testWidgets('«служба проверит»: счёт не отмечен, опрос прекращается', (tester) async {
    final c = await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server.turn('payments.pay-1', 'check');
    await steps(tester, 16);

    expect(find.text('Деньги пришли, служба проверит платёж'), findsOneWidget);
    expect(find.text('260310-000001'), findsOneWidget);
    expect(billOf(c, 'water-1').paid, isFalse);
    expect(c.read(historyProvider).where((p) => p.methodId == Payment.viaBank), isEmpty);

    final asked = server.asked('payments.pay-1');
    await steps(tester, 40);
    expect(server.asked('payments.pay-1'), asked);
  });

  testWidgets('срок вышел: новая попытка — новый ключ', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server.turn('payments.pay-1', 'expired');
    await steps(tester, 16);

    expect(find.text('Срок оплаты вышел'), findsOneWidget);
    // Мы не знаем, списал ли банк деньги, и не обещаем.
    expect(find.textContaining('Если вы уже заплатили, подождите'), findsOneWidget);
    expect(find.textContaining('не списаны'), findsNothing);

    await tap(tester, find.text('Попробовать ещё раз'));
    expect(server.orders.keys, ['payments.pay-1', 'payments.pay-2']);
    expect(find.text('Ждём подтверждения банка'), findsOneWidget);

    server.turn('payments.pay-2', 'paid');
    await steps(tester, 16);
    expect(find.text('№ 260310-000002'), findsOneWidget);
  });

  for (final (status, title) in const [
    ('paid', 'Уже оплачено'),
    ('check', 'Деньги пришли, служба проверит платёж'),
  ]) {
    testWidgets('деньги пришли по прошлой попытке ($status): новый код убран', (tester) async {
      final c = await openBill(tester);
      await tap(tester, inSheet('Оплатить 205 сом'));
      server.turn('payments.pay-1', 'expired');
      await steps(tester, 16);
      await tap(tester, find.text('Попробовать ещё раз'));
      expect(find.text('MBank'), findsOneWidget);

      server.turn('payments.pay-1', status);
      await steps(tester, 70); // экран открыт, приложение никто не сворачивал
      expect(find.text(title), findsOneWidget);
      expect(find.text('MBank'), findsNothing);
      expect(find.byType(QrImageView), findsNothing);
      expect(billOf(c, 'water-1').paid, status == 'paid');
      expect(tester.takeException(), isNull);
    });
  }

  for (final via in const ['paid', 'check']) {
    testWidgets('разовая оплата: деньги пришли по прошлой попытке ($via), и код больше не появляется', (tester) async {
      final c = await openApp(tester);
      c.read(routerProvider).push(
            '/new-payment',
            extra: const NewPaymentArgs(providerId: 'p-water', account: '3101187', amount: 150),
          );
      await steps(tester);
      await tap(tester, find.text('Продолжить'));
      await tap(tester, inSheet('Оплатить 150 сом'));
      server.turn('payments.pay-1', 'expired');
      await steps(tester, 16);
      await tap(tester, find.text('Попробовать ещё раз'));
      expect(find.text('MBank'), findsOneWidget);

      server.turn('payments.pay-1', via);
      await steps(tester, 70);
      expect(find.text('MBank'), findsNothing);
      server.turn('payments.pay-1', 'paid');
      const back = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];
      back.forEach(tester.binding.handleAppLifecycleStateChanged);
      await steps(tester, 16);
      expect(find.text('Уже оплачено'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);

      // Новый код сгорел: «Попробовать ещё раз» было бы третьей оплатой.
      server.turn('payments.pay-2', 'expired');
      await steps(tester, 70);
      expect(find.text('Уже оплачено'), findsOneWidget);
      expect(find.text('Попробовать ещё раз'), findsNothing);
      expect(c.read(historyProvider).where((p) => p.methodId == Payment.viaBank), hasLength(1));

      c.read(routerProvider).go('/payments');
      await steps(tester);
      expect(find.text('Незаконченные платежи'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final checked in const [true, false]) {
    testWidgets('разовая оплата: новый код уже сгорел, когда пришли прошлые деньги (${checked ? 'через проверку' : 'сразу'})', (tester) async {
      final c = await openApp(tester);
      c.read(routerProvider).push(
            '/new-payment',
            extra: const NewPaymentArgs(providerId: 'p-water', account: '3101187', amount: 150),
          );
      await steps(tester);
      await tap(tester, find.text('Продолжить'));
      await tap(tester, inSheet('Оплатить 150 сом'));
      server.turn('payments.pay-1', 'expired');
      await steps(tester, 16);
      await tap(tester, find.text('Попробовать ещё раз'));
      if (checked) {
        server.turn('payments.pay-1', 'check');
        await steps(tester, 70);
        expect(find.text('Деньги пришли, служба проверит платёж'), findsOneWidget);
      }
      server.turn('payments.pay-2', 'expired');
      await steps(tester, 70);
      server.turn('payments.pay-1', 'paid');
      const back = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];
      back.forEach(tester.binding.handleAppLifecycleStateChanged);
      await steps(tester, 16);
      expect(find.text('Уже оплачено'), findsOneWidget);
      expect(find.text('Попробовать ещё раз'), findsNothing);
      expect(server.orders, hasLength(2));
    });
  }

  testWidgets('о прошлых попытках не узнать: ждём не дольше десяти секунд', (tester) async {
    final c = await openBill(tester);
    for (final key in ['payments.pay-1', 'payments.pay-2']) {
      await tap(tester, key.endsWith('1') ? inSheet('Оплатить 205 сом') : find.text('Попробовать ещё раз'));
      server.turn(key, 'expired');
      await steps(tester, 16);
    }
    c.read(routerProvider).pop();
    await steps(tester);
    await tap(tester, find.textContaining('Оплатить').last);
    server.slowLooks = Completer<void>();
    await tap(tester, inSheet('Оплатить 205 сом'));
    await tester.pump(const Duration(seconds: 11));
    await steps(tester);
    expect(inSheet('Нет связи с сервером'), findsOneWidget);
    expect(server.orders, hasLength(2));
    // Ответы дошли, когда их уже не ждут: нового платежа из-за них не будет.
    server.slowLooks!.complete();
    await tester.pump(const Duration(seconds: 6));
    await steps(tester);
    expect(server.orders, hasLength(2));
  });

  testWidgets('экран закрыли, а по коду заплатил другой телефон: квитанция приходит сама', (tester) async {
    final c = await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    c.read(routerProvider).pop();
    await steps(tester);
    expect(find.byType(PayWaitPage), findsNothing);

    server.turn('payments.pay-1', 'paid');
    await steps(tester, 70);
    expect(billOf(c, 'water-1').paid, isTrue);
    expect(c.read(historyProvider).where((p) => p.methodId == Payment.viaBank), hasLength(1));

    // Всё закончено: больше никого не спрашиваем.
    final asked = server.asked('payments.pay-1');
    await steps(tester, 160);
    expect(server.asked('payments.pay-1'), asked);
  });

  testWidgets('приложение свёрнуто: сервер не дёргаем', (tester) async {
    final c = await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    c.read(routerProvider).pop();
    await steps(tester);
    const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
    away.forEach(tester.binding.handleAppLifecycleStateChanged);
    final asked = server.asked('payments.pay-1');
    await tester.pump(const Duration(minutes: 2));
    expect(server.asked('payments.pay-1'), asked);
    const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];
    back.forEach(tester.binding.handleAppLifecycleStateChanged);
    await steps(tester);
    expect(server.asked('payments.pay-1'), greaterThan(asked));
  });

  testWidgets('своя оплата не выглядит чужой: до экрана успеха нет «Уже оплачено»', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server.turn('payments.pay-1', 'paid');
    for (var i = 0; i < 80 && find.byType(SuccessPage).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Уже оплачено'), findsNothing);
    }
    expect(find.byType(SuccessPage), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Уже оплачено'), findsNothing);
    }
  });

  testWidgets('банк не дал QR — «не получился» и новая попытка', (tester) async {
    server.status = 'creating';
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    expect(find.text('Банк готовит оплату, подождите несколько секунд'), findsOneWidget);

    server.turn('payments.pay-1', 'failed');
    await steps(tester, 16);
    expect(find.text('Платёж не получился'), findsOneWidget);
    expect(find.text('Попробовать ещё раз'), findsOneWidget);
  });

  testWidgets('связь пропала и вернулась: экран на месте', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));

    server.offline = true;
    await steps(tester, 24);
    expect(find.text('Нет связи, проверим снова'), findsOneWidget);
    expect(find.text('MBank'), findsOneWidget);

    server.offline = false;
    await steps(tester, 24);
    expect(find.text('Ждём подтверждения банка'), findsOneWidget);
  });

  testWidgets('вернулись из банка — спрашиваем сразу, не ждём трёх секунд', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    server.turn('payments.pay-1', 'paid');
    for (final state in const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SuccessPage), findsOneWidget);
  });

  testWidgets('разовая оплата: получателя знает сам экран', (tester) async {
    final c = await openApp(tester);
    c.read(routerProvider).push(
          '/new-payment',
          extra: const NewPaymentArgs(providerId: 'p-water', account: '3101187', amount: 150),
        );
    await steps(tester);
    await tap(tester, find.text('Продолжить'));
    await tap(tester, inSheet('Оплатить 150 сом'));

    final order = server.orders.values.single;
    expect((order['providerId'], order['account'], order['amount']), ('p-water', '31-01187', 150.0));
    expect(find.byType(PayWaitPage), findsOneWidget);

    // Начисления у такой оплаты нет: найти её снова можно в «Платежах».
    c.read(routerProvider).go('/payments');
    await steps(tester);
    expect(find.text('Незаконченные платежи'), findsOneWidget);
    expect(find.text('Пополнить'), findsNothing);
    await tap(tester, find.text('Ошводоканал'));
    expect(find.byType(PayWaitPage), findsOneWidget);
    expect(server.orders, hasLength(1));
  });

  testWidgets('за счёт уже заплатили с другого телефона: так и сказано, экрана успеха нет', (tester) async {
    server.elsewhere('31-00562', 'paid');
    final c = await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));

    expect(find.byType(SuccessPage), findsNothing);
    expect(find.byType(PayWaitPage), findsNothing);
    expect(inSheet('Уже оплачено'), findsOneWidget);
    expect(inSheet('Деньги за это уже пришли, второй раз не платите. Квитанция – в истории платежей.'), findsOneWidget);
    expect(inSheet('Оплатить 205 сом'), findsNothing);
    expect(billOf(c, 'water-1').paid, isTrue);
  });

  testWidgets('пока код горел, заплатил другой телефон: новой попытки нет', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server.turn('payments.pay-1', 'failed');
    await steps(tester, 16);
    server.elsewhere('31-00562', 'paid');
    await tap(tester, find.text('Попробовать ещё раз'));

    expect(find.byType(SuccessPage), findsNothing);
    expect(find.text('Уже оплачено'), findsOneWidget);
    expect(find.text('Попробовать ещё раз'), findsNothing);
  });

  testWidgets('служба ждёт другую сумму: сказано какую, платим её', (tester) async {
    server.due['31-00562'] = 230.5;
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    expect(find.byType(PayWaitPage), findsNothing);
    expect(inSheet('Служба ждёт другую сумму: 230,50 сом. Проверьте и нажмите ещё раз'), findsOneWidget);

    await tap(tester, inSheet('Оплатить 230,50 сом'));
    expect(find.byType(PayWaitPage), findsOneWidget);
    expect(server.orders.values.single['amount'], 230.5);
  });

  testWidgets('сумма изменилась, пока код горел: новая попытка на новую сумму', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server.turn('payments.pay-1', 'expired');
    await steps(tester, 16);
    server.due['31-00562'] = 230;
    await tap(tester, find.text('Попробовать ещё раз'));
    expect(find.text('Служба ждёт другую сумму: 230 сом. Проверьте и нажмите ещё раз'), findsOneWidget);

    await tap(tester, find.text('Попробовать ещё раз'));
    expect(server.orders.values.last['amount'], 230.0);
    expect(find.text('Ждём подтверждения банка'), findsOneWidget);
  });

  testWidgets('сумма изменилась, а деньги пришли по старому коду: сказано, сколько пришло', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server.turn('payments.pay-1', 'expired');
    await steps(tester, 16);
    server.due['31-00562'] = 230;
    await tap(tester, find.text('Попробовать ещё раз'));
    server.turn('payments.pay-1', 'check');
    await steps(tester, 16);
    expect(find.text('Деньги пришли, служба проверит платёж'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Amount && w.text == '205'), findsOneWidget);
  });

  testWidgets('счёт уже оплачивают по старой сумме: сказано подождать', (tester) async {
    server.oldAmount.add('31-00562');
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    expect(inSheet('Этот счёт уже оплачивают с другого телефона по старой сумме. Попробуйте через полчаса'),
        findsOneWidget);
    expect(find.byType(PayWaitPage), findsNothing);
  });

  testWidgets('деньги с другого телефона пришли, пока показан наш код: код убран, экрана успеха нет', (tester) async {
    await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server
      ..elsewhere('31-00562', 'paid')
      ..orders['payments.pay-1'] = {...server.orders['other-phone']!, 'id': 'payments.pay-1'};
    await steps(tester, 16);
    expect(find.byType(SuccessPage), findsNothing);
    expect(find.text('Уже оплачено'), findsOneWidget);
    expect(find.text('Выберите свой банк'), findsNothing);
  });

  testWidgets('разовая оплата: по номеру нет начислений', (tester) async {
    server.due['31-01187'] = 0;
    final c = await openApp(tester);
    c.read(routerProvider).push(
          '/new-payment',
          extra: const NewPaymentArgs(providerId: 'p-water', account: '3101187', amount: 150),
        );
    await steps(tester);
    await tap(tester, find.text('Продолжить'));
    await tap(tester, inSheet('Оплатить 150 сом'));
    expect(find.byType(PayWaitPage), findsNothing);
    expect(inSheet('По этому номеру служба не нашла начислений. Проверьте номер'), findsOneWidget);
    // За какой месяц долг, приложение не знает и не выдумывает.
    expect(server.created.single.body, contains('"period":""'));
  });

  testWidgets('служба вернула деньги: видно в истории, квитанции и у счёта', (tester) async {
    final c = await openBill(tester);
    await tap(tester, inSheet('Оплатить 205 сом'));
    server.turn('payments.pay-1', 'paid');
    await steps(tester, 16);
    await tap(tester, find.text('Готово'));

    server.turn('payments.pay-1', 'refunded');
    env.clock.value = env.now.add(const Duration(minutes: 5));
    c.read(routerProvider).push('/history');
    await steps(tester);
    final row = find.text('Деньги вернули · 31-00562');
    expect(row, findsOneWidget);
    await tap(tester, row);
    expect(find.text('Деньги вернули'), findsOneWidget);
    expect(find.text('Этот платёж не засчитан. Если счёт ещё не оплачен, заплатите снова.'), findsOneWidget);

    c.read(routerProvider).push('/bill', extra: billOf(c, 'water-1'));
    await steps(tester);
    expect(find.text('Служба вернула деньги за этот счёт, он снова не оплачен'), findsOneWidget);
    await tap(tester, find.textContaining('Оплатить').last);
    expect(inSheet('Служба вернула деньги'), findsOneWidget);
    expect(inSheet('Оплатить 205 сом'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('билеты через банк пока не купить — так и сказано', (tester) async {
    final c = await openApp(tester);
    c.read(routerProvider).push('/event', extra: Demo.events(env.now).first);
    await steps(tester);

    expect(find.text('Билеты пока нельзя оплатить в приложении', skipOffstage: false), findsOneWidget);
    final buy = tester.widget<FilledButton>(find.byType(FilledButton).last);
    expect(buy.onPressed, isNull);
    expect(find.textContaining('заглушк', skipOffstage: false), findsNothing);
  });

  group('360 px и крупный шрифт', () {
    void small(WidgetTester tester) {
      phoneSurface(tester, size: const Size(360, 640));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    for (final status in OrderStatus.values) {
      testWidgets('ожидание: ${status.name}', (tester) async {
        open();
        server
          ..test = true
          ..status = status == OrderStatus.paid ? 'waiting' : status.name;
        final overrides = await env.overrides(paymentsRepo: server.repo, session: testSession);
        final result = await server.repo.payTo(
          const PayRecipient(providerId: 'p-water', account: '31-00562'),
          amount: 14564.44,
          key: env.ids.key('payments.pay'),
        );
        final bill = charge(id: 'b1', amount: 14564.44);
        await pumpRouteUnderTest(
          tester,
          PayWaitPage(
            pay: PendingPay(
              key: const IdempotencyKey.raw('payments.pay-1'),
              to: const PayRecipient(providerId: 'p-water', account: '31-00562'),
              record: recordsFromBills([bill], at: env.now).single,
              startedAt: env.now,
              order: result.valueOrNull!.order,
            ),
          ),
          overrides: overrides,
        );
        small(tester);
        await steps(tester, 4);
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(ListView), const Offset(0, -2000));
        await steps(tester, 4);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('шторка с несколькими счетами', (tester) async {
      open();
      final overrides = await env.overrides(paymentsRepo: server.repo, session: testSession);
      final bills = Demo.bills(env.now).where((b) => b.objectId == 'o1').toList();
      await pumpWidgetUnderTest(
        tester,
        Align(
          alignment: Alignment.bottomCenter,
          child: DirectPaySheet(bills: bills, records: recordsFromBills(bills, at: env.now)),
        ),
        overrides: overrides,
      );
      small(tester);
      await steps(tester);
      expect(find.text('Эта служба пока не принимает оплату в приложении'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('шторка: уже оплачено', (tester) async {
      open();
      server.elsewhere('31-00562', 'paid');
      final bills = [Demo.bills(env.now).firstWhere((b) => b.id == 'water-1')];
      await pumpWidgetUnderTest(
        tester,
        Align(
          alignment: Alignment.bottomCenter,
          child: DirectPaySheet(bills: bills, records: recordsFromBills(bills, at: env.now)),
        ),
        overrides: await env.overrides(paymentsRepo: server.repo, session: testSession),
      );
      small(tester);
      await steps(tester);
      await tap(tester, inSheet('Оплатить 205 сом'));
      expect(inSheet('Уже оплачено'), findsOneWidget);
      expect(tester.getSize(inSheet('31-00562')).height, lessThan(30)); // номер в одну строку, а не по букве
      expect(tester.takeException(), isNull);
    });

    testWidgets('квитанция', (tester) async {
      await pumpWidgetUnderTest(
        tester,
        const SuccessPage(amount: 14564.44, count: 1, receiptNo: '261225-7F3A9C', test: true),
        wrapInScaffold: false,
      );
      small(tester);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Готово'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Готово'), findsOneWidget);
    });
  });
}
