/// Откуда приложение берёт данные и как себя ведёт в этой сборке.
///
/// Значения приходят из --dart-define, поэтому одна и та же сборка
/// превращается в демо или в боевую без правок кода:
/// `flutter build apk --dart-define=USE_MOCK=false --dart-define=API_BASE_URL=…`
///
/// Адреса сервера по умолчанию нет намеренно: данные жителей не должны
/// уйти на сервер, который никто не выбирал. Боевая сборка
/// (`USE_MOCK=false`) и сборка с настоящей оплатой (`PAYMENTS_ENABLED=true`)
/// без `API_BASE_URL` останавливаются с ошибкой компиляции: [current] —
/// константа, и `assert` ниже проверяет компилятор.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    required this.useMockData,
    required this.paymentsEnabled,
    required this.requestTimeout,
    required this.verboseLogs,
    this.updateManifestUrl = _updateUrl,
  }) : assert(useMockData || apiBaseUrl != '',
            'Боевая сборка (USE_MOCK=false) требует адрес сервера: '
            '--dart-define=API_BASE_URL=https://…'),
        assert(!paymentsEnabled || apiBaseUrl != '',
            'Настоящая оплата (PAYMENTS_ENABLED=true) требует адрес сервера: '
            '--dart-define=API_BASE_URL=https://…');

  /// Адрес сервера. В демо пустой: сеть не используется. Веб-сборке,
  /// которая лежит на том же сервере, хватает относительного («/api»).
  final String apiBaseUrl;

  /// true — данные берутся из демо-реестра, сеть не нужна.
  final bool useMockData;

  /// true — оплата настоящая, через сервер [apiBaseUrl]; false — заглушка.
  ///
  /// От [useMockData] не зависит: пока начислений на сервере нет, счета
  /// остаются демонстрационными, а деньги по ним идут настоящие.
  final bool paymentsEnabled;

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
    requestTimeout: Duration(seconds: int.fromEnvironment('TIMEOUT_S', defaultValue: 20)),
    verboseLogs: bool.fromEnvironment('VERBOSE_LOGS', defaultValue: true),
  );

  bool get isDemo => useMockData;

  /// Сервер есть — вход идёт только через него: он и решает, демонстрационный
  /// вход или настоящий. Отдельного флага нет, чтобы его нельзя было забыть.
  bool get hasServer => apiBaseUrl.isNotEmpty;
}
