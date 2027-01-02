/// Сервер кабинета: вход, подключение ElTolom и платежи из приложения.
/// Договорённость с сервером — server/README.md, «Для кабинета служб».
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/app_config.dart';
import '../../core/failure.dart';
import '../../core/result.dart';
import 'models.dart' show Role, Staff;

/// off — ещё не подключали, on — работает, lost — отключили на сайте ElTolom.
enum LinkStatus { off, on, lost }

/// Подключён ли приём оплаты у службы.
class EltolomLink {
  const EltolomLink({required this.status, this.bank, this.shop = '', this.test = false, this.cabinetUrl, this.connectedAt});

  final LinkStatus status;

  /// Создался ли последний платёж: шлюз отказывает, если банк не подключён
  /// или не принял доступ. null — платежей ещё не было.
  final bool? bank;

  /// Как магазин службы называется в ElTolom.
  final String shop;
  final bool test;

  /// Настройки магазина на сайте ElTolom.
  final String? cabinetUrl;
  final DateTime? connectedAt;

  static EltolomLink fromJson(Map<String, dynamic> j) => EltolomLink(
        // Незнакомый статус — ошибка: показать «не подключено» вместо него
        // значило бы предложить подключить то, что уже работает.
        status: LinkStatus.values.byName(j['status'] as String),
        bank: j['bank'] as bool?,
        shop: j['shop'] as String? ?? '',
        test: j['test'] as bool? ?? false,
        cabinetUrl: webUrl(j['cabinetUrl']),
        connectedAt: _time(j['connectedAt']),
      );
}

enum AppPaymentStatus { creating, waiting, paid, check, expired, failed, refunded, unknown }

/// Платёж из приложения. Настоящий по времени, поэтому живёт отдельно от
/// демо-платежей кабинета с их часами «14 октября 2026».
class AppPayment {
  const AppPayment({required this.receiptNo, required this.account, required this.amount, required this.status, required this.createdAt, this.reason, this.test = false});

  final String receiptNo, account;
  final double amount;
  final AppPaymentStatus status;

  /// Что проверить службе: `double_payment`, `amount_mismatch` и другие причины шлюза.
  final String? reason;
  final DateTime createdAt;
  final bool test;

  static AppPayment fromJson(Map<String, dynamic> j) => AppPayment(
        receiptNo: j['receiptNo'] as String,
        account: j['account'] as String,
        amount: (j['amount'] as num).toDouble(),
        // Из-за одного нового статуса не прячем весь список.
        status: AppPaymentStatus.values.asNameMap()[j['status']] ?? AppPaymentStatus.unknown,
        reason: j['reason'] as String?,
        createdAt: _time(j['createdAt'])!,
        test: j['test'] as bool? ?? false,
      );
}

