/// Состояние кабинета: хранилище, счётчик правок и действия.
///
/// Экраны читают сводки из [AdminStore] через `ref.admin` и подписаны
/// на [revisionProvider]: любое действие через [AdminActions] увеличивает
/// ревизию, и всё, что от неё зависит, перерисовывается.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/failure.dart';
import '../../core/result.dart';
import '../data/admin_store.dart';
import '../data/cabinet_api.dart';
import '../data/models.dart';
import '../platform/file_io.dart' as io;
import 'server_state.dart';

/// Подменяется в main и в тестах.
final adminStoreProvider = Provider<AdminStore>((ref) => throw UnimplementedError('adminStoreProvider не задан'));

class RevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final revisionProvider = NotifierProvider<RevisionNotifier, int>(RevisionNotifier.new);

/// Хранилище «на чтение» с подпиской на правки.
///
/// Провайдер, который возвращает само хранилище, тут не годится: Riverpod 3
/// оповещает подписчиков, только если значение изменилось, а хранилище —
/// всегда тот же объект. Экран подписывается на ревизию и читает хранилище.
extension AdminWatch on WidgetRef {
  AdminStore get admin {
    watch(revisionProvider);
    return read(adminStoreProvider);
  }
}

/// Кто вошёл. Новая сессия — новый объект, поэтому роутер её замечает.
final sessionProvider = Provider<Staff?>((ref) {
  ref.watch(revisionProvider);
  return ref.read(adminStoreProvider).session;
});

/// Выполнить действие над хранилищем и обновить экраны.
class AdminActions {
  AdminActions(this.ref);
  final Ref ref;

  AdminStore get store => ref.read(adminStoreProvider);

  Future<T> run<T>(Future<T> Function(AdminStore s) action) async {
    final r = await action(store);
    ref.read(revisionProvider.notifier).bump();
    return r;
  }

  CabinetApi? get _api => ref.read(cabinetApiProvider);

  /// Войти в кабинет. Есть сервер — пускает он, нет — демо по общему коду.
  Future<Result<Staff>> signIn(String email, String code) async {
    final api = _api;
    if (api == null) return run((s) => s.signIn(email, code));
    final r = await ref.read(serverSessionProvider).signIn(api, email.trim(), code.trim());
    if (r.valueOrNull case final me?) {
      await run((s) => s.enter(me));
      await syncStaff();
    }
    return r;
  }

  /// При запуске: вход на сервере мог закончиться или его закрыли.
  /// Нет связи — кабинет остаётся открытым.
  Future<void> checkLogin() async {
    final api = _api;
    final me = store.session;
    if (api == null || me == null) return;
    final r = await api.me();
    if (store.session?.id != me.id) return; // пока спрашивали, вошёл другой
    if (r.failureOrNull?.kind == FailureKind.auth) return run((s) => s.signOut());
    // В соседней вкладке вошли иначе: об этом скажет страница «Приём оплаты».
    if (r.valueOrNull?.email == me.email) await syncStaff();
  }

  /// Взять сотрудников с сервера. В демонстрации их там нет, остаются примеры.
  Future<void> syncStaff() async {
    if ((await _api?.staff())?.valueOrNull case final all?) await run((s) => s.replaceStaff(all));
  }

  /// Открыть доступ. Ответ — ушло ли письмо с приглашением.
  Future<Result<bool>> invite({required String orgId, required String name, required String email}) async {
    if (name.trim().isEmpty) return const Fail(AppFailure.validation('Укажите имя сотрудника', field: 'name'));
    final r = await _api?.invite(org: orgId, name: name, email: email.trim());
    if (r == null || _isDemo(r)) return (await run((s) => s.invite(orgId: orgId, name: name, email: email))).map((_) => true);
    if (r.isOk) await syncStaff();
    return _spoken(r);
  }

  /// Ещё раз послать письмо тому, кто не входил. В демонстрации писем нет.
  Future<Result<bool>> remind(Staff who) async {
    final r = await _api?.invite(org: who.orgId, name: who.name, email: who.email);
    return r == null || _isDemo(r) ? const Ok(true) : _spoken(r);
  }

  Future<Result<void>> removeStaff(Staff who) async {
    final r = await _api?.removeStaff(org: who.orgId, email: who.email);
    if (r == null || _isDemo(r)) return run((s) => s.removeStaff(who.id));
    if (r.isOk) await syncStaff();
    return _spoken(r);
  }

