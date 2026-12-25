import '../core/cache/local_store.dart';
import '../core/clock.dart';
import '../core/failure.dart';
import '../core/logger.dart';
import '../core/net/connectivity.dart';
import '../core/net/outbox.dart';
import '../core/result.dart';
import 'api/eltolom_api.dart';
import 'models.dart';

/// Список данных пользователя: откуда грузится и как лежит в кэше.
class ProfileList<T> {
  const ProfileList._(this.key, this.source, this.fromJson, this.toJson);

  /// Ключ кэша на телефоне.
  final String key;
  final Future<List<T>> Function(ElTolomApi api) source;
  final T Function(Map<String, dynamic>) fromJson;
  final Map<String, dynamic> Function(T) toJson;

  static final notices = ProfileList<NoticeItem>._('notices', (a) => a.notices(), NoticeItem.fromJson, (n) => n.toJson());
  static final events = ProfileList<EventItem>._('events', (a) => a.events(), EventItem.fromJson, (e) => e.toJson());
  static final tickets = ProfileList<TicketItem>._('tickets', (a) => a.tickets(), TicketItem.fromJson, (t) => t.toJson());
  static final family = ProfileList<FamilyMember>._('family', (a) => a.family(), FamilyMember.fromJson, (m) => m.toJson());
  static final devices = ProfileList<DeviceItem>._('devices', (a) => a.devices(), DeviceItem.fromJson, (d) => d.toJson());
  static final addresses = ProfileList<AddressItem>._('addresses', (a) => a.addresses(), AddressItem.fromJson, (x) => x.toJson());
  static final history = ProfileList<Payment>._('history', (a) => a.history(), Payment.fromJson, (p) => p.toJson());
}

/// Изменение, которое нужно донести до сервера (сразу или из очереди).
sealed class ProfileOp {
  const ProfileOp();

  String get kind;
  Map<String, dynamic> get payload;

  /// id элемента очереди: повторная правка того же объекта заменяет
  /// прежнюю, а не копится дублями.
  String get id;

  Future<void> send(ElTolomApi api);

  static ProfileOp? fromOutbox(OutboxItem item) {
    final p = item.payload;
    return switch (item.kind) {
      SaveFamilyMember.k => SaveFamilyMember(FamilyMember.fromJson((p['member'] as Map).cast<String, dynamic>())),
      RemoveFamilyMember.k => RemoveFamilyMember('${p['id']}'),
      RevokeDevice.k => RevokeDevice('${p['id']}'),
      SaveAddress.k => SaveAddress(AddressItem.fromJson((p['address'] as Map).cast<String, dynamic>())),
      RemoveAddress.k => RemoveAddress('${p['id']}'),
      MarkNoticesRead.k => MarkNoticesRead([for (final x in (p['ids'] as List? ?? const [])) '$x']),
      ReturnTicket.k => ReturnTicket('${p['id']}'),
      _ => null,
    };
  }
}

class SaveFamilyMember extends ProfileOp {
  const SaveFamilyMember(this.member);
  final FamilyMember member;
  static const k = 'profile.family.save';
  @override
  String get kind => k;
  @override
  String get id => 'family-${member.id}';
  @override
  Map<String, dynamic> get payload => {'member': member.toJson()};
  @override
  Future<void> send(ElTolomApi api) => api.saveFamilyMember(member);
}

class RemoveFamilyMember extends ProfileOp {
  const RemoveFamilyMember(this.memberId);
  final String memberId;
  static const k = 'profile.family.remove';
  @override
  String get kind => k;
  @override
  String get id => 'family-$memberId';
  @override
  Map<String, dynamic> get payload => {'id': memberId};
  @override
  Future<void> send(ElTolomApi api) => api.removeFamilyMember(memberId);
}

class RevokeDevice extends ProfileOp {
  const RevokeDevice(this.deviceId);
  final String deviceId;
  static const k = 'profile.device.revoke';
  @override
  String get kind => k;
  @override
  String get id => 'device-$deviceId';
  @override
  Map<String, dynamic> get payload => {'id': deviceId};
  @override
  Future<void> send(ElTolomApi api) => api.revokeDevice(deviceId);
}

class SaveAddress extends ProfileOp {
  const SaveAddress(this.address);
  final AddressItem address;
  static const k = 'profile.address.save';
  @override
  String get kind => k;
  @override
  String get id => 'address-${address.id}';
  @override
  Map<String, dynamic> get payload => {'address': address.toJson()};
  @override
  Future<void> send(ElTolomApi api) => api.saveAddress(address);
}

