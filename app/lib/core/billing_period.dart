/// Расчётный период: год и месяц.
///
/// Закрывает записанный долг «период — строка»: «Сентябрь 2026» нельзя
/// было ни сортировать, ни сравнить, ни сложить в квартал, а в кыргызской
/// локали карточка счёта показывала его по-русски. Строка из источника
/// остаётся как есть (её отдаёт бэкенд), а работать с ней — через этот тип.
class BillingPeriod implements Comparable<BillingPeriod> {
  const BillingPeriod(this.year, this.month) : assert(month >= 1 && month <= 12);

  factory BillingPeriod.of(DateTime d) => BillingPeriod(d.year, d.month);

  final int year, month;

  static const _months = [
    'январ', 'феврал', 'март', 'апрел', 'ма', 'июн', //
    'июл', 'август', 'сентябр', 'октябр', 'ноябр', 'декабр',
  ];

  /// Разбор того, что приходит от служб и сервера: «2026-09», «09.2026»,
  /// «09/2026», «сентябрь 2026», «за Сентябрь 2026 г.». Не разобрали — null.
  static BillingPeriod? tryParse(String raw) {
    final v = raw.trim().toLowerCase();
    if (v.isEmpty) return null;
    final iso = RegExp(r'^(\d{4})-(\d{1,2})$').firstMatch(v);
    if (iso != null) return _make(int.parse(iso.group(1)!), int.parse(iso.group(2)!));
    final dotted = RegExp(r'^(\d{1,2})[./](\d{4})$').firstMatch(v);
    if (dotted != null) return _make(int.parse(dotted.group(2)!), int.parse(dotted.group(1)!));
    final year = RegExp(r'(\d{4})').firstMatch(v);
    if (year == null) return null;
    final words = RegExp(r'[а-яё]+').allMatches(v).map((m) => m.group(0)!);
    for (final w in words) {
      // «май»/«мая» проверяем точно: префикс «ма» совпал бы и с «март».
      if (w == 'май' || w == 'мая') return _make(int.parse(year.group(1)!), 5);
      for (var i = 0; i < 12; i++) {
        if (i == 4) continue;
        if (w.startsWith(_months[i])) return _make(int.parse(year.group(1)!), i + 1);
      }
    }
    return null;
  }

  static BillingPeriod? _make(int y, int m) => m >= 1 && m <= 12 && y > 1900 ? BillingPeriod(y, m) : null;

  /// Первое число месяца — для подписи через `S.periodText`.
  DateTime get start => DateTime(year, month);

  /// Квартал: 1–4.
  int get quarter => (month - 1) ~/ 3 + 1;

  BillingPeriod get next => month == 12 ? BillingPeriod(year + 1, 1) : BillingPeriod(year, month + 1);
  BillingPeriod get prev => month == 1 ? BillingPeriod(year - 1, 12) : BillingPeriod(year, month - 1);

  /// Машинная форма для сервера и ключей: «2026-09».
  String get key => '$year-${month.toString().padLeft(2, '0')}';

  @override
  int compareTo(BillingPeriod other) => year != other.year ? year.compareTo(other.year) : month.compareTo(other.month);

  bool operator <(BillingPeriod o) => compareTo(o) < 0;
  bool operator >(BillingPeriod o) => compareTo(o) > 0;

  @override
  bool operator ==(Object other) => other is BillingPeriod && other.year == year && other.month == month;

  @override
  int get hashCode => year * 12 + month;

  @override
  String toString() => key;
}
