import 'package:flutter/foundation.dart';

import 'models.dart';

/// Что удалось прочитать из QR-кода на бумажной квитанции.
@immutable
class QrReceipt {
  const QrReceipt({required this.provider, required this.account, this.amount});

  final ProviderItem provider;

  /// Лицевой счёт в каноническом виде поставщика ('3101187' → '31-01187').
  final String account;

  /// Сумма к оплате, если квитанция её указывает.
  final double? amount;
}

/// Почему QR не подошёл. Экран показывает причину и продолжает сканировать.
enum QrProblem {
  /// Это не квитанция: ссылка на сайт, визитка, чужой формат.
  notReceipt,

  /// Квитанция прочитана, но такого поставщика нет в каталоге.
  unknownProvider,

  /// Поставщик найден, но лицевой счёт не подходит под его формат.
  badAccount,
}

/// Результат разбора: либо квитанция, либо причина.
@immutable
class QrParse {
  const QrParse.ok(QrReceipt this.receipt) : problem = null;
  const QrParse.fail(QrProblem this.problem) : receipt = null;

  final QrReceipt? receipt;
  final QrProblem? problem;
}

/// Разбор QR-кода квитанции. Чистая функция без Flutter-виджетов и сети,
/// поэтому все форматы проверяются обычными юнит-тестами.
///
/// Понимает три вида:
/// 1. ссылку ЭлPay: `elpay://pay?provider=p-water&account=31-01187&amount=205`
///    (то же с `https://elpay.kg/pay?...`) — её печатают службы, подключённые к ЭлPay;
/// 2. платёжную строку «ST00012|Name=…|PayeeINN=…|PersAcc=…|Sum=20500»,
///    которую формирует 1С (сумма — в тыйынах);
/// 3. любой текст с ИНН поставщика и лицевым счётом — на случай, если
///    служба печатает реквизиты как есть.
///
/// Поставщик ищется по id, затем по ИНН, затем по названию — никогда
/// не угадывается по одному номеру лицевого: у разных служб форматы
/// пересекаются, и платёж ушёл бы не туда.
QrParse parseReceiptQr(String raw, Catalog catalog) {
  final text = raw.trim();
  if (text.isEmpty) return const QrParse.fail(QrProblem.notReceipt);

  final fields = _linkFields(text) ?? _gostFields(text) ?? _looseFields(text);
  if (fields == null) return const QrParse.fail(QrProblem.notReceipt);

  final account = fields.account;
  if (account == null || account.trim().isEmpty) return const QrParse.fail(QrProblem.notReceipt);

  final provider = _findProvider(fields, catalog);
  if (provider == null) return const QrParse.fail(QrProblem.unknownProvider);
  if (!provider.mask.matches(account)) return const QrParse.fail(QrProblem.badAccount);

  final amount = fields.amount;
  return QrParse.ok(QrReceipt(
    provider: provider,
    account: provider.mask.normalize(account),
    amount: amount != null && amount > 0 ? amount : null,
  ));
}

class _Fields {
  _Fields({this.providerId, this.inn, this.name, this.account, this.amount});
  final String? providerId, inn, name, account;
  final double? amount;
}

_Fields? _linkFields(String text) {
  final uri = Uri.tryParse(text);
  if (uri == null) return null;
  final isElpay = uri.scheme == 'elpay' ||
      ((uri.scheme == 'https' || uri.scheme == 'http') && uri.host.endsWith('elpay.kg') && uri.path.startsWith('/pay'));
  if (!isElpay) return null;
  final q = uri.queryParameters;
  return _Fields(
    providerId: q['provider'] ?? q['p'],
    inn: q['inn'],
    account: q['account'] ?? q['a'],
    amount: _number(q['amount'] ?? q['s']),
  );
}

_Fields? _gostFields(String text) {
  if (!text.startsWith('ST0001')) return null;
  final map = <String, String>{};
  for (final part in text.substring(text.indexOf('|') + 1).split('|')) {
    final eq = part.indexOf('=');
    if (eq <= 0) continue;
    map[part.substring(0, eq).trim().toLowerCase()] = part.substring(eq + 1).trim();
  }
  final sum = _number(map['sum']);
  return _Fields(
    inn: map['payeeinn'],
    name: map['name'],
    account: map['persacc'] ?? map['personalaccount'] ?? map['ls'] ?? map['account'],
    amount: sum == null ? null : sum / 100,
  );
}

final _innRe = RegExp(r'(?:ИНН|INN)\D{0,3}(\d{14})', caseSensitive: false);
final _accRe = RegExp(r'(?:лицевой(?:\s+сч[её]т)?|л/с|лс|persacc|account)\D{0,3}([0-9A-Za-zА-Яа-я][0-9A-Za-zА-Яа-я\- ]{3,18}[0-9])',
    caseSensitive: false);
final _sumRe = RegExp(r'(?:сумма|к оплате|sum)\D{0,3}(\d[\d\s]*(?:[.,]\d{1,2})?)', caseSensitive: false);

_Fields? _looseFields(String text) {
  final inn = _innRe.firstMatch(text)?.group(1);
  final acc = _accRe.firstMatch(text)?.group(1);
  if (inn == null || acc == null) return null;
  return _Fields(inn: inn, account: acc.trim(), amount: _number(_sumRe.firstMatch(text)?.group(1)));
}

double? _number(String? v) {
  if (v == null) return null;
  return double.tryParse(v.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.'));
}

String _fold(String s) => s.toLowerCase().replaceAll(RegExp(r'[«»"\s]|мп|оао|ооо'), '').replaceAll('ё', 'е');

ProviderItem? _findProvider(_Fields f, Catalog catalog) {
  if (f.providerId != null) {
    final p = catalog.providerById(f.providerId!);
    if (p != null) return p;
  }
  if (f.inn != null) {
    for (final p in catalog.providers) {
      if (p.requisites.any((r) => r.label == 'ИНН' && r.value.trim() == f.inn)) return p;
    }
  }
  if (f.name != null && f.name!.trim().isNotEmpty) {
    final want = _fold(f.name!);
    for (final p in catalog.providers) {
      final names = [p.title, for (final r in p.requisites) if (r.label == 'Получатель') r.value];
      if (names.any((n) => _fold(n) == want)) return p;
    }
  }
  return null;
}
