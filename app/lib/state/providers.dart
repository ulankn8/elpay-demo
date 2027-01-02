import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../core/analytics.dart';
import '../core/app_config.dart';
import '../core/cache/local_store.dart';
import '../core/clock.dart';
import '../core/ids.dart';
import '../core/links.dart';
import '../core/net/connectivity.dart';
import '../core/net/outbox.dart';
import '../core/platform.dart';
import '../core/prefs.dart';
import '../core/result.dart';
import '../core/token_store.dart';
import '../data/accounts_repository.dart';
import '../data/api/api_client.dart';
import '../data/api/eltolom_api.dart';
import '../data/api/http_api.dart';
import '../data/api/mock_api.dart';
import '../data/auth_repository.dart';
import '../data/bills_repository.dart';
import '../data/catalog_repository.dart';
import '../data/connect_rules.dart';
import '../data/models.dart';
import '../data/payments_repository.dart';
import '../data/profile_repository.dart';
import '../data/server_payments_repository.dart';
import '../data/stories_repository.dart';

/// Состояние разъехалось по файлам (bills, accounts, connect, catalog,
/// pending_pays, sync, app_state), а здесь остался только DI — и реэкспорт, чтобы
/// единственный импорт `state/providers.dart` у экранов не правился.
export 'accounts.dart';
export 'app_state.dart';
export 'bills.dart';
export 'catalog.dart';
export 'connect.dart';
export 'lock.dart';
export 'pending_pays.dart';
export 'push.dart';
export 'update.dart';
export 'sync.dart';

// ───────────────────────── окружение ─────────────────────────

/// Заполняется в main() — SharedPreferences читается один раз при старте.
final prefsProvider = Provider<AppPrefs>((ref) => throw UnimplementedError());

/// Локальный кэш: тоже создаётся в main() поверх тех же SharedPreferences.
/// В тестах подменяется на MemoryLocalStore.
final localStoreProvider = Provider<LocalStore>((ref) => throw UnimplementedError());

/// Токен входа в защищённом хранилище телефона. В тестах подменяется.
final tokenStoreProvider = Provider<TokenStore>((ref) => const TokenStore());

/// Сеть запросов входа. В тестах подменяется сервером в памяти.
final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Настройки сборки: демо или боевой API, включены ли платежи.
final configProvider = Provider<AppConfig>((ref) => AppConfig.current);

/// «Сейчас» одной строкой: тест подставляет фиксированные часы, и даты
/// перестают зависеть от дня запуска.
final clockProvider = Provider<Clock>((ref) => systemClock);

/// Генерация id и ключей идемпотентности.
final idGenProvider = Provider<IdGen>((ref) => DefaultIdGen(clock: ref.watch(clockProvider)));

/// Есть ли живая камера для QR. В вебе и тестах — нет: экран показывает
/// пример квитанции вместо видоискателя.
final cameraScanProvider = Provider<bool>((ref) => runsOnPhone);

/// Открыть ссылку во внешнем приложении: банк, страница оплаты.
/// В тестах подменяется — там открывать нечего.
final openLinkProvider = Provider<Future<bool> Function(String url)>((ref) => openExternal);

/// Правила подключения счёта: чистые и синхронные, без состояния.
final rulesProvider = Provider<ConnectRules>((ref) => const ConnectRules());

final analyticsProvider = Provider<Analytics>((ref) => const DebugAnalytics());

/// Состояние сети.
///
/// В демо переключается вручную — так показывают офлайн-сценарий.
/// В боевой сборке здесь должна встать реализация поверх connectivity_plus;
/// пока её НЕТ, и это честное ограничение: без сети приложение узнаёт
/// об этом по упавшему запросу, а не заранее (новый пакет в эту задачу
/// не входит).
final connectivityProvider = Provider<ConnectivityService>((ref) {
  final service = ManualConnectivity();
  ref.onDispose(service.dispose);
  return service;
});

/// Поток «есть сеть / нет сети». Отдаёт только изменения, поэтому для
/// текущего значения есть onlineNowProvider в state/sync.dart.
final isOnlineProvider = StreamProvider<bool>((ref) => ref.watch(connectivityProvider).changes);

/// Очередь отложенных операций. Разгружает её ровно один слушатель —
/// syncWatcherProvider в state/sync.dart.
final outboxProvider = Provider<Outbox>((ref) => Outbox(ref.watch(localStoreProvider)));

// ───────────────────────── источник данных ─────────────────────────

