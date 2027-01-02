import 'dart:async';
import 'dart:convert';

import 'package:eltolom/app.dart';
import 'package:eltolom/core/app_config.dart';
import 'package:eltolom/core/cache/local_store.dart';
import 'package:eltolom/core/prefs.dart';
import 'package:eltolom/core/token_store.dart';
import 'package:eltolom/data/models.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/widget_harness.dart';

/// Вход жителя через сервер: раздел «Вход жителя» из server/README.md.
class AuthServer {
  /// Общий код демонстрации; null — вход настоящий, подходит [sms].
  String? demoCode;
  String sms = '204816';
  List<String> methods = ['phone', 'email'];
  bool down = false;

  /// Чем ответить на следующий запрос: путь → (код, тело).
  final refuse = <String, (int, Map<String, Object?>)>{};

  final tokens = <String>{};
  final calls = <String>[];
  final bodies = <Object?>[];
  String phone = '';
  bool deleted = false;

  late final client = MockClient((r) async {
    final call = '${r.method} ${r.url.path.replaceFirst('/api/auth', '')}';
    calls.add(call);
    final body = r.body.isEmpty ? null : jsonDecode(r.body);
    bodies.add(body);
    if (down) throw http.ClientException('нет связи');
    if (refuse.remove(call) case (final code, final answer)) return _json(answer, code);
    final token = r.headers['authorization']?.replaceFirst('Bearer ', '');
    if (call == 'GET ') return _json({'demoCode': demoCode, 'methods': methods, 'codeLength': (demoCode ?? sms).length});
    if (call == 'POST /code') return _json({});
    if (call == 'POST /login' || call == 'POST /contact') {
      final b = body as Map<String, dynamic>;
      if (call == 'POST /contact' && !tokens.contains(token)) return _json({}, 401);
      if (b['code'] != (demoCode ?? sms)) return _json({'field': 'code', 'message': 'Код не подошёл'}, 400);
      if (b['method'] == 'phone') phone = (b['to'] as String).replaceAll(' ', '');
      final person = {'id': '7', 'phone': phone, 'email': null, 'telegram': null};
      if (call == 'POST /contact') return _json(person);
      tokens.add('t${tokens.length + 1}');
      return _json({'token': tokens.last, 'person': person, 'demo': demoCode != null});
    }
    if (call == 'POST /logout') {
      (body as Map)['others'] == true ? tokens.removeWhere((t) => t != token) : tokens.remove(token);
      return _json({});
    }
    if (!tokens.contains(token)) return _json({}, 401);
    if (call == 'DELETE /me') deleted = tokens.remove(token);
    return _json({'id': '7'});
  });

  static http.Response _json(Object body, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), code);
}

class MemoryTokens implements TokenStore {
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
}

