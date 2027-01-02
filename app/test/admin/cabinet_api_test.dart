import 'dart:async';
import 'dart:convert';

import 'package:eltolom/admin/data/cabinet_api.dart';
import 'package:eltolom/admin/data/models.dart' show Role;
import 'package:eltolom/core/failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Клиент сервера кабинета против договорённости из server/README.md.
void main() {
  late http.Request sent;

  CabinetApi api(Object? body, {int code = 200, String base = '/api', String page = 'https://app.eltolom.kg/admin/?v=1#/svc/pay?eltolom=ok'}) => CabinetApi(
    baseUrl: base,
    page: Uri.parse(page),
    client: MockClient((r) async {
      sent = r;
      return http.Response.bytes(utf8.encode(body is String ? body : jsonEncode(body)), code);
    }),
  );

  const off = {'org': 'ovk', 'status': 'off', 'shop': null, 'test': null, 'cabinetUrl': null, 'connectedAt': null};

  test('адрес: относительный считается от страницы, полный берётся как есть', () async {
    await api(off).link('ovk');
    expect('${sent.url}', 'https://app.eltolom.kg/api/cabinet/eltolom?org=ovk');
    await api(off, base: '/api/').link('ovk');
    expect('${sent.url}', 'https://app.eltolom.kg/api/cabinet/eltolom?org=ovk');
    await api(off, base: 'https://test.eltolom.kg/api').link('ovk');
    expect('${sent.url}', 'https://test.eltolom.kg/api/cabinet/eltolom?org=ovk');
  });

  test('вход и выход: почта и код уходят в теле, а не в адресе', () async {
    final r = await api({'email': 'jypar@oshvodokanal.kg', 'name': 'Жыпар', 'org': 'ovk', 'admin': false}).login('jypar@oshvodokanal.kg', '4815');
    expect((r.valueOrNull!.orgId, r.valueOrNull!.role), ('ovk', Role.staff));
    expect(sent.method, 'POST');
    expect('${sent.url}', 'https://app.eltolom.kg/api/cabinet/login');
    expect(sent.headers['content-type'], contains('application/json'));
    expect(jsonDecode(sent.body), {'email': 'jypar@oshvodokanal.kg', 'code': '4815'});

    expect((await api(<String, Object?>{}).logout()).isOk, isTrue);
    expect('${sent.method} ${sent.url.path}', 'POST /api/cabinet/logout');
  });

  test('подключение: off с пустыми полями и on со временем по местным часам', () async {
    final none = (await api(off).link('ovk')).valueOrNull!;
    expect((none.status, none.shop, none.test, none.cabinetUrl, none.connectedAt), (LinkStatus.off, '', false, null, null));

    final l = (await api({
      'org': 'ovk',
      'status': 'on',
      'shop': 'Ошводоканал',
      'test': true,
      'cabinetUrl': 'https://eltolom.kg/cabinet/test/programs/7',
      'connectedAt': '2026-12-25T15:00:00Z',
    }).link('ovk')).valueOrNull!;
    expect((l.status, l.shop, l.test, l.cabinetUrl), (LinkStatus.on, 'Ошводоканал', true, 'https://eltolom.kg/cabinet/test/programs/7'));
    expect(l.connectedAt!.isUtc, isFalse);
    expect(l.connectedAt!.toUtc(), DateTime.utc(2026, 12, 25, 15));
  });

  test('начать подключение: POST с кодом службы, в ответ адрес', () async {
    expect((await api({'url': 'https://eltolom.kg/connect?x=1'}).connect('sch5')).valueOrNull, 'https://eltolom.kg/connect?x=1');
    expect('${sent.method} ${sent.url}', 'POST https://app.eltolom.kg/api/cabinet/eltolom/connect?org=sch5');
  });

  test('адрес не на сайт не открываем', () async {
    for (final bad in ['javascript:alert(1)', 'data:text/html,x', '', '/connect', null]) {
      expect((await api({'url': bad}).connect('ovk')).failureOrNull?.kind, FailureKind.server, reason: '$bad');
      expect((await api({...off, 'status': 'on', 'cabinetUrl': bad}).link('ovk')).valueOrNull!.cabinetUrl, isNull, reason: '$bad');
    }
  });

  test('платежи: все статусы, а незнакомый не прячет список', () async {
    Map<String, Object?> p(String status) => {
      'receiptNo': '261225-7F3A9C',
      'account': '31-00562',
      'amount': 205,
      'status': status,
      'test': true,
      'createdAt': '2026-12-25T15:00:00Z',
      'paidAt': null,
    };
    final names = ['creating', 'waiting', 'paid', 'check', 'expired', 'failed', 'refunded', 'новый статус'];
    final list = (await api({'items': names.map(p).toList()}).payments('ovk')).valueOrNull!;
    expect(sent.url.path, '/api/cabinet/payments');
    expect(list.map((x) => x.status), AppPaymentStatus.values);
    final first = list.first;
    expect((first.receiptNo, first.account, first.amount, first.test), ('261225-7F3A9C', '31-00562', 205.0, true));
    expect(first.createdAt.toUtc(), DateTime.utc(2026, 12, 25, 15));
  });

  test('ошибки сервера различаются: вход, чужая служба, поле, сбой', () async {
    Future<AppFailure> fail(Object body, int code) async => (await api(body, code: code).link('ovk')).failureOrNull!;
    var f = await fail({'message': 'нужен вход'}, 401);
    expect((f.kind, f.code), (FailureKind.auth, '401'));
    f = await fail({'message': 'чужая служба'}, 403);
    expect((f.kind, f.code), (FailureKind.auth, '403'));
    f = await fail({'field': 'code', 'message': 'Код не подошёл'}, 400);
    expect((f.kind, f.field, f.message), (FailureKind.validation, 'code', 'Код не подошёл'));
    expect((await fail('<html>', 400)).kind, FailureKind.validation);
    expect((await fail('<html>', 404)).kind, FailureKind.notFound);
    expect((await fail('<html>', 502)).kind, FailureKind.server);
    // Сайт без сервера отдаёт на любой адрес свою страницу с кодом 200.
    expect((await fail('<!DOCTYPE html>', 200)).kind, FailureKind.server);
    expect((await fail({'status': 'paused'}, 200)).kind, FailureKind.server);
    expect((await fail({'org': 'ovk'}, 200)).kind, FailureKind.server);
  });

  test('нет связи и молчащий сервер — ошибка, а не вечная загрузка', () async {
    CabinetApi over(MockClientHandler h) =>
        CabinetApi(baseUrl: '/api', page: Uri.parse('https://app.eltolom.kg/admin/'), client: MockClient(h), timeout: const Duration(milliseconds: 20));
    expect((await over((_) async => throw http.ClientException('нет')).link('ovk')).failureOrNull?.kind, FailureKind.network);
    expect((await over((_) => Completer<http.Response>().future).link('ovk')).failureOrNull?.kind, FailureKind.network);
  });
}
