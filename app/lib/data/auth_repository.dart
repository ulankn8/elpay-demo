import 'dart:async';

import '../core/clock.dart';
import '../core/failure.dart';
import '../core/format.dart';
import '../core/ids.dart';
import '../core/logger.dart';
import '../core/result.dart';
import '../core/token_store.dart';
import 'api/api_client.dart';
import 'models.dart';

/// Контракт авторизации. UI знает только его. Ошибка поля — в [AppFailure.field]:
/// `code`, `old`, `wait`, `send`, `taken`; текст по ней даёт `authErrorText`.
abstract class AuthRepository {
  Future<Result<AuthInfo>> info();

  /// Запросить код: SMS, письмо или сообщение в Telegram.
  Future<Result<void>> sendCode({required AuthMethod method, required String destination});

  /// Проверить код и получить сессию.
  Future<Result<Session>> verify({required AuthMethod method, required String destination, required String code});

  /// Жив ли вход. [FailureKind.auth] — пора войти заново.
  Future<Result<void>> check();

  /// Сменить номер или почту; код пришёл уже на новые.
  Future<Result<void>> changeContact({required AuthMethod method, required String destination, required String code});

  /// Выход на этом устройстве. Сети не ждёт.
  Future<void> signOut();

  Future<Result<void>> signOutOthers();

  Future<Result<void>> deleteAccount();

  // Бота для входа ещё нет: пауза вместо подтверждения и ник-пример.
  // Кнопка видна только в демонстрационном входе, см. [AuthInfo.methods].

  /// Ссылка на бота для входа через Telegram.
  Uri telegramLoginUri(String requestId) => Uri.parse('https://t.me/eltolom_bot?start=$requestId');

  /// Ждём, пока пользователь подтвердит вход в боте. Ответ — его ник.
  Future<Result<String>> telegramApproval(String requestId) async {
    await Future<void>.delayed(const Duration(seconds: 3));
    return const Ok('@aigerim');
  }
}

/// Имя гостя в демонстрации.
const _demoName = 'Токтогулова Айгерим';

/// Демонстрационный вход без сервера: код всегда 4815.
class MockAuthRepository extends AuthRepository {
  MockAuthRepository({Clock? clock, IdGen? ids, this.latency = const Duration(milliseconds: 700)})
      : _clock = clock ?? systemClock,
        _ids = ids ?? DefaultIdGen();

  static const demoCode = '4815';

  /// Сколько «идёт» запрос. В тестах — `Duration.zero`.
  final Duration latency;

  final Clock _clock;
  final IdGen _ids;

  static const _tag = 'auth';

  @override
  Future<Result<AuthInfo>> info() async =>
      const Ok(AuthInfo(methods: AuthMethod.values, codeLength: demoCode.length, demoCode: demoCode));

  @override
  Future<Result<void>> sendCode({required AuthMethod method, required String destination}) async {
    await Future<void>.delayed(latency);
    Log.i(_tag, 'демо-код $demoCode «отправлен» (${method.name}) в ${_clock()}');
    return const Ok(null);
  }

  @override
  Future<Result<Session>> verify({
    required AuthMethod method,
    required String destination,
    required String code,
  }) async {
    await Future<void>.delayed(latency);
    if (code != demoCode) return const Fail(AppFailure.validation('Неверный код', field: 'code'));
    // id сессии берём у IdGen: в UI такие id делались как
    // 'u-${DateTime.now().millisecondsSinceEpoch}' и совпадали при двух
    // нажатиях в одну миллисекунду.
    return Ok(Session(
      id: _ids.local('user'),
      name: _demoName,
      phone: method == AuthMethod.phone ? destination : null,
      email: method == AuthMethod.email ? destination : null,
      telegram: method == AuthMethod.telegram ? destination : null,
      method: method,
    ));
  }

  @override
  Future<Result<void>> check() async => const Ok(null);

  @override
  Future<Result<void>> changeContact({
    required AuthMethod method,
    required String destination,
    required String code,
  }) async =>
      code == demoCode ? const Ok(null) : const Fail(AppFailure.validation('Неверный код', field: 'code'));

  @override
  Future<void> signOut() async {}

  @override
  Future<Result<void>> signOutOthers() async => const Ok(null);

  @override
  Future<Result<void>> deleteAccount() async => const Ok(null);
}

/// Вход через сервер приложения: `server/README.md`, «Вход жителя».
///
/// Демонстрационный он или настоящий, решает сервер, а не сборка: собрать
/// боевое приложение, которое пускает по 4815, нельзя.
class ServerAuthRepository extends AuthRepository {
  ServerAuthRepository(this._client, this._tokens);

  final ApiClient _client;
  final TokenStore _tokens;

  static Map<String, String> _where(AuthMethod method, String destination) =>
      {'method': method.name, 'to': destination};

  @override
  Future<Result<AuthInfo>> info() => guard(() async {
        final json = await _client.getJson('/auth');
        return AuthInfo(
          // Незнакомый способ новее этой сборки: показать его нечем.
          methods: [for (final m in json['methods'] as List) ?AuthMethod.values.asNameMap()[m]],
          codeLength: json['codeLength'] as int,
          demoCode: json['demoCode'] as String?,
        );
      });

  /// «+996555123456» → «+996 555 12 34 56», как приложение показывает номера.
  static String? _phone(Object? raw) =>
      raw is String && raw.startsWith('+996') ? '+996 ${phoneMask(raw.substring(4))}' : null;

  @override
  Future<Result<void>> sendCode({required AuthMethod method, required String destination}) =>
      guard(() => _client.postJson('/auth/code', body: _where(method, destination)));

  @override
  Future<Result<Session>> verify({
    required AuthMethod method,
    required String destination,
    required String code,
  }) =>
      guard(() async {
        final json = await _client.postJson('/auth/login', body: {..._where(method, destination), 'code': code});
        final person = json['person'] as Map<String, dynamic>;
        // Сначала токен: сессия без него — вход, который закончится на первом же запросе.
        await _tokens.write(json['token'] as String);
        return Session(
          id: person['id'] as String,
          // Имени сервер не знает, его спросит знакомство. У гостя демо оно как раньше.
          name: json['demo'] == true ? _demoName : '',
          phone: _phone(person['phone']),
          email: person['email'] as String?,
          telegram: person['telegram'] as String?,
          method: method,
        );
      });

  @override
  Future<Result<void>> check() => guard(() => _client.getJson('/auth/me'));

  @override
  Future<Result<void>> changeContact({
    required AuthMethod method,
    required String destination,
    required String code,
  }) =>
      guard(() => _client.postJson('/auth/contact', body: {..._where(method, destination), 'code': code}));

  @override
  Future<void> signOut() async {
    final token = await _tokens.read();
    await _tokens.clear();
    if (token == null) return;
    // Без сети телефон всё равно забыл токен; серверу скажем, если получится.
    unawaited(guard(() => _client.postJson(
          '/auth/logout',
          body: const <String, Object>{},
          headers: {'authorization': 'Bearer $token'},
        )));
  }

  @override
  Future<Result<void>> signOutOthers() =>
      guard(() => _client.postJson('/auth/logout', body: const {'others': true}));

  @override
  Future<Result<void>> deleteAccount() => guard(() => _client.deleteJson('/auth/me'));
}