/// Время сервера — UTC, люди живут по местному.
DateTime? _time(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

/// Адрес страницы или null. Адрес откроет браузер, поэтому всё, кроме
/// http и https (например «javascript:»), отбрасываем.
String? webUrl(Object? v) {
  final u = v is String ? Uri.tryParse(v) : null;
  return u != null && (u.isScheme('https') || u.isScheme('http')) && u.host.isNotEmpty ? '$u' : null;
}

/// Как входят: [demoCode] — общий код демонстрации, null — код приходит письмом.
typedef LoginInfo = ({String? demoCode, int codeLength});

/// Запросы к серверу кабинета.
///
/// Вход сервер помнит в cookie, браузер шлёт её сам — только на тот же
/// адрес, с которого открыт кабинет. Поэтому хранить здесь нечего.
class CabinetApi {
  CabinetApi({required String baseUrl, required this._client, Uri? page, Duration? timeout})
      : _base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl,
        _page = page ?? Uri.base,
        _timeout = timeout ?? AppConfig.current.requestTimeout;

  /// «/api» или полный адрес.
  final String _base;
  final http.Client _client;

  /// Страница кабинета: от неё считается относительный [_base].
  final Uri _page;
  final Duration _timeout;

  Future<Result<LoginInfo>> loginInfo() => guard(
        () async => _parse(await _send('GET', '/auth'), (j) => (demoCode: j['demoCode'] as String?, codeLength: j['codeLength'] as int)),
      );

  /// Послать код на почту, если у неё есть доступ.
  Future<Result<void>> requestCode(String email) => guard(() => _send('POST', '/cabinet/code', body: {'email': email}));

  Future<Result<Staff>> login(String email, String code) =>
      guard(() async => _parse(await _send('POST', '/cabinet/login', body: {'email': email, 'code': code}), _staff));

  /// Кто вошёл по мнению сервера.
  Future<Result<Staff>> me() => guard(() async => _parse(await _send('GET', '/cabinet/me'), _staff));

  /// Сотрудники своей службы, а у админа — всех. В демонстрации — отказ с полем `demo`.
  Future<Result<List<Staff>>> staff() => guard(
        () async => _parse(
          await _send('GET', '/cabinet/staff'),
          (j) => [for (final s in j['items'] as List<dynamic>) _staff(s as Map<String, dynamic>)],
        ),
      );

  /// Открыть доступ. Ответ — ушло ли письмо с приглашением.
  Future<Result<bool>> invite({required String org, required String name, required String email}) => guard(
        () async => _parse(
          await _send('POST', '/cabinet/staff', org: org, body: {'email': email, 'name': name}),
          (j) => j['mailed'] as bool,
        ),
      );

  Future<Result<void>> removeStaff({required String org, required String email}) =>
      guard(() => _send('POST', '/cabinet/staff/remove', org: org, body: {'email': email}));

  static Staff _staff(Map<String, dynamic> j) {
    final org = j['org'] as String?;
    final email = j['email'] as String;
    return Staff(
      id: 'srv-$email',
      orgId: org ?? 'eltolom',
      name: j['name'] as String,
      email: email,
      invitedAt: _time(j['invitedAt']) ?? DateTime.now(),
      lastLoginAt: _time(j['lastLoginAt']),
      role: org == null ? Role.admin : Role.staff,
    );
  }

  Future<Result<void>> logout() => guard(() => _send('POST', '/cabinet/logout'));

  Future<Result<EltolomLink>> link(String org) => guard(() async => _parse(await _send('GET', '/cabinet/eltolom', org: org), EltolomLink.fromJson));

  /// Начать подключение. Возвращает адрес, который открывают в этой вкладке.
  Future<Result<String>> connect(String org) => guard(() async {
        final url = webUrl((await _send('POST', '/cabinet/eltolom/connect', org: org))['url']);
        return url ?? (throw const AppFailure.server('ответ без адреса'));
      });

  /// Последние платежи из приложения, новые сверху.
  Future<Result<List<AppPayment>>> payments(String org) => guard(
        () async => _parse(
          await _send('GET', '/cabinet/payments', org: org),
          (j) => [for (final p in j['items'] as List<dynamic>) AppPayment.fromJson(p as Map<String, dynamic>)],
        ),
      );

  Future<Map<String, dynamic>> _send(String method, String path, {String? org, Object? body}) async {
    final uri = _page.resolve('$_base$path').replace(queryParameters: org == null ? null : {'org': org});
    final request = http.Request(method, uri)..headers['accept'] = 'application/json';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response res;
    try {
      // Время ограничено на весь обмен, а не только до заголовков ответа.
      res = await _client.send(request).then(http.Response.fromStream).timeout(_timeout);
    } catch (e) {
      throw AppFailure(FailureKind.network, message: '$e', cause: e);
    }
    return _decode(res);
  }

  Map<String, dynamic> _decode(http.Response res) {
    final code = res.statusCode;
    // 401 — входа нет, 403 — вошли от другой службы. Лечится одинаково:
    // войти ещё раз. Код оставляем, чтобы экран объяснил причину.
    if (code == 401 || code == 403) throw AppFailure(FailureKind.auth, message: 'нужен вход', code: '$code');
    if (code == 404) throw const AppFailure.notFound();
    if (code >= 500) throw AppFailure.server('сервер вернул $code', '$code');
    Object? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      json = null;
    }
    if (code >= 400) {
      final j = json is Map<String, dynamic> ? json : const <String, dynamic>{};
      throw AppFailure(FailureKind.validation, message: '${j['message'] ?? ''}', code: '$code', field: j['field'] as String?);
    }
    // Вместо ответа пришла страница: так отвечает сайт, где сервера нет.
    if (json is! Map<String, dynamic>) throw const AppFailure.server('ответ не JSON');
    return json;
  }

  /// Ответ не по договорённости — сбой сервера, а не «неизвестная ошибка».
  T _parse<T>(Map<String, dynamic> json, T Function(Map<String, dynamic>) read) {
    try {
      return read(json);
    } catch (e) {
      throw AppFailure(FailureKind.server, message: 'неожиданный ответ', cause: e);
    }
  }
}
