import 'package:eltolom/core/billing_period.dart';
import 'package:eltolom/core/l10n/s.dart';
import 'package:flutter_test/flutter_test.dart';

/// Период из строки источника: сравнение, кварталы и подпись на языке интерфейса.
void main() {
  test('разбирает форматы служб и сервера', () {
    expect(BillingPeriod.tryParse('сентябрь 2026'), const BillingPeriod(2026, 9));
    expect(BillingPeriod.tryParse('Сентябрь 2026'), const BillingPeriod(2026, 9));
    expect(BillingPeriod.tryParse('за август 2026 г.'), const BillingPeriod(2026, 8));
    expect(BillingPeriod.tryParse('2026-09'), const BillingPeriod(2026, 9));
    expect(BillingPeriod.tryParse('09.2026'), const BillingPeriod(2026, 9));
    expect(BillingPeriod.tryParse('3/2026'), const BillingPeriod(2026, 3));
    expect(BillingPeriod.tryParse('май 2026'), const BillingPeriod(2026, 5));
    expect(BillingPeriod.tryParse('март 2026'), const BillingPeriod(2026, 3), reason: '«ма» не должно съесть март');
    expect(BillingPeriod.tryParse('мая 2026'), const BillingPeriod(2026, 5));
  });

  test('мусор — null, а не выдуманный месяц', () {
    expect(BillingPeriod.tryParse(''), isNull);
    expect(BillingPeriod.tryParse('сентябрь'), isNull);
    expect(BillingPeriod.tryParse('2026-13'), isNull);
    expect(BillingPeriod.tryParse('абонентская плата 2026'), isNull);
  });

  test('сортируется, сравнивается и складывается в кварталы', () {
    final list = ['октябрь 2026', 'август 2026', 'декабрь 2025', 'сентябрь 2026'].map((s) => BillingPeriod.tryParse(s)!).toList()..sort();
    expect(list.map((p) => p.key), ['2025-12', '2026-08', '2026-09', '2026-10']);
    expect(const BillingPeriod(2026, 9).quarter, 3);
    expect(const BillingPeriod(2026, 12).next, const BillingPeriod(2027, 1));
    expect(const BillingPeriod(2026, 1).prev, const BillingPeriod(2025, 12));
    expect(const BillingPeriod(2026, 9) < const BillingPeriod(2026, 10), isTrue);
  });

  test('подпись на кыргызском собирается заново, а не остаётся русской строкой', () {
    final ky = SKy(), ru = SRu();
    expect(ru.periodLabel('сентябрь 2026'), ru.periodText(DateTime(2026, 9)));
    expect(ky.periodLabel('сентябрь 2026'), ky.periodText(DateTime(2026, 9)));
    expect(ky.periodLabel('2026-09'), ky.periodText(DateTime(2026, 9)));
    expect(ky.periodLabel('нестандартно'), ky.tr('нестандартно'), reason: 'неразобранное идёт через словарь, как раньше');
  });
}
