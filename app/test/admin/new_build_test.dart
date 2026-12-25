import 'package:eltolom/admin/data/admin_store.dart';
import 'package:eltolom/admin/data/seed.dart';
import 'package:eltolom/admin/state/admin_state.dart';
import 'package:eltolom/admin/ui/admin_app.dart';
import 'package:eltolom/core/cache/local_store.dart';
import 'package:eltolom/core/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final seed = generateSeed();

class ReloadSpy extends FileGateway {
  int reloads = 0;
  @override
  void reload() => reloads++;
}

/// Вкладка кабинета открыта со старой сборкой — кабинет это замечает.
void main() {
  test('новая сборка — только другая опубликованная, и не при разработке', () {
    expect(isNewerBuild(running: 'a1-20261219', published: 'b2-20261220'), isTrue);
    expect(isNewerBuild(running: 'a1-20261219', published: 'a1-20261219'), isFalse);
    expect(isNewerBuild(running: 'a1-20261219', published: null), isFalse, reason: 'файл не прочитался');
    expect(isNewerBuild(running: 'a1-20261219', published: ' '), isFalse);
    expect(isNewerBuild(running: 'dev', published: 'b2'), isFalse);
  });

  for (final width in const [1440.0, 390.0]) {
    testWidgets('${width.toInt()} px: плашка «Вышла новая версия» и перезагрузка страницы', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = AdminStore(store: MemoryLocalStore(), clock: MovableClock(DateTime(2026, 11, 1)).clock, seed: seed);
      await store.signIn('jypar@oshvodokanal.kg', '4815');
      final spy = ReloadSpy();
      var published = 'old-1';
      await tester.pumpWidget(ProviderScope(
        overrides: [
          adminStoreProvider.overrideWithValue(store),
          fileGatewayProvider.overrideWithValue(spy),
          runningBuildProvider.overrideWithValue('old-1'),
          buildFetcherProvider.overrideWithValue(() async => published),
        ],
        child: const AdminApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('Вышла новая версия'), findsNothing);

      published = 'new-2';
      final container = ProviderScope.containerOf(tester.element(find.byType(AdminApp)));
      await container.read(newBuildProvider.notifier).check();
      await tester.pumpAndSettle();
      expect(find.textContaining('Вышла новая версия'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Обновить страницу'));
      expect(spy.reloads, 1);
      // Таймер проверки снят вместе с контейнером.
      await tester.pumpWidget(const SizedBox());
    });
  }
}
