import 'dart:async';

import 'package:eltolom/admin/data/admin_store.dart';
import 'package:eltolom/admin/data/seed.dart';
import 'package:eltolom/admin/state/admin_state.dart';
import 'package:eltolom/admin/ui/admin_app.dart';
import 'package:eltolom/core/cache/local_store.dart';
import 'package:eltolom/core/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

final seed = generateSeed();

/// Каждый экран кабинета на ноутбуке, в узком окне, на планшете и на
/// телефоне — без переполнений.
/// В релизной веб-сборке Flutter их не рисует, и обрезанный текст молча
/// пропадает; ловим это здесь.
void main() {
  const service = [
    '/svc/overview', '/svc/subscribers', '/svc/subscribers?open=31-00562', '/svc/subscribers?open=new',
    '/svc/subscribers?f=debt', '/svc/charges', '/svc/import', '/svc/import?kind=charges', '/svc/import/journal',
    '/svc/payments', '/svc/payments?export=1', '/svc/notify', '/svc/staff', '/svc/api', '/svc/pay', '/svc/settings',
  ];
  const admin = ['/adm/orgs', '/adm/orgs/sch5', '/adm/unmatched', '/adm/audit'];

  for (final width in const [1440.0, 1100.0, 768.0, 390.0]) {
    for (final (email, routes) in [('jypar@oshvodokanal.kg', service), ('a.kadyrov@eltolom.example', admin)]) {
      for (final route in routes) {
        testWidgets('${width.toInt()} px · $route', (tester) async {
          tester.view.physicalSize = Size(width, width < 800 ? 844 : 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final store = AdminStore(store: MemoryLocalStore(), clock: MovableClock(DateTime(2026, 11, 1)).clock, seed: seed);
          await store.signIn(email, '4815');
          await tester.pumpWidget(ProviderScope(
            overrides: [adminStoreProvider.overrideWithValue(store)],
            child: const AdminApp(),
          ));
          await tester.pumpAndSettle();
          final container = ProviderScope.containerOf(tester.element(find.byType(AdminApp)));
          container.read(routerProvider).go(route);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Страница не найдена'), findsNothing);
        });
      }
    }
  }

  // «Приём оплаты» и карточка службы с сервером: каждое состояние, каждое
  // сообщение после возврата, и на телефоне — ещё с крупным шрифтом.
  final statuses = ['creating', 'waiting', 'paid', 'check', 'expired', 'failed', 'refunded'];
  final payments = [for (final (i, s) in statuses.indexed) FakeServer.payment('261225-7F3A9$i', s, amount: 1234567.89)];
  final long = {...FakeServer.on, 'shop': 'Муниципальное предприятие «Ошводоканал» города Ош'};
  final states = <(String, FakeServer? Function(), String?)>[
    ('без сервера', () => null, null),
    ('загрузка', () => FakeServer()..hold = Completer(), null),
    ('сервер не отвечает', () => FakeServer()..down = true, 'error'),
    ('службы нет на сервере', () => FakeServer()..status = 404, null),
    ('нет входа', () => FakeServer()..session = null, null),
    ('чужой вход', () => FakeServer()..session = 'saima', null),
    ('не подключено', FakeServer.new, null),
    ('отказался', FakeServer.new, 'cancelled'),
    ('не получилось', FakeServer.new, 'error'),
    ('настоящие платежи', FakeServer.new, 'live'),
    ('подключено', () => FakeServer(link: long, payments: payments), 'ok'),
    ('выключено', () => FakeServer(link: FakeServer.lost, payments: payments), null),
  ];
  for (final (width, scale) in const [(1440.0, 1.0), (1100.0, 1.0), (768.0, 1.0), (390.0, 1.0), (360.0, 1.0), (360.0, 1.5), (360.0, 2.0)]) {
    for (final (email, session, route) in [('jypar@oshvodokanal.kg', 'ovk', '/svc/pay'), ('a.kadyrov@eltolom.example', 'admin', '/adm/orgs/ovk')]) {
      for (final (name, make, back) in states) {
        testWidgets('${width.toInt()} px, шрифт ×$scale · $route · $name', (tester) async {
          final server = make();
          if (name != 'нет входа' && name != 'чужой вход') server?.session = session;
          final hold = server?.hold;
          await pumpCabinet(
            tester,
            server: server,
            email: email,
            route: back == null ? route : '$route?eltolom=$back',
            size: Size(width, width < 800 ? 844 : 900),
            textScale: scale,
            settle: hold == null,
          );
          expect(tester.takeException(), isNull);
          expect(find.text('Страница не найдена'), findsNothing);
          if (hold == null) return;
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          hold.complete();
          await tester.pumpAndSettle();
        });
      }
    }
  }

  for (final width in const [1440.0, 390.0]) {
    testWidgets('${width.toInt()} px · вход', (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = AdminStore(store: MemoryLocalStore(), clock: MovableClock(DateTime(2026, 11, 1)).clock, seed: seed);
      await tester.pumpWidget(ProviderScope(overrides: [adminStoreProvider.overrideWithValue(store)], child: const AdminApp()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Получить код'), findsOneWidget);
    });
  }
}