  static bool _isDemo(Result<Object?> r) => r.failureOrNull?.field == 'demo';

  /// Отказ сервера уже написан для человека, остальное объясняем сами.
  static Result<T> _spoken<T>(Result<T> r) => switch (r) {
        Fail(:final failure) when failure.kind != FailureKind.validation || failure.message.isEmpty =>
          Fail(AppFailure(failure.kind, message: loginFailureText(failure), field: 'email')),
        _ => r,
      };

  Future<void> signOut() async {
    ref.read(serverSessionProvider).signOut();
    await run((s) => s.signOut());
  }
}

final actionsProvider = Provider<AdminActions>(AdminActions.new);

/// Сверка входа с сервером при запуске.
final loginCheckProvider = Provider<void>((ref) => unawaited(Future.microtask(ref.read(actionsProvider).checkLogin)));

/// Сбой входа и доступа словами.
String loginFailureText(AppFailure f) => switch (f.kind) {
      FailureKind.validation when f.message.isNotEmpty => f.message,
      FailureKind.auth => 'Вход закончился. Войдите ещё раз',
      FailureKind.notFound => 'Сервер эту службу не знает',
      _ => 'Сервер не отвечает. Попробуйте ещё раз',
    };

/// Работа с файлами и страницами браузера — подменяется в виджет-тестах.
class FileGateway {
  const FileGateway();
  Future<io.PickedFile?> pick({String accept = ''}) => io.pickFile(accept: accept);
  void download(String name, List<int> bytes, String mime) => io.downloadBytes(name, bytes, mime);
  void Function() listenDrops(void Function(io.PickedFile) onFile, {void Function(bool)? onOver}) => io.listenFileDrops(onFile, onOver: onOver);
  void reload() => io.reloadPage();
  void openHere(String url) => io.openHere(url);
  void openTab(String url) => io.openTab(url);
}

final fileGatewayProvider = Provider<FileGateway>((ref) => const FileGateway());

// ───────────────────────── новая версия кабинета ─────────────────────────

/// Номер этой сборки: tools/build_admin.sh зашивает его при публикации
/// и кладёт тот же номер в build.json рядом. 'dev' — сборка без публикации.
const adminBuildId = String.fromEnvironment('BUILD_ID', defaultValue: 'dev');

/// Опубликована ли другая сборка. 'dev' не сравнивается: при разработке
/// плашка мешала бы на каждом запуске.
bool isNewerBuild({required String running, required String? published}) =>
    running != 'dev' && published != null && published.trim().isNotEmpty && published.trim() != running;

/// Чтение build.json с сайта; null — не прочиталось.
typedef BuildFetcher = Future<String?> Function();

Future<String?> _fetchPublishedBuild() async {
  try {
    // Метка времени — мимо кэша GitHub Pages и браузера.
    final uri = Uri.base.resolve('build.json').replace(queryParameters: {'t': '${DateTime.now().millisecondsSinceEpoch}'});
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    return (jsonDecode(res.body) as Map<String, dynamic>)['build'] as String?;
  } catch (_) {
    return null;
  }
}

final buildFetcherProvider = Provider<BuildFetcher>((ref) => _fetchPublishedBuild);

/// Номер запущенной сборки. Тест подменяет его, чтобы проверка работала.
final runningBuildProvider = Provider<String>((ref) => adminBuildId);

/// Вкладку кабинета бухгалтер может не закрывать неделями. Раз в пять
/// минут сверяемся с опубликованной сборкой; true — пора обновить страницу.
class NewBuildNotifier extends Notifier<bool> {
  static const every = Duration(minutes: 5);
  Timer? _timer;

  @override
  bool build() {
    if (ref.read(runningBuildProvider) == 'dev') return false;
    _timer = Timer.periodic(every, (_) => check());
    ref.onDispose(() => _timer?.cancel());
    Future.microtask(check);
    return false;
  }

  Future<void> check() async {
    final published = await ref.read(buildFetcherProvider)();
    if (!ref.mounted) return;
    if (isNewerBuild(running: ref.read(runningBuildProvider), published: published)) {
      state = true;
      _timer?.cancel();
    }
  }
}

final newBuildProvider = NotifierProvider<NewBuildNotifier, bool>(NewBuildNotifier.new);