class RemoveAddress extends ProfileOp {
  const RemoveAddress(this.addressId);
  final String addressId;
  static const k = 'profile.address.remove';
  @override
  String get kind => k;
  @override
  String get id => 'address-$addressId';
  @override
  Map<String, dynamic> get payload => {'id': addressId};
  @override
  Future<void> send(ElTolomApi api) => api.removeAddress(addressId);
}

class MarkNoticesRead extends ProfileOp {
  const MarkNoticesRead(this.ids);
  final List<String> ids;
  static const k = 'profile.notices.read';
  @override
  String get kind => k;
  @override
  String get id => 'notices-read-${ids.join(',')}';
  @override
  Map<String, dynamic> get payload => {'ids': ids};
  @override
  Future<void> send(ElTolomApi api) => api.markNoticesRead(ids);
}

class ReturnTicket extends ProfileOp {
  const ReturnTicket(this.ticketId);
  final String ticketId;
  static const k = 'profile.ticket.return';
  @override
  String get kind => k;
  @override
  String get id => 'ticket-$ticketId';
  @override
  Map<String, dynamic> get payload => {'id': ticketId};
  @override
  Future<void> send(ElTolomApi api) => api.returnTicket(ticketId);
}

/// История, лента, афиша, билеты, семья, устройства и адреса за слоем данных.
///
/// Закрывает записанный долг: эти экраны брали данные из `Demo.*` прямо
/// в состоянии, правки жили только в памяти и пропадали при перезапуске,
/// а подмена источника на боевой их не касалась. Теперь тот же путь, что
/// у счетов: кэш на телефоне сразу, затем источник [ElTolomApi]; изменения
/// уходят на сервер, а без сети — в общую очередь отложенных операций.
abstract class ProfileRepository {
  /// Сохранённое на телефоне. null — ещё ни разу не загружали.
  List<T>? cached<T>(ProfileList<T> list);

  /// Записать список в кэш (после правки на экране).
  Future<void> keep<T>(ProfileList<T> list, List<T> items);

  /// Загрузить из источника и сохранить.
  Future<Result<List<T>>> fetch<T>(ProfileList<T> list);

  /// Донести изменение до сервера; без сети — в очередь. `Ok` значит
  /// «сервер принял или примет, когда появится сеть».
  Future<Result<void>> send(ProfileOp op);

  /// Разгрузить очередь — зовётся, когда вернулась сеть.
  Future<int> flushOutbox();
}

class DefaultProfileRepository implements ProfileRepository {
  DefaultProfileRepository({required this.api, required this.store, required this.outbox, required this.connectivity, Clock? clock})
      : _clock = clock ?? systemClock;

  final ElTolomApi api;
  final LocalStore store;
  final Outbox outbox;
  final ConnectivityService connectivity;
  final Clock _clock;

  static const _tag = 'profile';

  String _key(ProfileList<Object?> l) => 'profile.${l.key}';

  @override
  List<T>? cached<T>(ProfileList<T> list) {
    final rows = store.readList(_key(list));
    if (rows == null) return null;
    try {
      return [for (final r in rows) list.fromJson(r)];
    } catch (e, st) {
      Log.e(_tag, 'битый кэш ${list.key}, перечитаем из источника', e, st);
      return null;
    }
  }

  @override
  Future<void> keep<T>(ProfileList<T> list, List<T> items) =>
      store.writeJson(_key(list), [for (final x in items) list.toJson(x)], now: _clock());

  @override
  Future<Result<List<T>>> fetch<T>(ProfileList<T> list) async {
    final r = await guard(() => list.source(api));
    if (r case Ok(:final value)) await keep(list, value);
    return r;
  }

  @override
  Future<Result<void>> send(ProfileOp op) async {
    if (!connectivity.isOnline) {
      await _queue(op);
      return const Ok(null);
    }
    final r = await guard(() => op.send(api));
    if (r case Fail(:final failure)) {
      // Удалять уже удалённое — не ошибка: ответ на первую попытку мог потеряться.
      if (failure.kind == FailureKind.notFound && op is! SaveFamilyMember && op is! SaveAddress) return const Ok(null);
      if (failure.kind == FailureKind.network || failure.kind == FailureKind.server) {
        await _queue(op);
        return const Ok(null);
      }
    }
    return r;
  }

  Future<void> _queue(ProfileOp op) async {
    await outbox.remove(op.id);
    await outbox.add(OutboxItem(id: op.id, kind: op.kind, payload: op.payload, createdAt: _clock()));
  }

  @override
  Future<int> flushOutbox() async {
    if (!connectivity.isOnline) return 0;
    return outbox.flush((item) async {
      final op = ProfileOp.fromOutbox(item);
      if (op == null) return null;
      final r = await guard(() => op.send(api));
      return r.isOk || r.failureOrNull?.kind == FailureKind.notFound;
    });
  }
}
