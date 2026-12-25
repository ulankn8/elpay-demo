import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/cache/local_store.dart';
import '../core/clock.dart';
import '../core/logger.dart';
import 'app_update.dart';

/// Файл с версиями и то, что телефон помнит про обновления.
///
/// Файл читается отдельно от [ElTolomApi]: он нужен и тогда, когда сервер
/// уже не понимает старое приложение, — ради этого случая он и существует.
abstract class UpdateRepository {
  /// Последний прочитанный файл: без сети решение принимается по нему.
  UpdateManifest? cached();

  /// Прочитать свежий файл. Не вышло — null, и это не ошибка для человека.
  Future<UpdateManifest?> fetch();

  /// Версия, плашку о которой человек закрыл.
  AppVersion? skipped();
  Future<void> setSkipped(AppVersion v);

  /// Версия, с которой приложение запускали в прошлый раз (для «Что нового»).
  AppVersion? lastSeen();
  Future<void> setLastSeen(AppVersion v);
}

class HttpUpdateRepository implements UpdateRepository {
  HttpUpdateRepository({required this.url, required this.store, http.Client? client, Clock? clock})
      : _client = client ?? http.Client(),
        _clock = clock ?? systemClock;

  final String url;
  final LocalStore store;
  final http.Client _client;
  final Clock _clock;

  static const _kManifest = 'update.manifest';
  static const _kSkipped = 'update.skipped';
  static const _kLastSeen = 'update.lastSeen';

  @override
  UpdateManifest? cached() {
    final m = store.readMap(_kManifest);
    return m == null ? null : UpdateManifest.fromJson(m);
  }

  @override
  Future<UpdateManifest?> fetch() async {
    try {
      // Метка времени в адресе: GitHub Pages и прокси держат файл в кэше
      // до 10 минут, а обязательное обновление должно доходить сразу.
      final uri = Uri.parse(url).replace(queryParameters: {'t': '${_clock().millisecondsSinceEpoch}'});
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        Log.w('update', 'файл версий: HTTP ${res.statusCode}');
        return null;
      }
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is! Map<String, dynamic>) return null;
      final manifest = UpdateManifest.fromJson(json);
      if (manifest != null) await store.writeJson(_kManifest, manifest.toJson(), now: _clock());
      return manifest;
    } catch (e) {
      Log.w('update', 'файл версий не прочитался: $e');
      return null;
    }
  }

  AppVersion? _read(String key) => AppVersion.tryParse(store.readMap(key)?['v'] as String?);
  Future<void> _write(String key, AppVersion v) => store.writeJson(key, {'v': '$v'}, now: _clock());

  @override
  AppVersion? skipped() => _read(_kSkipped);
  @override
  Future<void> setSkipped(AppVersion v) => _write(_kSkipped, v);

  @override
  AppVersion? lastSeen() => _read(_kLastSeen);
  @override
  Future<void> setLastSeen(AppVersion v) => _write(_kLastSeen, v);
}
