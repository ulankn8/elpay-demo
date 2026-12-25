/// Откуда приложение берёт данные и как себя ведёт в этой сборке.
///
/// Значения приходят из --dart-define, поэтому одна и та же сборка
/// превращается в демо или в боевую без правок кода:
/// `flutter build apk --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=…`
///
/// Адреса сервера по умолчанию нет намеренно: данные жителей не должны
/// уйти на сервер, который никто не выбирал. Боевая сборка
/// (`USE_MOCK=false`) без `API_BASE_URL` останавливается с ошибкой
/// компиляции: [current] — константа, и `assert` ниже проверяет компилятор.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    required this.useMockData,
    required this.paymentsEnabled,
    required this.realAuthEnabled,
    required this.requestTimeout,
    required this.verboseLogs,
    this.updateManifestUrl = _updateUrl,
  }) : assert(useMockData || apiBaseUrl != '',
            'Боевая сборка (USE_MOCK=false) требует адрес сервера: '
            '--dart-define=API_BASE_URL=https://…');

  /// Адрес боевого сервера. В демо пустой: сеть не используется.
  final String apiBaseUrl;

  /// true — данные берутся из демо-реестра, сеть не нужна.
  final bool useMockData;

  /// Платёжный шлюз не подключён: false — оплата идёт заглушкой.
  final bool paymentsEnabled;

  /// Боевой вход по SMS и Telegram: false — код из демо (4815).
  final bool realAuthEnabled;

  final Duration requestTimeout;
  final bool verboseLogs;

  /// Файл с последней и обязательной версией приложения. До бэкенда —
  /// на сайте проекта; потом — адрес сервера или Remote Config.
  final String updateManifestUrl;

  static const _updateUrl = String.fromEnvironment('UPDATE_MANIFEST_URL',
      defaultValue: 'https://ulankn8.github.io/elpay-demo/app-version.json');

  static const _url = String.fromEnvironment('API_BASE_URL');

  /// Конфигурация текущей сборки. Без --dart-define это демо-режим:
  /// сеть не используется, данные берутся из демо-реестра.
  static const AppConfig current = AppConfig(
    apiBaseUrl: _url,
    useMockData: bool.fromEnvironment('USE_MOCK', defaultValue: true),
    paymentsEnabled: bool.fromEnvironment('PAYMENTS_ENABLED'),
    realAuthEnabled: bool.fromEnvironment('REAL_AUTH_ENABLED'),
    requestTimeout: Duration(seconds: int.fromEnvironment('TIMEOUT_S', defaultValue: 20)),
    verboseLogs: bool.fromEnvironment('VERBOSE_LOGS', defaultValue: true),
  );

  bool get isDemo => useMockData;
}
