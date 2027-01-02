import 'package:eltolom/admin/state/admin_state.dart';
import 'package:eltolom/admin/ui/admin_app.dart';
import 'package:eltolom/admin/ui/kit.dart' show Grid;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

const _boss = 'boss@eltolom.kg';
const _jypar = 'jypar@oshvodokanal.kg';

/// Настоящий вход в кабинет: код приходит письмом, доступ открывает сервер.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer()
    ..demoCode = null
    ..staff[_boss] = (null, 'Админ ElTolom')
    ..staff[_jypar] = ('ovk', 'Жыпар Турсунова'));

  Future<void> ask(WidgetTester tester, String email) async {
    await tester.enterText(find.byType(TextField).first, email);
    await tester.tap(find.text('Получить код'));
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String email) async {
    await pumpCabinet(tester, server: server);
    await ask(tester, email);
    await tester.enterText(find.byType(TextField).at(1), server.mailed);
    await tester.pumpAndSettle();
  }

  Future<void> go(WidgetTester tester, String path) async {
    cabinet(tester).read(routerProvider).go(path);
    await tester.pumpAndSettle();
  }

  testWidgets('экран не называет код и не предлагает чужих входов', (tester) async {
    await pumpCabinet(tester, server: server);
    expect(find.text('ДЕМО-ВХОД'), findsNothing);
    await ask(tester, _jypar);
    expect(find.textContaining('4815'), findsNothing);
    expect(find.textContaining('Код отправлен на $_jypar'), findsOneWidget);
    expect(find.textContaining('Жыпар'), findsNothing, reason: 'имя до входа не раскрываем');
  });

  testWidgets('код 4815 не пускает даже почту из примеров', (tester) async {
    final store = await pumpCabinet(tester, server: server);
    await ask(tester, 'bakyt@oshvodokanal.kg');
    expect(find.text('У этой почты нет доступа к кабинету'), findsOneWidget);
    await cabinet(tester).read(actionsProvider).signIn('bakyt@oshvodokanal.kg', '4815');
    await cabinet(tester).read(actionsProvider).signIn(_jypar, '4815');
    expect(store.session, isNull);
  });

  testWidgets('сотрудник вошёл: в списке люди с сервера, а не примеры', (tester) async {
    await enter(tester, _jypar);
    expect(find.text('Начислено за сентябрь'), findsOneWidget);
    await go(tester, '/svc/staff');
    expect(find.text('Сотрудники · 1'), findsOneWidget);
    expect(find.text('bakyt@oshvodokanal.kg'), findsNothing);
  });

  Future<void> invite(WidgetTester tester, String name, String email) async {
    await go(tester, '/svc/staff');
    await tester.tap(find.text('Пригласить'));
    await tester.pumpAndSettle();
    final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(fields.first, name);
    await tester.enterText(fields.last, email);
    await tester.tap(find.widgetWithText(FilledButton, 'Пригласить').last);
    await tester.pumpAndSettle();
  }

  testWidgets('пригласить и закрыть доступ — на сервере', (tester) async {
    await enter(tester, _jypar);
    await invite(tester, 'Асель Маматова', 'asel@oshvodokanal.kg');
    expect(server.staff['asel@oshvodokanal.kg'], ('ovk', 'Асель Маматова'));
    expect(find.text('Сотрудники · 2'), findsOneWidget);

    await tester.tap(find.text('Закрыть доступ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Закрыть доступ').last);
    await tester.pumpAndSettle();
    expect(server.staff.keys, [_boss, _jypar]);
    expect(find.text('Сотрудники · 1'), findsOneWidget);
  });

  for (final width in const [1100.0, 1280.0, 1440.0]) {
    testWidgets('«Закрыть доступ» видно целиком на ${width.toInt()} px', (tester) async {
      server.staff['asel@oshvodokanal.kg'] = ('ovk', 'Асель Маматова');
      await pumpCabinet(tester, server: server, size: Size(width, 900));
      await ask(tester, _jypar);
      await tester.enterText(find.byType(TextField).at(1), server.mailed);
      await tester.pumpAndSettle();
      await go(tester, '/svc/staff');
      final grid = tester.getRect(find.ancestor(of: find.text('asel@oshvodokanal.kg'), matching: find.byType(Grid)));
      expect(tester.getRect(find.widgetWithText(TextButton, 'Закрыть доступ')).right, lessThanOrEqualTo(grid.right));
    });
  }

  testWidgets('письмо не ушло — так и говорим', (tester) async {
    server.mailWorks = false;
    await enter(tester, _jypar);
    await invite(tester, 'Асель', 'asel@oshvodokanal.kg');
    expect(find.textContaining('письмо не ушло'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('отказ сервера виден в окне приглашения, связи нет — тоже', (tester) async {
    await enter(tester, _jypar);
    await invite(tester, 'Двойник', _jypar);
    expect(find.text('У этой почты уже есть доступ'), findsOneWidget);
    server.down = true;
    await tester.tap(find.widgetWithText(FilledButton, 'Пригласить').last);
    await tester.pumpAndSettle();
    expect(find.text('Сервер не отвечает. Попробуйте ещё раз'), findsOneWidget);
    expect(server.staff, hasLength(2));
  });

  testWidgets('админ попадает к службам', (tester) async {
    await enter(tester, _boss);
    expect(find.text('Службы пилота'), findsOneWidget);
    expect(cabinet(tester).read(adminStoreProvider).session!.name, 'Админ ElTolom');
  });

  group('подключение службы', () {
    Future<void> remind(WidgetTester tester) async {
      await go(tester, '/adm/orgs/ovk');
      await tester.ensureVisible(find.text('Первый файл абонентов'));
      await tester.tap(find.text('Первый файл абонентов'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Напомнить сотруднику'));
      await tester.tap(find.text('Напомнить сотруднику'));
      await tester.pumpAndSettle();
    }

    int sent() => server.count('POST /api/cabinet/staff');

    testWidgets('«Напомнить» шлёт письмо ещё раз', (tester) async {
      server.waiting.add(_jypar);
      await enter(tester, _boss);
      await remind(tester);
      expect(sent(), 1);
      expect(find.text('Приглашение отправлено ещё раз'), findsOneWidget);
    });

    testWidgets('письмо не ушло — не говорим, что отправили', (tester) async {
      server
        ..waiting.add(_jypar)
        ..mailWorks = false;
      await enter(tester, _boss);
      await remind(tester);
      expect(find.text('Приглашение отправлено ещё раз'), findsNothing);
      expect(find.textContaining('письмо не ушло'), findsOneWidget);
    });

    testWidgets('напоминать некому', (tester) async {
      await enter(tester, _boss);
      await remind(tester);
      expect(find.text('Все сотрудники уже входили в кабинет'), findsOneWidget);
      server.staff.remove(_jypar);
      await cabinet(tester).read(actionsProvider).syncStaff();
      await tester.pumpAndSettle();
      expect(find.textContaining('пока никого'), findsOneWidget);
      expect(sent(), 0);
    });
  });

  testWidgets('прежний вход по общему коду при запуске закрывается', (tester) async {
    final store = await pumpCabinet(tester, server: server, email: _jypar);
    expect(store.session, isNull);
    expect(find.text('Вход в кабинет службы'), findsOneWidget);
  });

  testWidgets('нет связи при запуске — открытый кабинет не закрываем', (tester) async {
    server.down = true;
    final store = await pumpCabinet(tester, server: server, email: _jypar);
    expect(store.session, isNotNull);
  });
}
