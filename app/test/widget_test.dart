import 'package:eltolom/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/env.dart';
import 'support/widget_harness.dart';

/// Первый запуск: приложение целиком, от `ElTolomApp` и маршрутизатора.
///
/// Стенд (`makeEnv`) вместо ручной сборки SharedPreferences и хранилища:
/// часы фиксированные, демо-бэкенд без задержки, сессии нет — ровно то,
/// что видит человек, открывший приложение впервые.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Первый запуск показывает приветствие и вход', (tester) async {
    final env = makeEnv();
    addTearDown(env.dispose);
    // Экран телефона здесь НЕ ставим: этот тест про маршруты и тексты,
    // а размер экрана ставит последний тест файла — он и проверяет, что
    // вёрстка входа на 393 px умещается.

    await tester.pumpWidget(
      ProviderScope(
        // Без session: пользователь ещё не входил, и redirect обязан
        // увести его на приветствие с любого маршрута.
        overrides: await env.overrides(),
        child: const ElTolomApp(),
      ),
    );
    await settleData(tester);

    expect(find.text('Начать'), findsOneWidget);
    expect(find.text('У меня уже есть аккаунт'), findsOneWidget);

    await tester.tap(find.text('Начать'));
    await settleData(tester);

    // Три способа входа: телефон, почта, Telegram.
    expect(find.text('Телефон'), findsOneWidget);
    expect(find.text('Почта'), findsOneWidget);
    expect(find.text('Telegram'), findsOneWidget);
    expect(find.text('Получить код'), findsOneWidget);
  });

  testWidgets('Без входа защищённый маршрут не открывается', (tester) async {
    final env = makeEnv();
    addTearDown(env.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: await env.overrides(),
        child: const ElTolomApp(),
      ),
    );
    await settleData(tester);

    // Главная подождёт: без сессии redirect возвращает на приветствие,
    // и это проверяется здесь, а не в голове читающего app.dart.
    expect(find.text('Начать'), findsOneWidget);
    expect(find.textContaining('Салам'), findsNothing);
  });

  // Отдельная группа, потому что экран телефона ставится только здесь:
  // остальные тесты файла идут на размере по умолчанию.
  group('Вёрстка входа на телефоне', () {
    testWidgets('Выбор способа входа умещается на экране телефона',
        (tester) async {
      final env = makeEnv();
      addTearDown(env.dispose);
      phoneSurface(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: await env.overrides(),
          child: const ElTolomApp(),
        ),
      );
      await settleData(tester);
      await tester.tap(find.text('Начать'));
      await settleData(tester);

      expect(find.text('Telegram'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
