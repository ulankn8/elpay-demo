import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logger.dart';
import '../core/update_platform.dart';
import '../data/app_update.dart';
import '../data/update_repository.dart';
import 'providers.dart';

/// Устройство: версия, Google Play, магазин. В тестах — подмена.
final updatePlatformProvider = Provider<UpdatePlatform>((ref) => const DeviceUpdatePlatform());

/// Где лежит файл с версиями. До бэкенда — на сайте проекта.
final updateRepoProvider = Provider<UpdateRepository>((ref) => HttpUpdateRepository(
      url: ref.watch(configProvider).updateManifestUrl,
      store: ref.watch(localStoreProvider),
      clock: ref.watch(clockProvider),
    ));

@immutable
class UpdateState {
  const UpdateState({this.decision = const NoUpdate(), this.whatsNew, this.storeUrl, this.busy = false});

  final UpdateDecision decision;

  /// Описание версии, до которой только что обновились — показываем один раз.
  final ReleaseNotes? whatsNew;

  /// Страница приложения в магазине для этой платформы.
  final String? storeUrl;

  /// Идёт обновление: кнопка показывает прогресс, повторное нажатие не нужно.
  final bool busy;

  UpdateState copyWith({UpdateDecision? decision, ReleaseNotes? whatsNew, bool clearWhatsNew = false, String? storeUrl, bool? busy}) =>
      UpdateState(
        decision: decision ?? this.decision,
        whatsNew: clearWhatsNew ? null : (whatsNew ?? this.whatsNew),
        storeUrl: storeUrl ?? this.storeUrl,
        busy: busy ?? this.busy,
      );
}

/// Проверка обновлений: при запуске и по [check] (возврат в приложение).
///
/// Сначала решение по сохранённому файлу — обязательное обновление не
/// обходится выключенным интернетом, — затем по свежему.
class UpdateNotifier extends Notifier<UpdateState> {
  AppVersion? _current;

  @override
  UpdateState build() {
    Future.microtask(check);
    return const UpdateState();
  }

  UpdateRepository get _repo => ref.read(updateRepoProvider);
  UpdatePlatform get _platform => ref.read(updatePlatformProvider);

  Future<void> check() async {
    _current ??= AppVersion.tryParse(await _platform.currentVersion());
    final current = _current;
    if (current == null || !ref.mounted) return;

    _apply(current, _repo.cached(), firstPass: true);
    final fresh = await _repo.fetch();
    if (!ref.mounted) return;
    if (fresh != null) _apply(current, fresh, firstPass: false);

    // «Что нового» считается один раз за версию.
    if (_repo.lastSeen() != current) await _repo.setLastSeen(current);
  }

  void _apply(AppVersion current, UpdateManifest? manifest, {required bool firstPass}) {
    final decision = decideUpdate(current: current, manifest: manifest, skipped: _repo.skipped());
    final notes = whatsNew(current: current, lastSeen: _repo.lastSeen(), manifest: manifest);
    final url = manifest?.stores[_platform.platform];
    state = state.copyWith(decision: decision, whatsNew: notes, storeUrl: url);
    if (decision is! NoUpdate) Log.i('update', '$current → ${firstPass ? 'по сохранённому файлу' : 'по свежему файлу'}: ${decision.runtimeType}');
  }

  /// «Позже» на плашке: про эту версию больше не напоминаем.
  Future<void> skip() async {
    final d = state.decision;
    if (d is SoftUpdate) await _repo.setSkipped(d.latest);
    state = state.copyWith(decision: const NoUpdate());
  }

  void closeWhatsNew() => state = state.copyWith(clearWhatsNew: true);

  /// «Обновить»: на Android — внутри приложения через Google Play,
  /// иначе — страница в магазине. false — открыть было нечего.
  Future<bool> update() async {
    state = state.copyWith(busy: true);
    try {
      if (await _platform.playUpdate(immediate: state.decision is ForceUpdate)) return true;
      final url = state.storeUrl;
      return url != null && await _platform.openUrl(url);
    } finally {
      if (ref.mounted) state = state.copyWith(busy: false);
    }
  }
}

final updateProvider = NotifierProvider<UpdateNotifier, UpdateState>(UpdateNotifier.new);
