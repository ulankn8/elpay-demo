import 'package:eltolom/core/device_auth.dart';
import 'package:eltolom/core/prefs.dart';
import 'package:eltolom/features/auth/lock_screen.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_riverpod/misc.dart' show Override;

import 'support/env.dart';
import 'support/fixtures.dart';
import 'support/widget_harness.dart';

/// Биометрия с заранее заданным ответом.
class FakeDeviceAuth implements DeviceAuth {
  FakeDeviceAuth({this.has = true, this.answer = DeviceAuthResult.ok});
  bool has;
  DeviceAuthResult answer;
  int asked = 0;

  @override
  Future<bool> available() async => has;

  @override
  Future<DeviceAuthResult> authenticate(String reason) async {
    asked++;
    return answer;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('код-пароль в настройках', () {
    test('хранится хэшем с солью, а не открытым текстом', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await AppPrefs.open();
      await prefs.setPin('2580');
      final sp = await SharedPreferences.getInstance();
      expect(sp.getKeys().map((k) => '${sp.get(k)}').any((v) => v.contains('2580')), isFalse);
      expect(prefs.hasPin, isTrue);
      expect(await prefs.checkPin('2580'), isTrue);
      expect(await prefs.checkPin('0000'), isFalse);
    });

    test('у двух устройств с одним PIN разные хэши', () async {
      SharedPreferences.setMockInitialValues({});
      final a = await AppPrefs.open();
      await a.setPin('1111');
      final first = (await SharedPreferences.getInstance()).getString('pin_hash');
      await a.setPin('1111');
      expect((await SharedPreferences.getInstance()).getString('pin_hash'), isNot(first));
    });

    test('открытый PIN прежней версии переписывается хэшем при первой проверке', () async {
      SharedPreferences.setMockInitialValues({'flutter.pin': '4321'});
      final prefs = await AppPrefs.open();
      expect(prefs.hasPin, isTrue);
      expect(await prefs.checkPin('4321'), isTrue);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString('pin'), isNull);
      expect(sp.getString('pin_hash'), isNotNull);
      expect(await prefs.checkPin('4321'), isTrue);
    });
  });

  group('замок', () {
    late TestEnv env;
    setUp(() => env = makeEnv());
    tearDown(() => env.dispose());

    Future<ProviderContainer> signedInWithPin({FakeDeviceAuth? bio}) async {
      final c = await env.container(
        session: testSession,
        extra: [if (bio != null) deviceAuthProvider.overrideWithValue(bio)],
      );
      await c.read(prefsProvider).setPin('2580');
      c.invalidate(securityProvider);
      return c;
    }

    test('при запуске с кодом-паролем приложение закрыто, верный код открывает', () async {
      final c = await signedInWithPin();
      expect(c.read(lockProvider), isTrue);
      expect(await c.read(lockProvider.notifier).checkPin('1111'), PinCheck.wrong);
      expect(c.read(lockProvider.notifier).attemptsLeft, 4);
      expect(await c.read(lockProvider.notifier).checkPin('2580'), PinCheck.ok);
      expect(c.read(lockProvider), isFalse);
      expect(c.read(lockProvider.notifier).attemptsLeft, 5, reason: 'удачный ввод сбрасывает счётчик');
    });

    test('без кода-пароля замка нет', () async {
      final c = await env.container(session: testSession);
      expect(c.read(lockProvider), isFalse);
    });

    test('пять ошибок подряд — выход из аккаунта, код сброшен', () async {
      final c = await signedInWithPin();
      final lock = c.read(lockProvider.notifier);
      for (var i = 0; i < 4; i++) {
        expect(await lock.checkPin('0000'), PinCheck.wrong);
      }
      expect(await lock.checkPin('0000'), PinCheck.signedOut);
      expect(c.read(sessionProvider), isNull);
      expect(c.read(prefsProvider).hasPin, isFalse);
      expect(c.read(lockProvider), isFalse);
    });

    test('счётчик ошибок переживает перезапуск — перебор не обнуляется закрытием', () async {
      final c = await signedInWithPin();
      await c.read(lockProvider.notifier).checkPin('0000');
      await c.read(lockProvider.notifier).checkPin('0000');
      expect(c.read(prefsProvider).pinFails, 2);
    });

    test('минута в фоне закрывает снова, полминуты — нет', () async {
      final c = await signedInWithPin();
      final lock = c.read(lockProvider.notifier);
      await lock.checkPin('2580');

      lock.paused();
      env.clock.advance(const Duration(seconds: 30));
      lock.resumed();
      expect(c.read(lockProvider), isFalse);

      lock.paused();
      env.clock.advance(const Duration(minutes: 2));
      lock.resumed();
      expect(c.read(lockProvider), isTrue);
    });

    test('Face ID открывает замок, если включён; выключен — не предлагается', () async {
      final bio = FakeDeviceAuth();
      final c = await signedInWithPin(bio: bio);
      final lock = c.read(lockProvider.notifier);
      expect(await lock.biometricsReady(), isTrue);
      expect(await lock.unlockWithBiometrics('Войти'), DeviceAuthResult.ok);
      expect(c.read(lockProvider), isFalse);

      await c.read(securityProvider.notifier).setBiometrics(false);
      expect(await lock.biometricsReady(), isFalse);
    });

    test('отмена в окне Face ID оставляет замок', () async {
      final c = await signedInWithPin(bio: FakeDeviceAuth(answer: DeviceAuthResult.cancelled));
      expect(await c.read(lockProvider.notifier).unlockWithBiometrics('Войти'), DeviceAuthResult.cancelled);
      expect(c.read(lockProvider), isTrue);
    });
  });

  testWidgets('экран замка: под ним приложение не рисуется, четыре цифры открывают', (tester) async {
    final env = makeEnv();
    addTearDown(env.dispose);
    late List<Override> overrides;
    await tester.runAsync(() async {
      overrides = await env.overrides(session: testSession);
    });
    await pumpWidgetUnderTest(tester, const LockGate(child: Text('Суммы и адреса')),
        overrides: [...overrides], wrapInScaffold: false);
    final container = ProviderScope.containerOf(tester.element(find.byType(LockGate)));
    await tester.runAsync(() => container.read(prefsProvider).setPin('2580'));
    container.invalidate(lockProvider);
    await tester.pump();
    await tester.pump();
    expect(find.text('Суммы и адреса'), findsNothing);
    expect(find.byType(LockScreen), findsOneWidget);

    for (final d in ['1', '1', '1', '1']) {
      await tester.tap(find.text(d).last);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Осталось попыток: 4'), findsOneWidget);

    for (final d in ['2', '5', '8', '0']) {
      await tester.tap(find.text(d).last);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byType(LockScreen), findsNothing);
    expect(find.text('Суммы и адреса'), findsOneWidget);
  });
}
