import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// ProviderOrFamily объявлен в misc.dart, а не в основном экспорте пакета.
import 'package:flutter_riverpod/misc.dart';

import '../core/cache/local_store.dart';
import '../core/failure.dart';
import '../core/logger.dart';
import '../core/result.dart';
import '../data/models.dart';
import '../data/profile_repository.dart';
import 'providers.dart';

// ───────────────────────── настройки ─────────────────────────

@immutable
class Settings {
  const Settings({required this.locale, required this.themeMode});
  final Locale locale;
  final ThemeMode themeMode;

  Settings copyWith({Locale? locale, ThemeMode? themeMode}) =>
      Settings(locale: locale ?? this.locale, themeMode: themeMode ?? this.themeMode);
}

class SettingsNotifier extends Notifier<Settings> {
  @override
  Settings build() {
    final p = ref.read(prefsProvider);
    return Settings(
      locale: Locale(p.locale),
      themeMode: switch (p.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
    );
  }

  Future<void> setLocale(String code) async {
    await ref.read(prefsProvider).setLocale(code);
    state = state.copyWith(locale: Locale(code));
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await ref.read(prefsProvider).setThemeMode(mode.name);
    state = state.copyWith(themeMode: mode);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, Settings>(SettingsNotifier.new);

// ───────────────────────── сессия ─────────────────────────

class SessionNotifier extends Notifier<Session?> {
  @override
  Session? build() {
    final raw = ref.read(prefsProvider).sessionJson;
    if (raw == null) return null;
    try {
      return Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> signIn(Session s) async {
    await ref.read(prefsProvider).setSession(jsonEncode(s.toJson()));
    state = s;
  }

  Future<void> update(Session s) => signIn(s);

  /// Выход только из сессии. Данные предыдущего пользователя чистит
  /// [signOutEverywhere] — звать надо его, а не этот метод.
  Future<void> signOut() async {
    await ref.read(prefsProvider).setSession(null);
    state = null;
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, Session?>(SessionNotifier.new);

// ───────────────────────── способ оплаты ─────────────────────────

/// Выбранный способ оплаты, общий для всех экранов оплаты.
class PayMethodNotifier extends Notifier<String> {
  @override
  String build() => 'visa';
  void select(String id) => state = id;
}

final payMethodProvider = NotifierProvider<PayMethodNotifier, String>(PayMethodNotifier.new);

// ───────────────────────── кошелёк ─────────────────────────

/// Баланс кошелька ElTolom. Настоящие списания появятся вместе со шлюзом,
/// сейчас — локальное состояние демо.
class WalletNotifier extends Notifier<double> {
  @override
  double build() => 1240;

  void topUp(double v) => state = state + v;
  void spend(double v) => state = (state - v).clamp(0, double.infinity);
}

final walletProvider = NotifierProvider<WalletNotifier, double>(WalletNotifier.new);

// ───────────────────────── история платежей ─────────────────────────

/// История платежей. Хранится локально: квитанция открывается ТОЛЬКО
/// отсюда (`/receipt` зовут history_page и reports_page), поэтому без
/// записи в хранилище начисление оставалось «оплачено», а квитанции
/// по нему после перезапуска не было нигде.
class HistoryNotifier extends Notifier<List<Payment>> with SyncedList<Payment> {
  @override
  ProfileList<Payment> get list => ProfileList.history;

  @override
  List<Payment> build() => start();

  /// Платёж, проведённый на телефоне, сервер мог ещё не вернуть в истории:
  /// своё не теряем, пока сервер о нём не узнает.
  @override
  List<Payment> merge(List<Payment> server, List<Payment> local) {
    final known = {for (final p in server) p.id};
    return [...server, for (final p in local) if (!known.contains(p.id)) p]..sort((a, b) => b.date.compareTo(a.date));
  }

  void add(Iterable<Payment> items) => put([...items, ...state]..sort((a, b) => b.date.compareTo(a.date)));

  void replace(Payment item) => put([for (final p in state) p.id == item.id ? item : p]);
}

final historyProvider = NotifierProvider<HistoryNotifier, List<Payment>>(HistoryNotifier.new);

// ───────────────────────── семья и устройства ─────────────────────────

class FamilyNotifier extends Notifier<List<FamilyMember>> with SyncedList<FamilyMember> {
  @override
  ProfileList<FamilyMember> get list => ProfileList.family;
  @override
  String get opPrefix => 'profile.family';

  @override
  List<FamilyMember> build() => start();

  void add(FamilyMember m) {
    put([...state, m]);
    push(SaveFamilyMember(m));
  }

  void remove(String id) {
    put([for (final m in state) if (m.id != id) m]);
    push(RemoveFamilyMember(id));
  }

  void update(FamilyMember m) {
    put([for (final x in state) x.id == m.id ? m : x]);
    push(SaveFamilyMember(m));
  }
}

final familyProvider =
    NotifierProvider<FamilyNotifier, List<FamilyMember>>(FamilyNotifier.new);

class DevicesNotifier extends Notifier<List<DeviceItem>> with SyncedList<DeviceItem> {
  @override
  ProfileList<DeviceItem> get list => ProfileList.devices;
  @override
  String get opPrefix => 'profile.device';

  @override
  List<DeviceItem> build() => start();

  void revoke(String id) {
    put([for (final d in state) if (d.id != id) d]);
    push(RevokeDevice(id));
  }

  void revokeOthers() {
    final others = [for (final d in state) if (!d.current) d.id];
    put([for (final d in state) if (d.current) d]);
    for (final id in others) {
      push(RevokeDevice(id));
    }
  }
}

final devicesProvider =
    NotifierProvider<DevicesNotifier, List<DeviceItem>>(DevicesNotifier.new);

// ───────────────────────── безопасность и уведомления ─────────────────────────

@immutable
class SecurityState {
  const SecurityState({
    required this.pinOn,
    required this.biometrics,
    required this.confirmBig,
  });
  final bool pinOn, biometrics, confirmBig;

  SecurityState copyWith({bool? pinOn, bool? biometrics, bool? confirmBig}) => SecurityState(
        pinOn: pinOn ?? this.pinOn,
        biometrics: biometrics ?? this.biometrics,
        confirmBig: confirmBig ?? this.confirmBig,
      );
}

class SecurityNotifier extends Notifier<SecurityState> {
  @override
  SecurityState build() {
    final p = ref.read(prefsProvider);
    return SecurityState(pinOn: p.hasPin, biometrics: p.biometrics, confirmBig: true);
  }

  Future<void> setPin(String? pin) async {
    await ref.read(prefsProvider).setPin(pin);
    state = state.copyWith(pinOn: pin != null);
  }

  Future<void> setBiometrics(bool v) async {
    await ref.read(prefsProvider).setBiometrics(v);
    state = state.copyWith(biometrics: v);
  }

  void setConfirmBig(bool v) => state = state.copyWith(confirmBig: v);
}

final securityProvider =
    NotifierProvider<SecurityNotifier, SecurityState>(SecurityNotifier.new);

@immutable
class NotifyState {
  const NotifyState({
    required this.bills,
    required this.outages,
    required this.market,
    required this.quietHours,
  });
  final bool bills, outages, market, quietHours;

  NotifyState copyWith({bool? bills, bool? outages, bool? market, bool? quietHours}) =>
      NotifyState(
        bills: bills ?? this.bills,
        outages: outages ?? this.outages,
        market: market ?? this.market,
        quietHours: quietHours ?? this.quietHours,
      );
}

class NotifyNotifier extends Notifier<NotifyState> {
  @override
  NotifyState build() =>
      const NotifyState(bills: true, outages: true, market: false, quietHours: true);

  void set(NotifyState v) => state = v;
}

final notifyProvider = NotifierProvider<NotifyNotifier, NotifyState>(NotifyNotifier.new);

// ───────────────────────── адреса уведомлений ─────────────────────────


/// Адреса, по которым приходят уведомления об отключениях.
///
/// БАГ, который здесь закрыт: `build()` делал `ref.watch(sessionProvider)`,
/// поэтому любая правка профиля пересоздавала нотифаер и стирала всё
/// добавленное. Теперь сессия читается через `ref.read`, а список целиком
/// пересобирает только явный [reload].
///
/// Правка профиля при этом НЕ теряется: на сессию подписка есть, но она
/// обновляет ровно строку «Дом» ([_syncHome]). До этого новый адрес из
/// /personal не доходил до экрана «Адреса уведомлений» вообще — [reload]
/// не звал никто, а звать его оттуда нельзя: он стирает добавленное.
class AddressesNotifier extends Notifier<List<AddressItem>> with SyncedList<AddressItem> {
  @override
  ProfileList<AddressItem> get list => ProfileList.addresses;
  @override
  String get opPrefix => 'profile.address';

  @override
  List<AddressItem> build() {
    ref.listen(sessionProvider, (_, _) => _syncHome());
    final first = start();
    return first.isEmpty ? _fromSession() : _withHome(first);
  }

  @override
  List<AddressItem> merge(List<AddressItem> server, List<AddressItem> local) => _withHome(server);

  /// Адрес «Дом» берётся из профиля: остальные строки пользовательские,
  /// профиль про них ничего не знает.
  List<AddressItem> _withHome(List<AddressItem> items) {
    final home = _home();
    if (home == null) return items;
    return [for (final a in items) a.id == home.id ? home : a];
  }

  AddressItem? _home() {
    final session = ref.read(sessionProvider);
    if (session == null || session.address.isEmpty) return null;
    // Город уже бывает вписан в сам адрес — «Ош, Ош, ул. …» не нужен.
    final full = session.address.startsWith(session.city)
        ? session.address
        : '${session.city}, ${session.address}';
    return AddressItem(id: 'a1', title: 'Дом', address: full);
  }

  void _syncHome() {
    final home = _home();
    if (home == null || !state.any((a) => a.id == home.id)) return;
    update(home);
  }

  List<AddressItem> _fromSession() {
    final home = _home();
    return [
      home ?? const AddressItem(id: 'a1', title: 'Дом', address: 'Ош, ул. Курманжан Датка, 212'),
      const AddressItem(id: 'a2', title: 'Родители', address: 'Ош, ул. Масалиева, 44'),
    ];
  }

  /// Перечитать с сервера — по явной просьбе экрана.
  void reload() => refresh();

  void add(AddressItem a) {
    put([...state, a]);
    push(SaveAddress(a));
  }

  void update(AddressItem a) {
    put([for (final x in state) x.id == a.id ? a : x]);
    push(SaveAddress(a));
  }

  void remove(String id) {
    put([for (final a in state) if (a.id != id) a]);
    push(RemoveAddress(id));
  }
}

final addressesProvider =
    NotifierProvider<AddressesNotifier, List<AddressItem>>(AddressesNotifier.new);

// ───────────────────────── уведомления в ленте ─────────────────────────

class NoticesNotifier extends Notifier<List<NoticeItem>> with SyncedList<NoticeItem> {
  @override
  ProfileList<NoticeItem> get list => ProfileList.notices;
  @override
  String get opPrefix => 'profile.notices';

  @override
  List<NoticeItem> build() => start();

  /// Прочитанное на телефоне остаётся прочитанным, даже если сервер
  /// ещё не получил отметку.
  @override
  List<NoticeItem> merge(List<NoticeItem> server, List<NoticeItem> local) {
    final read = {for (final n in local) if (n.read) n.id};
    return [for (final n in server) read.contains(n.id) ? n.copyWith(read: true) : n];
  }

  void readAll() {
    final ids = [for (final n in state) if (!n.read) n.id];
    if (ids.isEmpty) return;
    put([for (final n in state) n.copyWith(read: true)]);
    push(MarkNoticesRead(ids));
  }

  void read(String id) {
    if (!state.any((n) => n.id == id && !n.read)) return;
    put([for (final n in state) n.id == id ? n.copyWith(read: true) : n]);
    push(MarkNoticesRead([id]));
  }

  void add(NoticeItem n) => put([n, ...state]);
}

final noticesProvider =
    NotifierProvider<NoticesNotifier, List<NoticeItem>>(NoticesNotifier.new);

final unreadNoticesProvider = Provider<int>((ref) {
  var count = 0;
  for (final n in ref.watch(noticesProvider)) {
    if (!n.read) count++;
  }
  return count;
});

// ───────────────────────── маркет и билеты ─────────────────────────

class EventsNotifier extends Notifier<List<EventItem>> with SyncedList<EventItem> {
  @override
  ProfileList<EventItem> get list => ProfileList.events;

  @override
  List<EventItem> build() => start();
}

final eventsProvider = NotifierProvider<EventsNotifier, List<EventItem>>(EventsNotifier.new);

/// Ключ кэша билетов. В [CacheKeys] его нет: core правит другая лана,
/// и тащить общий файл за одной строкой дороже, чем держать ключ рядом
/// с владельцем (так же сделано в DefaultCatalogRepository).
/// Купленные билеты. Как и история, живут в хранилище: иначе билет,
/// за который заплатили, исчезал при следующем запуске.
class TicketsNotifier extends Notifier<List<TicketItem>> with SyncedList<TicketItem> {
  @override
  ProfileList<TicketItem> get list => ProfileList.tickets;
  @override
  String get opPrefix => 'profile.ticket';

  @override
  List<TicketItem> build() => start();

  /// Билет, купленный на телефоне, сервер может ещё не вернуть: не теряем.
  @override
  List<TicketItem> merge(List<TicketItem> server, List<TicketItem> local) {
    final known = {for (final t in server) t.id};
    return [for (final t in local) if (!known.contains(t.id)) t, ...server];
  }

  void add(TicketItem t) => put([t, ...state]);
  void markUsed(String id) => put([for (final t in state) t.id == id ? t.copyWith(used: true) : t]);

  void remove(String id) {
    put([for (final t in state) if (t.id != id) t]);
    push(ReturnTicket(id));
  }
}

final ticketsProvider =
    NotifierProvider<TicketsNotifier, List<TicketItem>>(TicketsNotifier.new);

// ───────────────────────── сторисы ─────────────────────────

/// Сторисы главной. Просмотренные помечаются локально — на бэкенде
/// это станет отметкой прочтения.
class StoriesNotifier extends AsyncNotifier<List<StoryItem>> {
  @override
  Future<List<StoryItem>> build() => ref.read(storiesRepoProvider).stories();

  void markSeen(String id) {
    final cur = state.value;
    if (cur == null) return;
    state = AsyncData([
      for (final s in cur) s.id == id ? s.copyWith(seen: true) : s,
    ]);
  }
}

final storiesProvider =
    AsyncNotifierProvider<StoriesNotifier, List<StoryItem>>(StoriesNotifier.new);

// ───────────────────────── выход из аккаунта ─────────────────────────

/// Что сбрасывается при выходе. Список объявлен явно, чтобы новый провайдер
/// с данными пользователя не забыли в него добавить.
///
/// Не `const`: провайдеры — обычные `final`-значения, в константу их
/// не положить.
final resetOnSignOut = <ProviderOrFamily>[
  sessionProvider,
  billsProvider,
  accountsProvider,
  connectProvider,
  catalogProvider,
  historyProvider,
  pendingPaysProvider,
  walletProvider,
  familyProvider,
  devicesProvider,
  ticketsProvider,
  noticesProvider,
  addressesProvider,
  securityProvider,
  notifyProvider,
  storiesProvider,
  payMethodProvider,
];

/// Выход из аккаунта: чистит ОБА хранилища и сбрасывает состояние.
///
/// У AppPrefs и LocalStore разные префиксы ключей, и чистка одной сессии
/// оставляла на устройстве счета, историю, кошелёк и билеты предыдущего
/// пользователя — следующий вход показывал чужие данные.
/// Источник ответил «вы не вошли» (401/403): токен протух или отозван.
///
/// Чинить это повтором нельзя — нужен новый вход. Сбрасываем сессию, и
/// `redirect` роутера (app.dart) сам уводит на /welcome. Возвращает true,
/// если ошибка была именно про вход: вызывающий тогда не показывает
/// обычную плашку «повторить».
Future<bool> handleAuthFailure(Ref ref, AppFailure? failure) async {
  if (failure?.kind != FailureKind.auth) return false;
  Log.w('auth', 'источник не признал вход: ${failure!.message} — выходим');
  await signOutEverywhere(ref);
  return true;
}

/// При запуске спросить сервер, жив ли вход. Его могли закрыть с другого
/// устройства, а у входа прежних сборок по общему коду токена и вовсе нет.
/// Нет связи — человек остаётся в приложении.
final sessionCheckProvider = Provider<void>((ref) {
  Future.microtask(() async {
    if (!ref.mounted) return;
    final session = ref.read(sessionProvider);
    if (session == null) return;
    final failure = (await ref.read(authRepoProvider).check()).failureOrNull;
    // Пока спрашивали, могли выйти и войти заново: ответ был не о новом входе.
    if (ref.mounted && ref.read(sessionProvider)?.id == session.id) await handleAuthFailure(ref, failure);
  });
});

/// Выход для экранов: [signOutEverywhere] принимает `Ref`, а у экрана
/// `WidgetRef` — разные типы, поэтому экран зовёт выход через этот провайдер.
final signOutEverywhereProvider = Provider<Future<void> Function()>((ref) => () => signOutEverywhere(ref));

Future<void> signOutEverywhere(Ref ref) async {
  // Первым — пока сессия жива: сервер должен перестать слать сюда push.
  await ref.read(pushRegistrarProvider).unregister();
  await ref.read(authRepoProvider).signOut();
  final prefs = ref.read(prefsProvider);
  await prefs.setSession(null);
  await prefs.setPin(null);
  // Онбординг тоже принадлежит пользователю: без сброса следующий вход
  // проскакивает /setup (otp_page и redirect в app.dart смотрят
  // prefs.onboarded), а город и адрес задать уже негде.
  await prefs.setOnboarded(false);

  // Кэш данных и очередь отложенных операций: иначе чужое подключение
  // уйдёт на сервер уже под новым пользователем.
  await ref.read(outboxProvider).clear();
  await ref.read(localStoreProvider).clear();

  for (final provider in resetOnSignOut) {
    ref.invalidate(provider);
  }
  Log.i('auth', 'выход: сессия, кэш и очередь очищены');
}

// ───────────────────────── общий ход списков профиля ─────────────────────────

/// Список профиля: сразу то, что сохранено на телефоне, следом — источник.
///
/// Правка видна мгновенно и сохраняется в кэш, а на сервер уходит через
/// репозиторий (без сети — в очередь). Пока в очереди лежат правки этого
/// списка, ответ сервера его не перетирает: иначе удалённый офлайн адрес
/// возвращался бы на экран при первом же обновлении.
mixin SyncedList<T> on Notifier<List<T>> {
  ProfileList<T> get list;

  /// Префикс операций этого списка в очереди; null — список только читается.
  String? get opPrefix => null;

  ProfileRepository get _repo => ref.read(profileRepoProvider);

  /// Как совместить ответ сервера с тем, что на экране.
  List<T> merge(List<T> server, List<T> local) => server;

  List<T> start() {
    Future.microtask(refresh);
    return _repo.cached(list) ?? const [];
  }

  Future<void> refresh() async {
    final r = await _repo.fetch(list);
    if (!ref.mounted) return;
    final prefix = opPrefix;
    if (prefix != null && ref.read(outboxProvider).items.any((i) => i.kind.startsWith(prefix))) return;
    if (r case Ok(:final value)) put(merge(value, state));
  }

  void put(List<T> value) {
    state = value;
    _repo.keep(list, value);
  }

  void push(ProfileOp op) {
    _repo.send(op).then((r) {
      if (r case Fail(:final failure)) {
        Log.w('profile', '${op.kind} не прошло: ${failure.message} — перечитываем');
        if (ref.mounted) refresh();
      }
    });
  }
}
