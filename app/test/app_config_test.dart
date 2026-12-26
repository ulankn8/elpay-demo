import 'package:eltolom/core/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// Адрес сервера обязателен для боевой сборки: умолчания нет, иначе данные
/// жителей уйдут на сервер, который никто не выбирал. В настоящей сборке то же
/// условие проверяет компилятор — [AppConfig.current] объявлен константой.
void main() {
  AppConfig config({required bool mock, required String url, bool payments = false}) => AppConfig(
        apiBaseUrl: url,
        useMockData: mock,
        paymentsEnabled: payments,
        realAuthEnabled: false,
        requestTimeout: const Duration(seconds: 1),
        verboseLogs: false,
      );

  test('боевая сборка без API_BASE_URL не собирается', () {
    expect(() => config(mock: false, url: ''),
        throwsA(isA<AssertionError>().having((e) => '${e.message}', 'message', contains('API_BASE_URL'))));
  });

  test('с адресом боевая конфигурация собирается', () {
    expect(config(mock: false, url: 'https://api.example.com/v1').isDemo, isFalse);
  });

  test('настоящая оплата без API_BASE_URL не собирается', () {
    expect(() => config(mock: true, url: '', payments: true),
        throwsA(isA<AssertionError>().having((e) => '${e.message}', 'message', contains('PAYMENTS_ENABLED'))));
  });

  test('настоящая оплата поверх демонстрационных счетов собирается', () {
    final c = config(mock: true, url: '/api', payments: true);
    expect((c.isDemo, c.paymentsEnabled), (true, true));
  });

  test('демо работает без адреса, и адреса по умолчанию нет', () {
    expect(AppConfig.current.isDemo, isTrue);
    expect(AppConfig.current.apiBaseUrl, isEmpty);
  });
}
