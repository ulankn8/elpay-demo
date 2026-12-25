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

import '../../core/result.dart';
import '../data/admin_store.dart';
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

  /// Войти в кабинет и тем же кодом — на сервер, если он есть. Ответа
  /// сервера не ждём: его сбой не должен мешать работать в кабинете.
  Future<Result<Staff>> signIn(String email, String code) async {
    final r = await run((s) => s.signIn(email, code));
    if (r.valueOrNull case final me?) ref.read(serverSessionProvider).signIn(me.email, code.trim());
    return r;
  }

  Future<void> signOut() async {
    ref.read(serverSessionProvider).signOut();
    await run((s) => s.signOut());
  }
}

final actionsProvider = Provider<AdminActions>(AdminActions.new);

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