/// ЕДИНСТВЕННЫЙ ШОВ НА БЭКЕНД: подмена демо на бой — эта одна строка.
///
/// Демо-реализация держит своё состояние в том же LocalStore под своим
/// ключом, поэтому после перезапуска id не расходятся и отключение
/// не падает в notFound.
final apiProvider = Provider<ElTolomApi>((ref) {
  final config = ref.watch(configProvider);
  if (config.useMockData) {
    return MockElTolomApi(
      store: ref.watch(localStoreProvider),
      connectivity: ref.watch(connectivityProvider),
      clock: ref.watch(clockProvider),
    );
  }
  final client = ApiClient(config: config, tokenProvider: ref.watch(tokenStoreProvider).read);
  ref.onDispose(client.close);
  return HttpElTolomApi(client);
});

// ───────────────────────── репозитории ─────────────────────────

/// Вход: через сервер, если сборка его знает, иначе демонстрационный.
final authRepoProvider = Provider<AuthRepository>((ref) {
  final config = ref.watch(configProvider);
  if (!config.hasServer) return MockAuthRepository(clock: ref.watch(clockProvider), ids: ref.watch(idGenProvider));
  final tokens = ref.watch(tokenStoreProvider);
  final client = ApiClient(client: ref.watch(httpClientProvider), config: config, tokenProvider: tokens.read);
  return ServerAuthRepository(client, tokens);
});

/// Как сейчас можно войти. Ошибка — значение: повтор решает человек кнопкой.
final authInfoProvider = FutureProvider.autoDispose<Result<AuthInfo>>((ref) => ref.watch(authRepoProvider).info());

/// Оплата: заглушка в демо, сервер — с `PAYMENTS_ENABLED=true`.
///
/// Клиент здесь свой, а не из apiProvider: оплата бывает настоящей и поверх
/// демонстрационных счетов, когда HTTP-источника данных в сборке нет.
final paymentsRepoProvider = Provider<PaymentsRepository>((ref) {
  final config = ref.watch(configProvider);
  if (!config.paymentsEnabled) return StubPaymentsRepository(clock: ref.watch(clockProvider));
  final client = ApiClient(config: config);
  ref.onDispose(client.close);
  return ServerPaymentsRepository(client);
});

/// Деньги идут службе через приложение банка. Кошелька, карт и автоплатежа
/// в такой сборке нет, и экраны их не показывают.
final bankPayProvider = Provider<bool>((ref) => !ref.watch(paymentsRepoProvider).isStub);

final storiesRepoProvider = Provider<StoriesRepository>((ref) => MockStoriesRepository());

/// История, лента, афиша, билеты, семья, устройства и адреса.
final profileRepoProvider = Provider<ProfileRepository>((ref) => DefaultProfileRepository(
      api: ref.watch(apiProvider),
      store: ref.watch(localStoreProvider),
      outbox: ref.watch(outboxProvider),
      connectivity: ref.watch(connectivityProvider),
      clock: ref.watch(clockProvider),
    ));

final billsRepoProvider = Provider<BillsRepository>((ref) => DefaultBillsRepository(
      api: ref.watch(apiProvider),
      store: ref.watch(localStoreProvider),
      clock: ref.watch(clockProvider),
    ));

final accountsRepoProvider = Provider<AccountsRepository>((ref) => DefaultAccountsRepository(
      api: ref.watch(apiProvider),
      store: ref.watch(localStoreProvider),
      connectivity: ref.watch(connectivityProvider),
      outbox: ref.watch(outboxProvider),
      analytics: ref.watch(analyticsProvider),
      ids: ref.watch(idGenProvider),
      clock: ref.watch(clockProvider),
    ));

/// Каталог платежей.
///
/// БОЕВОЙ ИСТОЧНИК ВИДЕН ЗДЕСЬ, а не только в значении по умолчанию:
/// пока каталог брался из демо-набора, `GET /catalog` в сборке
/// `USE_MOCK=false` не вызывался никогда — поставщики, маски лицевых
/// счетов и способы оплаты оставались демонстрационными поверх живого
/// бэкенда, а маска демо-поставщика отбивала правильный номер ДО сети.
/// В демо источник не подменяем: его выбирает apiProvider, и
/// `MockElTolomApi` отдаёт тот же `Demo.catalog`.
final catalogRepoProvider = Provider<CatalogRepository>((ref) {
  final api = ref.watch(apiProvider);
  // Язык каталога: названия услуг приходят с сервера переведёнными,
  // поэтому берём выбранный язык, а не константу 'ru'. Читается один раз
  // при создании — каталог живёт 12 часов, и дёргать его на каждое
  // переключение языка незачем.
  final locale = ref.watch(prefsProvider).locale;
  return DefaultCatalogRepository(
    api: api,
    store: ref.watch(localStoreProvider),
    clock: ref.watch(clockProvider),
    locale: locale,
    source: ref.watch(configProvider).useMockData
        ? null
        : () => api.catalog(locale: locale),
  );
});