void main() {
  late AuthServer server;
  late MemoryTokens tokens;
  setUp(() {
    server = AuthServer();
    tokens = MemoryTokens();
  });

  const old = Session(id: 'u-1', name: 'Прежний', phone: '+996 555 00 00 00', method: AuthMethod.phone);

  Future<ProviderContainer> open(WidgetTester tester, {Session? session, Size size = const Size(393, 852)}) async {
    SharedPreferences.setMockInitialValues({
      if (session != null) ...{'session': jsonEncode(session.toJson()), 'onboarded': true},
    });
    phoneSurface(tester, size: size);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(AppPrefs(await SharedPreferences.getInstance())),
        localStoreProvider.overrideWithValue(MemoryLocalStore()),
        tokenStoreProvider.overrideWithValue(tokens),
        httpClientProvider.overrideWithValue(server.client),
        configProvider.overrideWithValue(const AppConfig(
          apiBaseUrl: 'https://app.test/api',
          useMockData: true,
          paymentsEnabled: false,
          requestTimeout: Duration(seconds: 5),
          verboseLogs: false,
        )),
      ],
      child: const ElTolomApp(),
    ));
    await settleData(tester);
    return ProviderScope.containerOf(tester.element(find.byType(ElTolomApp)));
  }

  Future<ProviderContainer> toLogin(WidgetTester tester, {Size size = const Size(393, 852)}) async {
    final c = await open(tester, size: size);
    c.read(routerProvider).go('/login');
    await settleData(tester);
    return c;
  }

  Future<void> ask(WidgetTester tester, [String number = '700112233']) async {
    await tester.enterText(find.byType(TextField), number);
    await tester.tap(find.text('Получить код'));
    await settleData(tester, steps: 2);
  }

  Future<void> type(WidgetTester tester, String code) async {
    await tester.enterText(find.byType(TextField), code);
    await settleData(tester, steps: 2);
  }

  /// Снять экраны с часами, чтобы таймер кода не пережил тест.
  Future<void> done(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('настоящий вход: код из SMS, имя спрашиваем, токен — в защищённом хранилище', (tester) async {
    final c = await toLogin(tester);
    expect(find.text('Telegram'), findsNothing, reason: 'бота для входа ещё нет');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty, reason: 'чужого номера не подставляем');
    await ask(tester);
    expect(server.bodies.last, {'method': 'phone', 'to': '+996 700 11 22 33'});
    expect(find.textContaining('4815'), findsNothing);
    await type(tester, server.sms);

    expect(tokens.token, 't1');
    expect(c.read(sessionProvider)!.phone, '+996 700 11 22 33');
    expect(c.read(prefsProvider).sessionJson, isNot(contains('t1')));

    expect(find.text('Давайте познакомимся'), findsOneWidget);
    await tester.tap(find.text('Готово, открыть ElTolom'));
    await tester.pump();
    expect(find.text('Напишите, как к вам обращаться'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Асанов Бек');
    await tester.tap(find.text('Готово, открыть ElTolom'));
    await settleData(tester);
    expect(find.text('Салам, Бек'), findsOneWidget);
    await done(tester);
  });

  testWidgets('4815 в настоящем режиме не подходит', (tester) async {
    server.sms = '2048';
    final c = await toLogin(tester);
    await ask(tester);
    await type(tester, '4815');
    expect(find.text('Неверный код'), findsOneWidget);
    expect((c.read(sessionProvider), tokens.token), (null, null));
    await done(tester);
  });

  testWidgets('демонстрация на сервере: подсказка, пример номера и прежний текст ошибки', (tester) async {
    server
      ..demoCode = '4815'
      ..methods = ['phone', 'email', 'telegram'];
    await toLogin(tester);
    expect(find.text('Telegram'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '555 12 34 56');
    await ask(tester);
    await type(tester, '0000');
    expect(find.text('Неверный код. В демо это 4815'), findsOneWidget);
    await tester.tap(find.text('Вставить'));
    await settleData(tester, steps: 2);
    expect(tokens.token, 't1');
    await done(tester);
  });

  testWidgets('устаревший код: новый можно попросить сразу', (tester) async {
    await toLogin(tester);
    await ask(tester);
    server.refuse['POST /login'] = (400, {'field': 'old', 'message': 'устарел'});
    await type(tester, '111111');
    expect(find.text('Код устарел. Запросите новый'), findsOneWidget);
    await tester.tap(find.text('Отправить код ещё раз'));
    await settleData(tester, steps: 1);
    expect(server.calls.where((c) => c == 'POST /code'), hasLength(2));
    expect(find.textContaining('Отправить повторно через'), findsOneWidget);
    await done(tester);
  });

  for (final (name, code, body, text) in <(String, int, Map<String, Object?>, String)>[
    ('слишком часто', 429, {'field': 'wait', 'message': '', 'value': 130}, 'Слишком часто. Попробуйте через 3 мин'),
    ('SMS не ушла', 409, {'field': 'send', 'message': ''}, 'Не удалось отправить код. Попробуйте позже'),
    ('номер не тот', 400, {'field': 'to', 'message': ''}, 'Нужно 9 цифр после +996'),
    ('сервер упал', 500, {}, 'Сервер не ответил'),
  ]) {
    testWidgets('код не отправлен: $name', (tester) async {
      await toLogin(tester);
      server.refuse['POST /code'] = (code, body);
      await ask(tester);
      expect(find.text(text), findsOneWidget);
      expect(find.text('Введите код'), findsNothing);
      await done(tester);
    });
  }

  testWidgets('нет связи — повторить; войти нечем — так и говорим', (tester) async {
    server.down = true;
    await toLogin(tester);
    expect(find.text('Нет связи с сервером'), findsOneWidget);
    expect(find.text('Получить код'), findsNothing);
    server
      ..down = false
      ..methods = [];
    await tester.tap(find.text('Повторить'));
    await settleData(tester);
    expect(find.text('Вход временно закрыт. Попробуйте позже'), findsOneWidget);
    server.methods = ['email', 'face'];
    await tester.tap(find.text('Повторить'));
    await settleData(tester);
    expect(find.text('Электронная почта'), findsOneWidget, reason: 'незнакомый способ пропускаем');
    expect(find.text('Телефон'), findsNothing);
    await done(tester);
  });

  testWidgets('шесть клеток кода помещаются на узком экране', (tester) async {
    await toLogin(tester, size: const Size(320, 640));
    await ask(tester);
    expect(tester.takeException(), isNull);
    await done(tester);
  });

  group('при запуске', () {
    testWidgets('вход по общему коду из прежней сборки закрывается', (tester) async {
      final c = await open(tester, session: old);
      expect(c.read(sessionProvider), isNull);
      await done(tester);
    });

    testWidgets('живой вход остаётся', (tester) async {
      server.tokens.add(tokens.token = 't1');
      final c = await open(tester, session: old);
      expect(c.read(sessionProvider)?.id, 'u-1');
      await done(tester);
    });

    testWidgets('нет связи — не выгоняем', (tester) async {
      tokens.token = 't1';
      server.down = true;
      final c = await open(tester, session: old);
      expect(c.read(sessionProvider)?.id, 'u-1');
      await done(tester);
    });
  });

  group('вошёл', () {
    Future<ProviderContainer> signedIn(WidgetTester tester) async {
      server.tokens.addAll([tokens.token = 't1', 't2']);
      return open(tester, session: old);
    }

    testWidgets('выход: телефон забывает токен сам, даже без связи', (tester) async {
      final c = await signedIn(tester);
      await c.read(signOutEverywhereProvider)();
      await settleData(tester, steps: 2);
      expect(tokens.token, isNull);
      expect(server.tokens, {'t2'});

      tokens.token = 't2';
      server.down = true;
      await c.read(signOutEverywhereProvider)();
      await settleData(tester, steps: 2);
      expect(tokens.token, isNull);
      await done(tester);
    });

    testWidgets('«выйти на всех устройствах» закрывает остальные входы', (tester) async {
      final c = await signedIn(tester);
      expect((await c.read(authRepoProvider).signOutOthers()).isOk, isTrue);
      expect(server.tokens, {'t1'});
      await done(tester);
    });

    testWidgets('удаление аккаунта: без связи не притворяемся, что удалили', (tester) async {
      final c = await signedIn(tester);
      c.read(routerProvider).go('/profile');
      await settleData(tester);
      Future<void> delete() async {
        await tester.scrollUntilVisible(find.text('Удалить аккаунт'), 300, scrollable: find.byType(Scrollable).first);
        await tester.tap(find.text('Удалить аккаунт'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Удалить аккаунт').last);
        await settleData(tester);
      }

      server.down = true;
      await delete();
      expect(c.read(sessionProvider), isNotNull);
      server.down = false;
      await delete();
      expect((server.deleted, c.read(sessionProvider)), (true, null));
      await done(tester);
    });

    testWidgets('смена номера: код уходит на новый, 4815 не подходит', (tester) async {
      final c = await signedIn(tester);
      unawaited(c.read(routerProvider).push('/personal'));
      await settleData(tester);
      await tester.ensureVisible(find.text('Сменить номер'));
      await tester.tap(find.text('Сменить номер'));
      await settleData(tester);
      final sheet = find.byType(BottomSheet);
      Finder field(int i) => find.descendant(of: sheet, matching: find.byType(TextField)).at(i);

      await tester.enterText(field(0), '700445566');
      await tester.tap(find.text('Получить код'));
      await settleData(tester, steps: 2);
      expect(server.bodies.last, {'method': 'phone', 'to': '+996 700 44 55 66'});
      expect(find.textContaining('4815'), findsNothing);

      Future<void> save(String code) async {
        await tester.enterText(field(1), code);
        await tester.tap(find.descendant(of: sheet, matching: find.text('Сохранить')));
        await settleData(tester, steps: 2);
      }

      await save('4815');
      expect(find.text('Неверный код'), findsOneWidget);
      expect(c.read(sessionProvider)!.phone, old.phone);
      server.refuse['POST /contact'] = (409, {'field': 'taken', 'message': ''});
      await save(server.sms);
      expect(find.text('Этот номер уже у другого профиля'), findsOneWidget);
      await save(server.sms);
      expect(c.read(sessionProvider)!.phone, '+996 700 44 55 66');
      await done(tester);
    });
  });
}
