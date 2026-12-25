import 'dart:io';

import 'package:eltolom/app.dart';
import 'package:eltolom/features/home/object_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/env.dart';
import 'support/fixtures.dart';
import 'support/widget_harness.dart';

/// Главная и вкладка «Платежи» — приложение целиком, после входа.
///
/// Стенд (`makeEnv`) даёт фиксированные часы, хранилище в памяти и
/// демо-бэкенд без задержки: прогон перестал ждать по 420 мс на каждый
/// запрос, а даты в начислениях не зависят от дня запуска.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Настоящий шрифт: у тестового буквы вдвое шире, и размеры он не проверяет.
  Future<void> loadMontserrat(WidgetTester tester) => tester.runAsync(() async {
        final loader = FontLoader('Montserrat');
        for (final file in Directory('assets/fonts').listSync().whereType<File>()) {
          if (file.path.contains('Montserrat')) {
            loader.addFont(file.readAsBytes().then((bytes) => ByteData.sublistView(bytes)));
          }
        }
        await loader.load();
      });

  /// Запустить приложение вошедшим пользователем.
  Future<TestEnv> openApp(WidgetTester tester) async {
    final env = makeEnv();
    addTearDown(env.dispose);
    phoneSurface(tester);

    await tester.pumpWidget(
      ProviderScope(
        overrides: await env.overrides(session: testSession),
        child: const ElTolomApp(),
      ),
    );
    await settleData(tester);
    return env;
  }

  testWidgets('После входа главная показывает сторисы, объекты и «Новую оплату»',
      (tester) async {
    await openApp(tester);

    expect(find.textContaining('Салам'), findsOneWidget);
    // сторисы: первая карточка ленты
    expect(find.textContaining('Завтра'), findsWidgets);
    // карточка объекта с кнопкой «Оплатить»
    expect(find.text('Дом'), findsOneWidget);
    expect(find.text('Оплатить'), findsWidgets);
    expect(find.text('Новая оплата'), findsOneWidget);

    // Нижняя навигация — четыре раздела.
    for (final tab in ['Главная', 'Платежи', 'Отчёты', 'Профиль']) {
      expect(find.text(tab), findsOneWidget);
    }
  });

  for (final width in const [320.0, 360.0, 393.0]) {
    for (final font in const [1.0, 1.15, 1.3, 1.5, 2.0]) {
      testWidgets('Карточка дома: «Оплатить» на месте, ширина ${width.toInt()}, шрифт ×$font', (tester) async {
        await loadMontserrat(tester);
        tester.platformDispatcher.textScaleFactorTestValue = font;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final env = makeEnv();
        addTearDown(env.dispose);
        phoneSurface(tester, size: Size(width, 1600));
        final overrides = await env.overrides(session: testSession);
        final broken = <String>[];
        final report = FlutterError.onError;
        FlutterError.onError = (details) => broken.add('$details');
        await tester.pumpWidget(ProviderScope(overrides: overrides, child: const ElTolomApp()));
        await settleData(tester);
        FlutterError.onError = report;
        // Соседние блоки главной этот тест не проверяет.
        expect(broken.where((e) => e.contains('object_card.dart')), isEmpty);

        final card = find.ancestor(of: find.text('Дом'), matching: find.byType(ObjectCard));
        final pay = find.descendant(of: card, matching: find.text('Оплатить'));
        expect(tester.getRect(card).bottom, greaterThan(tester.getRect(pay).bottom + 16));
        expect(pay.hitTestable(), findsOneWidget);
      });
    }
  }

  testWidgets('Главная не печатает сырые исключения вместо данных',
      (tester) async {
    await openApp(tester);

    // Единственным показом ошибки на главной когда-то был Text('$e') —
    // пользователь читал «AppFailure(network): нет связи».
    expect(find.textContaining('AppFailure'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Вкладка «Платежи» открывает кошелёк и разделы', (tester) async {
    await openApp(tester);

    await tester.tap(find.text('Платежи'));
    await settleData(tester);

    expect(find.text('Кошелёк ElTolom'), findsWidgets);
    expect(find.text('История платежей'), findsWidgets);
    expect(find.text('Способы оплаты'), findsOneWidget);
  });
}
