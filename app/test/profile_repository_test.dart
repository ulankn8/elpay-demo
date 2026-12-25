import 'package:eltolom/data/models.dart';
import 'package:eltolom/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/env.dart';
import 'support/fixtures.dart';

/// Семья, адреса, устройства, лента и история: правки сохраняются,
/// доходят до сервера и не теряются без сети.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnv env;
  setUp(() => env = makeEnv());
  tearDown(() => env.dispose());

  Future<ProviderContainer> app(TestEnv e) async {
    final c = await e.container(session: testSession);
    // Списки стартуют из кэша и в следующей микрозадаче идут к источнику.
    c.read(familyProvider);
    c.read(addressesProvider);
    c.read(devicesProvider);
    c.read(noticesProvider);
    c.read(historyProvider);
    c.read(eventsProvider);
    await pumpEventQueue();
    return c;
  }

  test('первый запуск: списки приходят из источника, а не из Demo в состоянии', () async {
    final c = await app(env);
    expect(c.read(familyProvider), isNotEmpty);
    expect(c.read(devicesProvider).where((d) => d.current), hasLength(1));
    expect(c.read(noticesProvider), isNotEmpty);
    expect(c.read(eventsProvider), isNotEmpty);
    expect(c.read(historyProvider), isNotEmpty);
  });

  test('новый участник семьи доходит до сервера и переживает перезапуск', () async {
    final c = await app(env);
    c.read(familyProvider.notifier).add(const FamilyMember(id: 'f-new', name: 'Айбек', phone: '+996 555 00 11 22', role: 'Сын'));
    await pumpEventQueue();
    expect((await env.api.family()).map((m) => m.id), contains('f-new'));

    final again = await app(env.restart());
    expect(again.read(familyProvider).map((m) => m.id), contains('f-new'));
  });

  test('без сети адрес удаляется сразу на экране, а на сервер уходит, когда сеть вернулась', () async {
    final c = await app(env);
    env.offline();
    c.read(addressesProvider.notifier).remove('a2');
    await pumpEventQueue();
    expect(c.read(addressesProvider).map((a) => a.id), isNot(contains('a2')));
    expect(c.read(outboxProvider).items.map((i) => i.kind), contains('profile.address.remove'));

    // Пока правка в очереди, ответ сервера список не перетирает.
    env.online();
    await c.read(addressesProvider.notifier).refresh();
    expect(c.read(addressesProvider).map((a) => a.id), isNot(contains('a2')));

    expect(await c.read(profileRepoProvider).flushOutbox(), 1);
    expect((await env.api.addresses()).map((a) => a.id), isNot(contains('a2')));
    expect(c.read(outboxProvider).items, isEmpty);
  });

  test('прочитанное уведомление остаётся прочитанным после перезапуска', () async {
    final c = await app(env);
    final first = c.read(noticesProvider).firstWhere((n) => !n.read);
    c.read(noticesProvider.notifier).read(first.id);
    await pumpEventQueue();
    final again = await app(env.restart());
    expect(again.read(noticesProvider).firstWhere((n) => n.id == first.id).read, isTrue);
  });

  test('платёж с телефона не пропадает из истории, пока сервер о нём не знает', () async {
    final c = await app(env);
    final p = Payment(
      id: 'pay-local-1',
      title: 'Ошводоканал',
      amount: 205,
      date: env.clock(),
      cat: 'water',
      methodId: 'wallet',
      receiptNo: 'EP-1',
    );
    c.read(historyProvider.notifier).add([p]);
    await c.read(historyProvider.notifier).refresh();
    expect(c.read(historyProvider).first.id, 'pay-local-1');
  });

  test('выход с других устройств снимает все чужие сеансы на сервере', () async {
    final c = await app(env);
    c.read(devicesProvider.notifier).revokeOthers();
    await pumpEventQueue();
    final left = await env.api.devices();
    expect(left, hasLength(1));
    expect(left.single.current, isTrue);
  });

  test('чужая операция в очереди не теряет попытки при разгрузке счетов', () async {
    final c = await app(env);
    env.offline();
    c.read(familyProvider.notifier).remove(c.read(familyProvider).first.id);
    await pumpEventQueue();
    env.online();
    for (var i = 0; i < 7; i++) {
      await c.read(accountsRepoProvider).flushOutbox();
    }
    final item = c.read(outboxProvider).items.single;
    expect(item.attempts, 0, reason: 'разгрузка счетов не должна засчитывать чужие операции');
  });
}
