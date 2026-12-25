import 'dart:convert';
import 'dart:io';

import 'package:eltolom/core/cache/local_store.dart';
import 'package:eltolom/core/update_platform.dart';
import 'package:eltolom/data/app_update.dart';
import 'package:eltolom/data/update_repository.dart';
import 'package:eltolom/features/update/update_gate.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/env.dart';
import 'support/widget_harness.dart';

/// Обновления: правила, файл версий и то, что видит человек.
void main() {
  AppVersion v(String s) => AppVersion.tryParse(s)!;

  UpdateManifest manifest({String latest = '1.2.0', String min = '1.0.0'}) => UpdateManifest.fromJson({
        'latest': latest,
        'minSupported': min,
        'stores': {'android': 'https://play.google.com/store/apps/details?id=kg.eltolom.app', 'ios': ''},
        'releases': [
          {
            'version': latest,
            'notes': {
              'ru': ['Оплата по QR'],
              'ky': ['QR менен төлөө'],
            },
          },
        ],
      })!;

  group('версии и решение', () {
    test('версии сравниваются числами, а не строкой', () {
      expect(v('1.10.0') > v('1.9.0'), isTrue);
      expect(v('1.2') == v('1.2.0'), isTrue);
      expect(v('1.2.3+45'), v('1.2.3'));
      expect(AppVersion.tryParse('бета'), isNull);
    });

    test('свежая версия — ничего; новее есть — мягко; ниже обязательной — обязательно', () {
      expect(decideUpdate(current: v('1.2.0'), manifest: manifest()), isA<NoUpdate>());
      expect(decideUpdate(current: v('1.1.0'), manifest: manifest()), isA<SoftUpdate>());
      expect((decideUpdate(current: v('1.1.0'), manifest: manifest()) as SoftUpdate).notes!.forLocale('ky'), ['QR менен төлөө']);
      expect(decideUpdate(current: v('0.9.0'), manifest: manifest()), isA<ForceUpdate>());
      expect(decideUpdate(current: v('1.1.0'), manifest: null), isA<NoUpdate>(), reason: 'файл не прочитался — не мешаем');
    });

    test('закрытая плашка не возвращается, но следующая версия напомнит снова', () {
      expect(decideUpdate(current: v('1.1.0'), manifest: manifest(), skipped: v('1.2.0')), isA<NoUpdate>());
      expect(decideUpdate(current: v('1.1.0'), manifest: manifest(latest: '1.3.0'), skipped: v('1.2.0')), isA<SoftUpdate>());
      expect(decideUpdate(current: v('0.9.0'), manifest: manifest(), skipped: v('1.2.0')), isA<ForceUpdate>(),
          reason: 'обязательное обновление «Позже» не отменяет');
    });

    test('опечатка: обязательная выше последней — не запираем всех', () {
      final m = manifest(latest: '1.2.0', min: '2.0.0');
      expect(m.minSupported, v('1.2.0'));
      expect(decideUpdate(current: v('1.2.0'), manifest: m), isA<NoUpdate>());
    });

    test('«Что нового» — только после обновления и только если есть описание', () {
      expect(whatsNew(current: v('1.2.0'), lastSeen: v('1.1.0'), manifest: manifest())?.version, v('1.2.0'));
      expect(whatsNew(current: v('1.2.0'), lastSeen: null, manifest: manifest()), isNull, reason: 'новая установка');
      expect(whatsNew(current: v('1.2.0'), lastSeen: v('1.2.0'), manifest: manifest()), isNull);
      expect(whatsNew(current: v('1.1.5'), lastSeen: v('1.1.0'), manifest: manifest()), isNull, reason: 'нет описания версии');
    });

    test('файл версий на сайте разбирается', () {
      final raw = File('../app-version.json').readAsStringSync();
      final m = UpdateManifest.fromJson(jsonDecode(raw) as Map<String, dynamic>)!;
      expect(m.latest < m.minSupported, isFalse);
      expect(m.notesFor(m.latest)!.forLocale('ky'), isNotEmpty);
      expect(m.stores['ios'], isNull, reason: 'пустая ссылка не считается ссылкой');
    });
  });

  group('файл версий', () {
    test('читается, сохраняется и выручает без сети', () async {
      final store = MemoryLocalStore();
      var online = true;
      final client = MockClient((req) async {
        expect(req.url.queryParameters['t'], isNotNull, reason: 'кэш сайта обходим меткой времени');
        if (!online) throw const SocketException('нет сети');
        return http.Response.bytes(utf8.encode(jsonEncode(manifest().toJson())), 200);
      });
      final repo = HttpUpdateRepository(url: 'https://example.kg/app-version.json', store: store, client: client);
      expect(repo.cached(), isNull);
      expect((await repo.fetch())!.latest, v('1.2.0'));
      online = false;
      expect(await repo.fetch(), isNull);
      expect(repo.cached()!.latest, v('1.2.0'));
    });
  });

  group('что видит человек', () {
    late TestEnv env;
    setUp(() => env = makeEnv());
    tearDown(() => env.dispose());

    Future<void> pump(WidgetTester tester, {required String current, required UpdateManifest m, FakeUpdatePlatform? platform}) async {
      late List<Override> overrides;
      await tester.runAsync(() async => overrides = await env.overrides());
      await pumpWidgetUnderTest(
        tester,
        const UpdateGate(child: Scaffold(body: Text('Главная'))),
        overrides: [
          ...overrides,
          updatePlatformProvider.overrideWithValue(platform ?? FakeUpdatePlatform(current)),
          updateRepoProvider.overrideWithValue(FakeUpdateRepository(m)),
        ],
        wrapInScaffold: false,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('ниже обязательной версии приложение закрыто экраном «Обновите»', (tester) async {
      final platform = FakeUpdatePlatform('0.9.0');
      await pump(tester, current: '0.9.0', m: manifest(), platform: platform);
      expect(find.byType(ForceUpdateScreen), findsOneWidget);
      expect(find.text('Главная'), findsNothing);
      await tester.tap(find.text('Обновить'));
      await tester.pumpAndSettle();
      expect(platform.playImmediate, isTrue, reason: 'на Android — сразу через Google Play');
      expect(platform.opened, ['https://play.google.com/store/apps/details?id=kg.eltolom.app']);
    });

    testWidgets('новая версия — плашка с изменениями, «Позже» убирает её', (tester) async {
      await pump(tester, current: '1.1.0', m: manifest());
      expect(find.text('Главная'), findsOneWidget);
      expect(find.text('Доступна версия 1.2.0'), findsOneWidget);
      expect(find.textContaining('Оплата по QR'), findsOneWidget);
      await tester.tap(find.text('Позже'));
      await tester.pumpAndSettle();
      expect(find.text('Доступна версия 1.2.0'), findsNothing);
    });

    testWidgets('после обновления один раз показывается «Что нового»', (tester) async {
      final repo = FakeUpdateRepository(manifest())..seen = AppVersion.tryParse('1.1.0');
      late List<Override> overrides;
      await tester.runAsync(() async => overrides = await env.overrides());
      await pumpWidgetUnderTest(
        tester,
        const UpdateGate(child: Scaffold(body: Text('Главная'))),
        overrides: [...overrides, updatePlatformProvider.overrideWithValue(FakeUpdatePlatform('1.2.0')), updateRepoProvider.overrideWithValue(repo)],
        wrapInScaffold: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('Что нового в версии 1.2.0'), findsOneWidget);
      expect(repo.seen, AppVersion.tryParse('1.2.0'), reason: 'в следующий раз не покажем');
      await tester.tap(find.text('Понятно'));
      await tester.pumpAndSettle();
      expect(find.text('Что нового в версии 1.2.0'), findsNothing);
    });
  });
}

class FakeUpdatePlatform implements UpdatePlatform {
  FakeUpdatePlatform(this.version);
  final String version;
  bool? playImmediate;
  final opened = <String>[];

  @override
  String get platform => 'android';
  @override
  Future<String> currentVersion() async => version;
  @override
  Future<bool> playUpdate({required bool immediate}) async {
    playImmediate = immediate;
    return false; // как APK не из Google Play — дальше открывается магазин
  }

  @override
  Future<bool> openUrl(String url) async {
    opened.add(url);
    return true;
  }
}

class FakeUpdateRepository implements UpdateRepository {
  FakeUpdateRepository(this.manifest);
  final UpdateManifest manifest;
  AppVersion? skip, seen;

  @override
  UpdateManifest? cached() => null;
  @override
  Future<UpdateManifest?> fetch() async => manifest;
  @override
  AppVersion? skipped() => skip;
  @override
  Future<void> setSkipped(AppVersion v) async => skip = v;
  @override
  AppVersion? lastSeen() => seen;
  @override
  Future<void> setLastSeen(AppVersion v) async => seen = v;
}
