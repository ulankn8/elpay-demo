import 'package:eltolom/data/demo_data.dart';
import 'package:eltolom/data/qr_receipt.dart';
import 'package:eltolom/features/payments/qr_page.dart' show sampleReceiptQr;
import 'package:flutter_test/flutter_test.dart';

/// QR с бумажной квитанции: поставщик находится по id, ИНН или названию,
/// но никогда — по одному номеру лицевого.
void main() {
  const catalog = Demo.catalog;

  test('строка 1С (ST00012): ИНН → Ошводоканал, сумма из тыйынов', () {
    final r = parseReceiptQr(sampleReceiptQr, catalog).receipt!;
    expect(r.provider.id, 'p-water');
    expect(r.account, '31-01187');
    expect(r.amount, 205);
  });

  test('строка 1С без ИНН: поставщик по названию получателя, лицевой нормализуется', () {
    final r = parseReceiptQr('ST00012|Name=МП «Ошводоканал»|PersAcc=3100562|Sum=16400', catalog).receipt!;
    expect(r.provider.id, 'p-water');
    expect(r.account, '31-00562');
    expect(r.amount, 164);
  });

  test('ссылка ElTolom: eltolom://pay', () {
    final a = parseReceiptQr('eltolom://pay?provider=p-water&account=31-01187&amount=205', catalog).receipt!;
    expect((a.provider.id, a.account, a.amount), ('p-water', '31-01187', 205));
    final b = parseReceiptQr('eltolom://pay?p=p-water&a=3101187', catalog).receipt!;
    expect((b.account, b.amount), ('31-01187', null), reason: 'без суммы — сумму введёт житель');
  });

  test('реквизиты текстом: ИНН и лицевой счёт', () {
    final r = parseReceiptQr('МП Ошводоканал ИНН 02212199410063\nЛицевой счёт: 31-01187\nСумма: 205,00', catalog).receipt!;
    expect((r.provider.id, r.account, r.amount), ('p-water', '31-01187', 205));
  });

  test('платёжная ссылка с чужого сайта — не наша квитанция', () {
    expect(parseReceiptQr('https://example.com/pay?provider=p-water&account=31-01187&amount=205', catalog).problem,
        QrProblem.notReceipt);
  });

  test('чужой QR — не квитанция', () {
    expect(parseReceiptQr('https://instagram.com/osh', catalog).problem, QrProblem.notReceipt);
    expect(parseReceiptQr('', catalog).problem, QrProblem.notReceipt);
    expect(parseReceiptQr('WIFI:S:Home;T:WPA;P:12345678;;', catalog).problem, QrProblem.notReceipt);
  });

  test('квитанция службы, которой нет в каталоге', () {
    expect(parseReceiptQr('ST00012|Name=ОсОО Неизвестно|PayeeINN=99999999999999|PersAcc=1234567|Sum=100', catalog).problem,
        QrProblem.unknownProvider);
  });

  test('номер не по формату поставщика — не платим наугад', () {
    expect(parseReceiptQr('ST00012|PayeeINN=02212199410063|PersAcc=31-0118|Sum=20500', catalog).problem, QrProblem.badAccount);
  });

  test('один лицевой без поставщика не угадывается', () {
    expect(parseReceiptQr('Лицевой счёт: 31-01187', catalog).problem, QrProblem.notReceipt);
  });
}
