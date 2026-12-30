import 'dart:async';
import 'dart:convert';

import 'package:eltolom/admin/data/admin_store.dart';
import 'package:eltolom/admin/data/seed.dart';
import 'package:eltolom/admin/state/admin_state.dart';
import 'package:eltolom/admin/state/server_state.dart';
import 'package:eltolom/admin/ui/admin_app.dart';
import 'package:eltolom/core/cache/local_store.dart';
import 'package:eltolom/core/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _seed = generateSeed();

/// Сервер кабинета из server/README.md, только в памяти. Помнит вход, как
/// настоящий: один на весь «браузер», поэтому [session] меняют и тесты про
/// соседнюю вкладку.
class FakeServer {
  FakeServer({this.link = off, this.payments = const []});

  static const off = <String, Object?>{'org': 'ovk', 'status': 'off', 'bank': null, 'shop': null, 'test': null, 'cabinetUrl': null, 'connectedAt': null};
  static const on = <String, Object?>{
    'org': 'ovk',
    'status': 'on',
    'bank': true,
    'shop': 'Ошводоканал',
    'test': true,
    'cabinetUrl': 'https://eltolom.kg/cabinet/test/programs/7',
    'connectedAt': '2026-12-25T15:00:00Z',
  };
  static final lost = <String, Object?>{...on, 'status': 'lost'};

  static Map<String, Object?> payment(String no, String status, {num amount = 205.0, bool test = true, String? reason}) => {
    'receiptNo': no,
    'account': '31-00562',
    'amount': amount,
    'status': status,
    'reason': reason,
    'test': test,
    'createdAt': '2026-12-25T15:00:00Z',
    'paidAt': null,
  };

  Map<String, Object?> link;
  List<Map<String, Object?>> payments;

  /// Кто вошёл: id службы, 'admin' или null.
  String? session;

  /// Связи нет вообще / сервер отвечает этим кодом на всё.
  bool down = false;
  int? status;

  /// Незавершённый ответ: пока не выполнен, сервер молчит.
  Completer<void>? hold;

  /// «POST /api/cabinet/login» и так далее, по порядку.
  final calls = <String>[];
  final bodies = <String>[];

  int count(String call) => calls.where((c) => c == call).length;

  late final http.Client client = MockClient((r) async {
    calls.add('${r.method} ${r.url.path}');
    bodies.add(r.body);
    await hold?.future;
    if (down) throw http.ClientException('нет связи');
    if (status case final code?) return http.Response('<html>', code);
    final path = r.url.path.replaceFirst('/api/cabinet/', '');
    if (path == 'login') {
      final email = (jsonDecode(r.body) as Map<String, dynamic>)['email'] as String;
      session = switch (email.split('@').last) {
        'oshvodokanal.kg' => 'ovk',
        'gimnaziya5.kg' => 'sch5',
        'eltolom.example' => 'admin',
        _ => null,
      };
      return session == null ? _json({'field': 'email', 'message': 'Этой почты нет в списке'}, 400) : _json({'org': session, 'admin': session == 'admin'});
    }
    if (path == 'logout') {
      session = null;
      return _json({});
    }
    if (session == null) return _json({'message': 'нужен вход'}, 401);
    final org = r.url.queryParameters['org'];
    if (session != 'admin' && session != org) return _json({'message': 'чужая служба'}, 403);
    return switch (path) {
      'eltolom' => _json(link),
      'eltolom/connect' => _json({'url': 'https://eltolom.kg/connect?state=$org'}),
      'payments' => _json({'items': payments}),
      _ => _json({'message': 'нет такого адреса'}, 404),
    };
  });

  static http.Response _json(Object body, [int code = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: {'content-type': 'application/json'});
}

/// Браузер без браузера: куда кабинет собрался перейти.
class FakeBrowser extends FileGateway {
  final here = <String>[];
  final tabs = <String>[];
  @override
  void openHere(String url) => here.add(url);
  @override
  void openTab(String url) => tabs.add(url);
}

/// Кабинет целиком, с сервером или без. [email] — кто уже вошёл в кабинет
/// в этом браузере; null — открыт экран входа.
Future<AdminStore> pumpCabinet(
  WidgetTester tester, {
  FakeServer? server,
  FakeBrowser? browser,
  String? email,
  String? route,
  Size size = const Size(1440, 900),
  double textScale = 1,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final store = AdminStore(store: MemoryLocalStore(), clock: MovableClock(DateTime(2026, 11, 1)).clock, seed: _seed);
  if (email != null) await store.signIn(email, '4815');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        adminStoreProvider.overrideWithValue(store),
        fileGatewayProvider.overrideWithValue(browser ?? FakeBrowser()),
        apiBaseUrlProvider.overrideWithValue(server == null ? '' : 'https://app.eltolom.kg/api'),
        httpClientProvider.overrideWith((ref) => server?.client ?? (throw StateError('без сервера в сеть не ходим'))),
      ],
      child: const AdminApp(),
    ),
  );
  await tester.pumpAndSettle();
  // Крупный шрифт — уже на нужной странице: кабинет открывается на обзоре,
  // а тест проверяет не его.
  if (route != null) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    cabinet(tester).read(routerProvider).go(route);
    // Пока сервер молчит, крутится индикатор, и «успокоиться» экран не может.
    settle ? await tester.pumpAndSettle() : await tester.pump(const Duration(milliseconds: 100));
  }
  return store;
}

ProviderContainer cabinet(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(AdminApp)));
