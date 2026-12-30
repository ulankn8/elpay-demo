import 'dart:io';
import 'dart:ui' show CheckedState, PointerDeviceKind;

import 'package:eltolom/app.dart';
import 'package:eltolom/core/tokens.dart';
import 'package:eltolom/core/widgets.dart';
import 'package:eltolom/data/models.dart';
import 'package:eltolom/features/home/object_card.dart';
import 'package:eltolom/features/market/market_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/env.dart';
import 'support/fixtures.dart';
import 'support/widget_harness.dart';

/// Качество интерфейса, которое легко потерять незаметно: размер кнопок,
/// имена для читалки экрана, контраст, широкое окно и мышь.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// У тестового шрифта буквы вдвое шире: размеры и контраст он не проверяет.
  Future<void> loadMontserrat(WidgetTester tester) => tester.runAsync(() async {
        final loader = FontLoader('Montserrat');
        for (final weight in [400, 500, 600, 700]) {
          final bytes = File('assets/fonts/Montserrat-$weight.ttf').readAsBytesSync();
          loader.addFont(Future.value(ByteData.sublistView(bytes)));
        }
        await loader.load();
      });

  Future<ProviderContainer> openApp(
    WidgetTester tester, {
    Size size = const Size(393, 852),
    Session? session = testSession,
  }) async {
    final env = makeEnv();
    addTearDown(env.dispose);
    await loadMontserrat(tester);
    phoneSurface(tester, size: size);
    await tester.pumpWidget(
      ProviderScope(
        overrides: await env.overrides(session: session),
        child: const ElTolomApp(),
      ),
    );
    await settleData(tester);
    return ProviderScope.containerOf(tester.element(find.byType(ElTolomApp)));
  }

  Future<void> open(WidgetTester tester, ProviderContainer c, String path, [Object? extra]) async {
    c.read(routerProvider).push(path, extra: extra);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  group('Кнопки не меньше 48 точек, названы и читаемы', () {
    const paths = [
      '/payments', '/reports', '/profile', '/objects', '/addresses', '/family',
      '/security', '/devices', '/notifications', '/support', '/tariffs',
      '/market', '/tickets', '/notices', '/history', '/connect', '/personal',
    ];

    for (final path in paths) {
      testWidgets(path, (tester) async {
        final handle = tester.ensureSemantics();
        final c = await openApp(tester);
        await open(tester, c, path);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }

    testWidgets('счета объекта', (tester) async {
      final handle = tester.ensureSemantics();
      final c = await openApp(tester);
      await open(tester, c, '/object', 'o1');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('вход и код', (tester) async {
      final handle = tester.ensureSemantics();
      final c = await openApp(tester, session: null);
      for (final (path, extra) in [
        ('/login', null),
        ('/setup', null),
        ('/otp', (AuthMethod.phone, '+996 555 12 34 56')),
      ]) {
        await open(tester, c, path, extra);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      await tester.pumpWidget(const SizedBox());
      handle.dispose();
    });
  });

  group('Широкое окно', () {
    testWidgets('содержимое стоит колонкой, а не тянется во весь монитор', (tester) async {
      final c = await openApp(tester, size: const Size(1280, 800));
      await open(tester, c, '/history');
      final card = tester.getRect(find.byType(AppCard).first);
      expect(card.width, Brand.maxColumn);
      expect(card.center.dx, 640);
    });

    testWidgets('на телефоне поля прежние', (tester) async {
      final c = await openApp(tester);
      await open(tester, c, '/history');
      expect(tester.getRect(find.byType(AppCard).first).left, Brand.gutter);
    });

    testWidgets('второй объект открывается перетаскиванием мышью', (tester) async {
      await openApp(tester, size: const Size(1280, 800));
      final before = tester.getRect(find.byType(ObjectCard).first).left;
      await tester.drag(find.byType(PageView), const Offset(-500, 0), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final second = tester.widgetList<ObjectCard>(find.byType(ObjectCard)).last;
      expect(second.object.id, 'o2');
      expect(tester.getRect(find.byType(ObjectCard).last).left, lessThanOrEqualTo(before + 60));
    });
  });

  group('Просрочка', () {
    testWidgets('карточка объекта говорит о ней прямо', (tester) async {
      await pumpWidgetUnderTest(
        tester,
        ObjectCard(
          object: homeObject,
          bills: [charge(id: 'b1', due: DateTime(2026, 3, 20))],
          onPay: () {},
          now: DateTime(2026, 3, 21),
        ),
        scrollable: true,
      );
      expect(find.text('просрочено'), findsOneWidget);
    });

    testWidgets('в сам день срока и для оплаченного счёта — не просрочено', (tester) async {
      await pumpWidgetUnderTest(
        tester,
        ObjectCard(
          object: homeObject,
          bills: [
            charge(id: 'b1', due: DateTime(2026, 3, 20)),
            charge(id: 'b2', due: DateTime(2026, 3, 1), paid: true),
          ],
          onPay: () {},
          now: DateTime(2026, 3, 20, 18),
        ),
        scrollable: true,
      );
      expect(find.text('просрочено'), findsNothing);
      expect(find.text('срок 20 мар'), findsOneWidget);
    });
  });

  group('Компоненты', () {
    testWidgets('переключатель срабатывает от нажатия на строку', (tester) async {
      bool? value;
      await pumpWidgetUnderTest(
        tester,
        AppRow(title: 'Афиша', trailing: Switch(value: false, onChanged: (v) => value = v)),
      );
      await tester.tap(find.text('Афиша'));
      expect(value, isTrue);
    });

    testWidgets('выключенный переключатель на строку не отвечает', (tester) async {
      await pumpWidgetUnderTest(
        tester,
        const AppRow(title: 'Face ID', trailing: Switch(value: false, onChanged: null)),
      );
      expect(tester.widget<InkWell>(find.byType(InkWell).first).onTap, isNull);
    });

    testWidgets('галочка названа и сообщает, отмечена ли она', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpWidgetUnderTest(tester, Center(child: AppCheckbox(on: true, label: 'Водоканал', onTap: () {})));
      final node = tester.getSemantics(find.byType(AppCheckbox));
      expect(node.label, 'Водоканал');
      expect(node.flagsCollection.isChecked, CheckedState.isTrue);
      expect(tester.getSize(find.byType(AppCheckbox)), const Size(48, 48));
      handle.dispose();
    });

    testWidgets('у поля с подписью есть имя для читалки экрана', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpWidgetUnderTest(
        tester,
        const LabeledField(label: 'Фамилия и имя', child: TextField()),
      );
      final field = tester.getSemantics(find.bySemanticsLabel('Фамилия и имя'));
      expect(field.getSemanticsData().flagsCollection.isTextField, isTrue);
      handle.dispose();
    });

    testWidgets('из пустых билетов есть путь в афишу', (tester) async {
      final c = await openApp(tester);
      await open(tester, c, '/tickets');
      await tester.tap(find.text('Маркет и билеты').last);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.byType(MarketPage), findsOneWidget);
    });
  });
}
