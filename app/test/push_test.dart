import 'dart:async';

import 'package:eltolom/core/push.dart';
import 'package:eltolom/data/api/mock_api.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/env.dart';
import 'support/fixtures.dart';

class FakePush implements PushService {
  FakePush({this.allowed = true});
  bool allowed;
  int asked = 0;
  final _messages = StreamController<PushMessage>.broadcast();

  @override
  String get platform => 'android';

  @override
  Future<bool> requestPermission() async {
    asked++;
    return allowed;
  }

  @override
  Future<String?> token() async => 'fcm-token-1';

  @override
  Stream<PushMessage> get messages => _messages.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnv env;
  setUp(() => env = makeEnv());
  tearDown(() => env.dispose());

  MockElTolomApi mock() => env.api;

  test('вошёл — телефон зарегистрирован на сервере с языком; вышел — снят', () async {
    final push = FakePush();
    final c = await env.container(session: testSession, extra: [pushServiceProvider.overrideWithValue(push)]);
    c.read(pushWatcherProvider);
    await pumpEventQueue();
    expect(mock().pushDevices.keys, ['fcm-token-1']);
    expect(mock().pushDevices['fcm-token-1']!.platform, 'android');
    expect(mock().pushDevices['fcm-token-1']!.locale, 'ru');

    await c.read(signOutEverywhereProvider)();
    expect(mock().pushDevices, isEmpty, reason: 'push прежнего пользователя не должны приходить на этот телефон');
  });

  test('уведомления не разрешили — телефон не регистрируется и вход не ломается', () async {
    final c = await env.container(session: testSession, extra: [pushServiceProvider.overrideWithValue(FakePush(allowed: false))]);
    c.read(pushWatcherProvider);
    await pumpEventQueue();
    expect(mock().pushDevices, isEmpty);
    expect(c.read(sessionProvider), isNotNull);
  });

  test('без Firebase (NoPushService) разрешение даже не спрашивается', () async {
    final c = await env.container(session: testSession);
    c.read(pushWatcherProvider);
    await pumpEventQueue();
    expect(mock().pushDevices, isEmpty);
  });
}
