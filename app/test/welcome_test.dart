import 'package:eltolom/core/glow.dart';
import 'package:eltolom/features/auth/welcome_page.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/env.dart';
import 'support/widget_harness.dart';

/// Первый экран: летящие счета и свечение из витрины.
void main() {
  Future<void> open(WidgetTester tester, {Size size = const Size(393, 852), double text = 1, bool calm = false}) async {
    final env = makeEnv();
    addTearDown(env.dispose);
    final overrides = await env.overrides();
    await pumpWidgetUnderTest(
      tester,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), disableAnimations: calm),
          child: const WelcomePage(),
        ),
      ),
      overrides: overrides,
      wrapInScaffold: false,
    );
    phoneSurface(tester, size: size);
    await tester.pump();
  }

  for (final (size, text) in const [(Size(393, 852), 1.0), (Size(320, 568), 1.0), (Size(320, 568), 2.0), (Size(844, 390), 1.0)]) {
    testWidgets('умещается: ${size.width.toInt()}×${size.height.toInt()}, шрифт ×$text', (tester) async {
      await open(tester, size: size, text: text);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      expect(find.text('Начать').hitTestable(), findsOneWidget);
      expect(find.text('Водоканал'), findsOneWidget);
    });
  }

  testWidgets('на компьютере картинка держит ширину телефона', (tester) async {
    await open(tester, size: const Size(1440, 900));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    final art = tester.getRect(find.byType(Glow).first);
    expect(art.width, lessThanOrEqualTo(440));
    expect(art.center.dx, closeTo(720, 1));
    expect(tester.getSize(find.byType(FilledButton)).width, lessThanOrEqualTo(440));
  });

  testWidgets('невысокое широкое окно: свечение не обрезано по краю колонки', (tester) async {
    await open(tester, size: const Size(844, 390));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getSize(find.byType(SingleChildScrollView)).width, 844);
    expect(tester.getRect(find.byType(Glow).first).center.dx, closeTo(422, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('счета летят, но не вечно', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 2));
    final before = tester.getTopLeft(find.text('Водоканал'));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getTopLeft(find.text('Водоканал')), isNot(before));
    // pumpAndSettle ждёт конца всех анимаций: вечная уронила бы тест.
    expect(await tester.pumpAndSettle(const Duration(seconds: 1)), lessThan(60));
  });

  testWidgets('«уменьшить движение»: всё сразу на месте и стоит', (tester) async {
    await open(tester, calm: true);
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.byType(Glow), findsOneWidget);
    expect(find.text('Все платежи дома\u00A0— в\u00A0одном приложении').hitTestable(), findsOneWidget);
  });

  testWidgets('язык меняется до входа, и читалкой экрана тоже', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await tester.pump(const Duration(seconds: 2));
    String locale() => ProviderScope.containerOf(tester.element(find.byType(WelcomePage))).read(settingsProvider).locale.languageCode;

    await tester.tap(find.text('KY'));
    await tester.pump();
    expect(locale(), 'ky');
    expect(tester.getSemantics(find.bySemanticsLabel('Кыргызча')), isSemantics(isSelected: true, isButton: true));

    tester.semantics.tap(find.semantics.byLabel('Русский'));
    await tester.pump();
    expect(locale(), 'ru');
    handle.dispose();
  });

  testWidgets('картинка со счетами читалке не мешает', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(find.bySemanticsLabel(RegExp('Водоканал')), findsNothing);
    handle.dispose();
  });
}
