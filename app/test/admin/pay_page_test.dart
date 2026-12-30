import 'dart:async';

import 'package:eltolom/admin/state/admin_state.dart';
import 'package:eltolom/admin/state/server_state.dart';
import 'package:eltolom/admin/ui/admin_app.dart';
import 'package:eltolom/admin/ui/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

const _jypar = 'jypar@oshvodokanal.kg';
const _admin = 'a.kadyrov@eltolom.example';
const _connect = 'POST /api/cabinet/eltolom/connect';
const _link = 'GET /api/cabinet/eltolom';

/// «Приём оплаты»: одна кнопка «Подключить ElTolom» и всё вокруг неё.
void main() {
  late FakeServer server;
  late FakeBrowser browser;
  setUp(() {
    server = FakeServer()..session = 'ovk';
    browser = FakeBrowser();
  });

  Future<void> open(WidgetTester tester, {String? back, String email = _jypar, String path = '/svc/pay', bool settle = true}) =>
      pumpCabinet(tester, server: server, browser: browser, email: email, route: back == null ? path : '$path?eltolom=$back', settle: settle);

  group('вход', () {
    Future<void> signIn(WidgetTester tester, {String email = _jypar}) async {
      await tester.enterText(find.byType(TextField).first, email);
      await tester.tap(find.text('Получить код'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '4815');
      await tester.pumpAndSettle();
    }

    testWidgets('в кабинет — следом тем же кодом на сервер, выход — тоже', (tester) async {
      server.session = null;
      await pumpCabinet(tester, server: server);
      expect(server.calls, isEmpty, reason: 'до входа сервер не трогаем');
      await signIn(tester);
      expect(find.text('Начислено за сентябрь'), findsOneWidget);
      expect(server.calls, ['POST /api/cabinet/login']);
      expect(server.bodies.single, '{"email":"$_jypar","code":"4815"}');
      expect(server.session, 'ovk');

      await tester.tap(find.byTooltip('Выйти'));
      await tester.pumpAndSettle();
      expect(find.text('Вход в кабинет службы'), findsOneWidget);
      expect(server.calls.last, 'POST /api/cabinet/logout');
      expect(server.session, isNull);
    });

    testWidgets('неверный код на сервер не уходит', (tester) async {
      await pumpCabinet(tester, server: server);
      await tester.enterText(find.byType(TextField).first, _jypar);
      await tester.tap(find.text('Получить код'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '0000');
      await tester.pumpAndSettle();
      expect(find.textContaining('Код не подошёл'), findsOneWidget);
      expect(server.calls, isEmpty);
    });

    for (final (name, breakIt) in <(String, void Function(FakeServer))>[
      ('нет связи', (s) => s.down = true),
      ('ошибка 500', (s) => s.status = 500),
      ('отказ 400', (s) => s.status = 400),
    ]) {
      testWidgets('сбой сервера не мешает войти в кабинет: $name', (tester) async {
        breakIt(server);
        await pumpCabinet(tester, server: server);
        await signIn(tester);
        expect(find.text('Начислено за сентябрь'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('молчащий сервер вход не задерживает, а страница ждёт его ответа', (tester) async {
      server
        ..session = null
        ..hold = Completer();
      await pumpCabinet(tester, server: server);
      await signIn(tester);
      expect(find.text('Начислено за сентябрь'), findsOneWidget);
      cabinet(tester).read(routerProvider).go('/svc/pay');
      await tester.pump(const Duration(milliseconds: 100));
      expect(server.calls, ['POST /api/cabinet/login'], reason: 'раньше входа сервер ответил бы «кто вы?»');
      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Подключить ElTolom'), findsOneWidget);
    });

    testWidgets('выход и сразу вход: запросы не обгоняют друг друга', (tester) async {
      await open(tester);
      server.hold = Completer();
      final actions = cabinet(tester).read(actionsProvider);
      await actions.signOut();
      await actions.signIn(_jypar, '4815');
      await tester.pump(const Duration(milliseconds: 10));
      expect(server.calls.last, 'POST /api/cabinet/logout', reason: 'вход ждёт ответа на выход');
      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(server.session, 'ovk');
    });
  });

  group('состояния', () {
    testWidgets('не подключено: одна кнопка и никаких полей', (tester) async {
      await open(tester);
      expect(find.text('Подключить ElTolom'), findsOneWidget);
      expect(find.textContaining('деньги приходят сразу на её счёт'), findsOneWidget);
      expect(find.descendant(of: find.byType(Panel), matching: find.byType(TextField)), findsNothing);
      expect(find.text('Платежей пока нет'), findsOneWidget);
    });

    testWidgets('подключено: магазин, дата, тестовый режим, настройки в новой вкладке', (tester) async {
      server.link = FakeServer.on;
      await open(tester);
      final at = DateTime.utc(2026, 12, 25, 15).toLocal();
      expect(find.text('Подключено'), findsOneWidget);
      expect(find.text('Магазин в ElTolom'), findsOneWidget);
      expect(find.text('${at.day} декабря 2026, ${at.hour.toString().padLeft(2, '0')}:00'), findsOneWidget);
      expect(find.text('Тестовый режим: деньги не участвуют'), findsOneWidget);
      expect(find.text('Подключить ElTolom'), findsNothing);

      await tester.tap(find.text('Настройки в ElTolom'));
      expect(browser.tabs, ['https://eltolom.kg/cabinet/test/programs/7']);
      expect(browser.here, isEmpty);
    });

    for (final (bank, title, text) in const [
      (true, 'Подключено', 'принимает оплату'),
      (null, 'Подключено', 'Проверьте в настройках, что банк подключён'),
      (false, 'Проверьте банк в ElTolom', 'банк не подключён или не принял доступ'),
    ]) {
      testWidgets('банк в ElTolom: $bank', (tester) async {
        server.link = {...FakeServer.on, 'bank': bank};
        await open(tester);
        expect(find.text(title), findsOneWidget);
        expect(find.textContaining(text), findsOneWidget);
        expect(find.textContaining('принимает оплату'), bank == true ? findsOneWidget : findsNothing);
        await tester.tap(find.text('Настройки в ElTolom'));
        expect(browser.tabs, hasLength(1));
      });
    }

    testWidgets('настоящие платежи — без пометки про тестовый режим', (tester) async {
      server.link = {...FakeServer.on, 'test': false};
      await open(tester);
      expect(find.text('Подключено'), findsOneWidget);
      expect(find.textContaining('Тестовый режим'), findsNothing);
    });

    testWidgets('отключили на сайте ElTolom: та же кнопка снова', (tester) async {
      server.link = FakeServer.lost;
      await open(tester);
      expect(find.text('Подключение выключено в ElTolom'), findsOneWidget);
      await tester.tap(find.text('Подключить снова'));
      await tester.pump();
      expect(browser.here, ['https://eltolom.kg/connect?state=ovk']);
    });

    testWidgets('загрузка, сервер не отвечает, «Повторить» помогает', (tester) async {
      server.hold = Completer();
      await open(tester, settle: false);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      server.down = true;
      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Сервер не отвечает'), findsOneWidget);
      expect(find.text('Платежи из приложения'), findsNothing, reason: 'вторая такая же ошибка ни к чему');

      server.down = false;
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(find.text('Подключить ElTolom'), findsOneWidget);
    });

    testWidgets('нет входа на сервере: «Войти ещё раз» ведёт на экран входа', (tester) async {
      server.session = null;
      await open(tester);
      expect(find.text('Войдите ещё раз'), findsOneWidget);
      await tester.tap(find.text('Войти ещё раз'));
      await tester.pumpAndSettle();
      expect(find.text('Вход в кабинет службы'), findsOneWidget);
    });

    testWidgets('сервер отказал во входе — страница говорит почему', (tester) async {
      server.session = null;
      await pumpCabinet(tester, server: server, email: _jypar);
      cabinet(tester).read(serverSessionProvider).signIn('nobody@example.kg', '4815');
      cabinet(tester).read(routerProvider).go('/svc/pay');
      await tester.pumpAndSettle();
      expect(find.textContaining('Этой почты нет в списке'), findsOneWidget);
    });

    testWidgets('без сервера: спокойное объяснение и ни одного запроса', (tester) async {
      await pumpCabinet(tester, browser: browser, email: _jypar, route: '/svc/pay');
      expect(find.text('В этой демо-версии подключения нет'), findsOneWidget);
      expect(find.textContaining('https://app.eltolom.kg/admin/'), findsOneWidget);
      expect(find.text('Подключить ElTolom'), findsNothing);
      expect(find.text('Платежи из приложения'), findsNothing);
      await tester.tap(find.text('Открыть тот кабинет'));
      expect(browser.tabs, ['https://app.eltolom.kg/admin/']);
    });

    testWidgets('меню: «Приём оплаты» перед «Реквизиты» и не горит вместе с «Платежи и реестр»', (tester) async {
      await open(tester);
      double y(String label) => tester.getTopLeft(find.text(label).first).dy;
      expect(y('Приём оплаты'), lessThan(y('Реквизиты')));
      expect(find.widgetWithText(Material, 'Приём оплаты'), findsWidgets);

      Color? tile(String label) =>
          tester.widget<Text>(find.descendant(of: find.byType(ListView).first, matching: find.text(label))).style?.color;
      expect(tile('Приём оплаты'), Colors.white);
      expect(tile('Платежи и реестр'), isNot(Colors.white));
      cabinet(tester).read(routerProvider).go('/svc/payments');
      await tester.pumpAndSettle();
      expect(tile('Платежи и реестр'), Colors.white);
      expect(tile('Приём оплаты'), isNot(Colors.white));
    });
  });

  group('кнопка', () {
    testWidgets('открывает ElTolom в этой же вкладке; двойное нажатие — один запрос', (tester) async {
      await open(tester);
      // Оба нажатия до перерисовки: погасшая кнопка второе не остановит.
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.pumpAndSettle();
      expect(server.count(_connect), 1);
      expect(browser.here, ['https://eltolom.kg/connect?state=ovk']);
      expect(browser.tabs, isEmpty);

      // Страница ещё не сменилась — кнопка занята.
      await tester.tap(find.text('Открываем ElTolom…'));
      await tester.pumpAndSettle();
      expect(server.count(_connect), 1);
    });

    testWidgets('не получилось — сообщение, и можно нажать снова', (tester) async {
      await open(tester);
      server.down = true;
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.pumpAndSettle();
      expect(browser.here, isEmpty);
      expect(find.textContaining('Не получилось начать подключение'), findsOneWidget);
      expect(find.text('Сервер не отвечает'), findsOneWidget);

      server.down = false;
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.pumpAndSettle();
      expect(browser.here, hasLength(1));
    });

    testWidgets('ушли со страницы, пока сервер думал, — никуда не перекидываем', (tester) async {
      await open(tester);
      server.hold = Completer();
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.pump();
      cabinet(tester).read(routerProvider).go('/svc/settings');
      await tester.pumpAndSettle();
      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(browser.here, isEmpty);
    });
  });

  group('возврат с сайта ElTolom', () {
    const texts = {
      'ok': 'Готово, ElTolom подключён.',
      'cancelled': 'Вы отказались от подключения',
      'error': 'Подключить не получилось',
      'live': 'выберите тестовый режим',
    };

    for (final MapEntry(key: back, value: text) in texts.entries) {
      for (final (path, email, session) in [('/svc/pay', _jypar, 'ovk'), ('/adm/orgs/ovk', _admin, 'admin')]) {
        testWidgets('$path?eltolom=$back', (tester) async {
          server
            ..session = session
            ..link = back == 'ok' ? FakeServer.on : FakeServer.off;
          await open(tester, back: back, email: email, path: path);
          for (final t in texts.values) {
            expect(find.textContaining(t), t == text ? findsOneWidget : findsNothing);
          }
        });
      }
    }

    testWidgets('старый адрес из закладок не врёт', (tester) async {
      await open(tester, back: 'ok');
      expect(find.textContaining('Готово'), findsNothing, reason: 'на самом деле не подключено');
      server.link = FakeServer.on;
      cabinet(tester).invalidate(eltolomLinkProvider);
      cabinet(tester).read(routerProvider).go('/svc/pay?eltolom=error');
      await tester.pumpAndSettle();
      expect(find.text('Подключено'), findsOneWidget);
      expect(find.textContaining('не получилось'), findsNothing);
      cabinet(tester).read(routerProvider).go('/svc/pay?eltolom=чужое');
      await tester.pumpAndSettle();
      expect(find.text('Подключено'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('кнопкой «Назад»: кнопка снова живая', (tester) async {
      await open(tester);
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.pumpAndSettle();
      await _hideAndShow(tester);
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.pumpAndSettle();
      expect(server.count(_connect), 2);
    });
  });

  group('другие вкладки', () {
    testWidgets('выключили в ElTolom, вернулись сюда — видно сразу', (tester) async {
      server.link = FakeServer.on;
      await open(tester);
      expect(find.text('Подключено'), findsOneWidget);
      server.link = FakeServer.lost;
      await _hideAndShow(tester);
      expect(find.text('Подключение выключено в ElTolom'), findsOneWidget);
    });

    testWidgets('в соседней вкладке вошли от другой службы', (tester) async {
      server.session = 'sch5';
      await open(tester);
      expect(find.textContaining('вошли от другой службы'), findsOneWidget);
      expect(find.text('Подключить ElTolom'), findsNothing);
    });

    testWidgets('в соседней вкладке вышли, а здесь нажали кнопку', (tester) async {
      await open(tester);
      server.session = null;
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.pumpAndSettle();
      expect(browser.here, isEmpty);
      expect(find.text('Войдите ещё раз'), findsOneWidget);
    });
  });

  testWidgets('сотрудник другой службы подключает свою, а не Ошводоканал', (tester) async {
    server.session = 'sch5';
    await open(tester, email: 'buh@gimnaziya5.kg');
    expect(find.textContaining('Школа-гимназия №5'), findsWidgets);
    await tester.tap(find.text('Подключить ElTolom'));
    await tester.pump();
    expect(browser.here, ['https://eltolom.kg/connect?state=sch5']);
  });

  group('админ', () {
    testWidgets('на карточке службы тот же блок, без списка платежей', (tester) async {
      server
        ..session = 'admin'
        ..payments = [FakeServer.payment('261225-7F3A9C', 'paid')];
      await open(tester, email: _admin, path: '/adm/orgs/sch5');
      expect(find.text('Платежи из приложения'), findsNothing);
      expect(server.count('GET /api/cabinet/payments'), 0);
      await tester.tap(find.text('Подключить ElTolom'));
      await tester.pump();
      expect(browser.here, ['https://eltolom.kg/connect?state=sch5']);
    });

    testWidgets('без сервера карточка службы прежняя', (tester) async {
      await pumpCabinet(tester, email: _admin, route: '/adm/orgs/ovk');
      expect(find.text('Что увидят жители'), findsOneWidget);
      expect(find.textContaining('Подключить ElTolom'), findsNothing);
      expect(find.textContaining('демо-версии'), findsNothing);
    });

    for (final (query, seen) in const [('?eltolom=error', true), ('', false)]) {
      testWidgets('вернулись, а чья это служба, неизвестно: «$query»', (tester) async {
        server.session = 'admin';
        await open(tester, email: _admin, path: '/adm/orgs$query');
        expect(find.textContaining('Подключить не получилось'), seen ? findsOneWidget : findsNothing);
        expect(find.text('Службы пилота'), findsOneWidget);
      });
    }

    testWidgets('службы на сервере ещё нет', (tester) async {
      server
        ..session = 'admin'
        ..status = 404;
      await open(tester, email: _admin, path: '/adm/orgs/kid14');
      expect(find.text('Для этой службы оплата пока не открыта'), findsOneWidget);
    });
  });

  group('платежи из приложения', () {
    testWidgets('статусы словами, сумма, время по местным часам', (tester) async {
      server
        ..link = FakeServer.on
        ..payments = [
          FakeServer.payment('261225-000001', 'creating'),
          FakeServer.payment('261225-000002', 'waiting'),
          FakeServer.payment('261225-000003', 'paid', amount: 1487.5, test: false),
          FakeServer.payment('261225-000004', 'check'),
          FakeServer.payment('261225-000005', 'expired'),
          FakeServer.payment('261225-000006', 'failed'),
        ];
      await open(tester);
      expect(find.text('Ждёт оплаты'), findsNWidgets(2));
      for (final t in ['Оплачен', 'Проверьте', 'Срок вышел', 'Не создан']) {
        expect(find.text(t), findsOneWidget);
      }
      expect(find.text('261225-000003'), findsOneWidget);
      expect(find.text('31-00562'), findsNWidgets(6));
      expect(find.textContaining(RegExp(r'^1.487,50 сом$')), findsOneWidget);
      expect(find.text(dt(DateTime.utc(2026, 12, 25, 15).toLocal())), findsNWidgets(6));
      expect(find.text('тест'), findsNWidgets(5), reason: 'настоящий платёж не помечен');
    });

    testWidgets('видно, что именно проверить службе', (tester) async {
      server
        ..link = FakeServer.on
        ..payments = [
          FakeServer.payment('261225-000001', 'paid', reason: 'double_payment'),
          FakeServer.payment('261225-000002', 'check', reason: 'amount_mismatch'),
          FakeServer.payment('261225-000003', 'check', reason: 'paid_after_expiry'),
          FakeServer.payment('261225-000004', 'check', reason: 'новая причина'),
          FakeServer.payment('261225-000005', 'check', reason: 'double_payment'),
          FakeServer.payment('261225-000006', 'refunded'),
        ];
      await open(tester);
      expect(find.text('Оплачен дважды'), findsNWidgets(2));
      for (final t in ['Другая сумма', 'Оплачен после срока', 'Проверьте', 'Деньги вернули']) {
        expect(find.text(t), findsOneWidget);
      }
    });

    testWidgets('«Обновить» приносит новые', (tester) async {
      await open(tester);
      expect(find.text('Платежей пока нет'), findsOneWidget);
      server.payments = [FakeServer.payment('261225-7F3A9C', 'paid')];
      await tester.tap(find.text('Обновить'));
      await tester.pumpAndSettle();
      expect(find.text('261225-7F3A9C'), findsOneWidget);
      expect(find.text('Платежей пока нет'), findsNothing);
    });

    testWidgets('вход закончился, пока смотрели, — просим войти, а не показываем пустой список', (tester) async {
      await open(tester);
      server.session = null;
      await tester.tap(find.text('Обновить'));
      await tester.pumpAndSettle();
      expect(find.text('Войдите ещё раз'), findsOneWidget);
      expect(find.text('Платежей пока нет'), findsNothing);
    });

    testWidgets('настоящие платежи не попадают в демо-сводки', (tester) async {
      server.payments = [FakeServer.payment('261225-7F3A9C', 'paid')];
      await open(tester);
      expect(cabinet(tester).read(adminStoreProvider).payments.any((p) => p.receipt.contains('7F3A9C')), isFalse);
      expect(server.count(_link), 1);
    });
  });
}

/// Вкладку скрыли и показали снова.
Future<void> _hideAndShow(WidgetTester tester) async {
  for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pumpAndSettle();
}
