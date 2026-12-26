import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/analytics.dart';
import '../core/cache/local_store.dart';
import '../core/failure.dart';
import '../core/ids.dart';
import '../core/logger.dart';
import '../core/result.dart';
import '../data/models.dart';
import 'providers.dart';

/// Начатые платежи через банк, исход которых ещё не известен.
///
/// Человек платит в другом приложении, а наше за это время закрывают или
/// выгружают. Поэтому платёж записывается ДО первого запроса и живёт, пока
/// сервер не скажет, чем он кончился: отметка счёта и строка истории
/// появляются один раз — с экрана ожидания, при возврате или при запуске.
class PendingPaysNotifier extends Notifier<List<PendingPay>> {
  static const _tag = 'pending-pays';

  /// Сколько человек ждёт ответа о прошлых попытках.
  static const _patience = Duration(seconds: 10);

  /// Обход уже идёт: возврат в приложение может случиться раньше, чем
  /// закончился обход при запуске.
  bool _sweeping = false;

  /// Пока шёл обход, попросили полный: пройдём ещё раз.
  bool _again = false;

  /// Когда последний раз узнали, не вернула ли служба деньги.
  DateTime? _askedPaid;

  /// То же о платежах старше месяца.
  DateTime? _askedOld;

  /// Платежи, которые прямо сейчас создаются. Спрашивать о них рано: сервер
  /// ответил бы «не знаю такого», и запись пропала бы вместе с платежом.
  /// Список, а не множество: один ключ могут отправлять два нажатия сразу.
  final _starting = <IdempotencyKey>[];

  /// Сколько раз платёж отправляли. Ответ «не знаю такого» на вопрос, заданный
  /// до отправки, после неё уже неправда.
  final _tries = <IdempotencyKey, int>{};

  @override
  List<PendingPay> build() {
    _askedPaid = _askedOld = null;
    // Заглушка отвечает сразу: незаконченных платежей в демо не бывает.
    if (!ref.watch(bankPayProvider)) return const [];
    final out = <PendingPay>[];
    for (final row in ref.watch(localStoreProvider).readList(CacheKeys.pendingPays) ?? const <Map<String, dynamic>>[]) {
      try {
        out.add(PendingPay.fromJson(row));
      } catch (e, st) {
        // Одна битая запись не должна терять остальные платежи.
        Log.e(_tag, 'запись о платеже не разобралась, пропускаем', e, st);
      }
    }
    return out;
  }

  /// Неоконченный платёж за то же самое: его открывают вместо второго.
  PendingPay? openFor(PayRecipient to, {required double amount, String billId = ''}) {
    final same = state.where((p) => p.isOpen && p.sameDebt(to, amount: amount, billId: billId)).toList();
    // По этому счёту деньги уже пришли — это важнее попытки, которая ждёт.
    return same.where((p) => p.hasMoney).firstOrNull ?? same.firstOrNull;
  }

  /// Прошлые попытки оплатить то же самое, которые кончились ничем. Банк мог
  /// подтвердить их с опозданием, и тогда вторая оплата — лишняя.
  /// Отдаёт попытку, по которой деньги всё-таки пришли, или отказ сети:
  /// пока о прошлой попытке неизвестно, новую не заводим.
  Future<Result<PendingPay?>> _askClosed(PayRecipient to, {required double amount, required String billId}) async {
    final olds = state.where((p) => p.sameDebt(to, amount: amount, billId: billId)).toList();

    Future<Result<PendingPay?>> ask() async {
      Result<PendingPay?> answer = const Ok(null);
      final asked = [for (final old in olds) refresh(old).then((result) => (old, result))];
      await for (final (old, result) in Stream.fromFutures(asked)) {
        switch (result) {
          case Ok(:final value):
            final now = old.copyWith(order: value);
            if (now.hasMoney) return Ok(now);
          case Fail(:final failure) when failure.kind != FailureKind.notFound:
            answer = Fail(failure);
          case Fail():
            break;
        }
      }
      return answer;
    }

    return ask().timeout(_patience, onTimeout: () => const Fail(AppFailure.network()));
  }

  /// Начать платёж или продолжить начатый.
  Future<Result<PendingPay>> start({
    required PayRecipient to,
    required Payment record,
    String billId = '',
  }) async {
    // Выход из аккаунта подменяет ref: по прежнему видно, что ждать уже некому.
    final mine = ref;
    if (billId.isNotEmpty) {
      // Тот же долг начали платить по реквизитам, а теперь — со счёта. Ясно,
      // какое начисление закрыть, и не только открытой попыткой: деньги могут
      // прийти и по прошлой. Без ответа сервера месяц той попытки неизвестен.
      for (final p in state.toList()) {
        if (p.billId.isEmpty && p.order != null && p.sameDebt(to, amount: record.amount, billId: billId)) {
          await _put(p.copyWith(billId: billId, record: record));
        }
      }
    }
    var known = openFor(to, amount: record.amount, billId: billId);
    if (known?.order != null) return Ok(known!);
    if (known != null &&
        ((known.record.amount - record.amount).abs() >= 0.01 || known.billId.isEmpty && billId.isNotEmpty)) {
      // Ответа сервера не было, а сумма счёта с тех пор изменилась или платят
      // уже со счёта. QR той попытки никто не видел, заплатить по ней нельзя —
      // забываем.
      await _remove(known);
      known = null;
    }

    if (known == null) {
      final closed = await _askClosed(to, amount: record.amount, billId: billId);
      if (!mine.mounted) return const Fail(AppFailure(FailureKind.cancelled));
      switch (closed) {
        case Ok(value: final pay?):
          return Ok(pay);
        case Fail(:final failure):
          return Fail(failure);
        case Ok():
          break;
      }
      // Пока спрашивали, платёж за это же могли начать с другого экрана.
      final other = openFor(to, amount: record.amount, billId: billId);
      if (other?.order != null) return Ok(other!);
      known = other;
    }

    final pay = known ??
        PendingPay(
          key: ref.read(idGenProvider).key('payments.pay'),
          to: to,
          record: record,
          startedAt: ref.read(clockProvider)(),
          billId: billId,
        );
    _starting.add(pay.key);
    _tries.update(pay.key, (n) => n + 1, ifAbsent: () => 1);
    if (known == null) {
      // Сначала запомнить, потом идти в сеть: если ответ потеряется, повтор
      // пойдёт с ТЕМ ЖЕ ключом и второго платежа не заведёт.
      await _put(pay);
      ref.read(analyticsProvider).track(AnalyticsEvent.payStarted(record.amount, billId.isEmpty ? 0 : 1));
    }

    final result = await ref
        .read(paymentsRepoProvider)
        .payTo(pay.to, amount: pay.record.amount, key: pay.key)
        .whenComplete(() => _starting.remove(pay.key));
    if (!mine.mounted) return const Fail(AppFailure(FailureKind.cancelled));
    switch (result) {
      case Ok(value: PayResult(:final order?)):
        return Ok(await _apply(pay.key, order) ?? pay.copyWith(order: order));
      case Ok():
        return const Fail(AppFailure.server('ответ без платежа'));
      case Fail(:final failure):
        Log.w(_tag, 'платёж ${pay.key.value} не начат: ${failure.message}');
        // Сервер отказал определённо — платежа нет. Молчание сети, сбой и
        // «слишком часто» ничего не значат: платёж мог и создаться с прошлого
        // раза, запись остаётся ради ключа.
        final refused = const [FailureKind.validation, FailureKind.notFound, FailureKind.auth].contains(failure.kind);
        if (refused && failure.code != '429') await _remove(pay);
        return Fail(failure);
    }
  }

  /// Спросить сервер, чем кончился платёж, и довести его до конца.
  Future<Result<PayOrder>> refresh(PendingPay pay) async {
    final mine = ref;
    final tries = _tries[pay.key];
    final result = await ref.read(paymentsRepoProvider).status(pay.key);
    if (!mine.mounted) return const Fail(AppFailure(FailureKind.cancelled));
    switch (result) {
      case Ok(value: PayResult(:final order?)):
        return Ok((await _apply(pay.key, order))?.order ?? order);
      case Ok():
        return const Fail(AppFailure.server('ответ без платежа'));
      case Fail(:final failure):
        // Сервер такого платежа не знает: ждать нечего. Но если за время
        // вопроса платёж отправили, ответ уже устарел.
        if (failure.kind == FailureKind.notFound && !_starting.contains(pay.key) && _tries[pay.key] == tries) {
          await _remove(pay);
        }
        return Fail(failure);
    }
  }

  /// Деньги могут прийти в ближайшие минуты: по коду с этого экрана платит
  /// другой телефон, или банк подтверждает только что закрытый платёж.
  bool _soon(PendingPay pay) => switch (pay.order?.status) {
        OrderStatus.creating || OrderStatus.waiting => true,
        OrderStatus.expired || OrderStatus.failed =>
          ref.read(clockProvider)().isBefore(pay.dueAt.add(const Duration(hours: 1))),
        _ => false,
      };

  /// Есть о чём спрашивать, не дожидаясь возврата в приложение.
  bool get hurried => state.any(_soon);

  /// Обойти всё незаконченное: при запуске и при возврате в приложение.
  /// [soon] — только то, что может решиться в ближайшие минуты.
  Future<void> sweep({bool soon = false}) async {
    if (_sweeping) {
      _again = _again || !soon;
      return;
    }
    _sweeping = true;
    try {
      await _round(soon: soon);
      while (_again) {
        _again = false;
        await _round(soon: false);
      }
    } finally {
      _sweeping = _again = false;
    }
  }

  Future<void> _round({required bool soon}) async {
    final mine = ref;
    for (final pay in [...state]) {
      if (_starting.contains(pay.key) || (soon && !_soon(pay))) continue;
      final result = await refresh(pay);
      if (!mine.mounted) return;
      final fresh = state.where((p) => p.key == pay.key).firstOrNull;
      if (result.isOk && fresh != null && _finished(fresh)) await _remove(fresh);
    }
    if (!soon) await _askRefunds(mine);
  }

  /// Служба вернула деньги за оплаченное: узнать об этом можно только у сервера.
  /// О платежах за месяц — при каждом обходе, о старых — раз в сутки. Обходы
  /// подряд (вернулись в приложение и сразу открыли историю) — один вопрос.
  Future<void> _askRefunds(Ref mine) async {
    final now = ref.read(clockProvider)();
    bool due(DateTime? last, Duration every) => last == null || now.difference(last).abs() >= every;
    if (!due(_askedPaid, const Duration(seconds: 5))) return;
    final old = due(_askedOld, const Duration(days: 1));
    final from = now.subtract(const Duration(days: 30));
    final rows = ref.read(historyProvider).where((p) => p.methodId == Payment.viaBank && (old || p.date.isAfter(from)));
    for (final row in rows.toList()) {
      final result = await ref.read(paymentsRepoProvider).status(IdempotencyKey.raw(row.id));
      if (!mine.mounted) return;
      if (result.failureOrNull?.isRetryable ?? false) return; // связи нет: спросим в следующий раз
      final refunded = result.valueOrNull?.order?.status == OrderStatus.refunded;
      if (refunded != row.refunded && result.isOk) await _setRefunded(mine, row.id, refunded);
      if (!mine.mounted) return;
    }
    _askedPaid = now;
    if (old) _askedOld = now;
  }

  /// Деньги вернули – строка истории говорит об этом, а счёт снова ждёт оплаты.
  /// Служба может и снять отметку о возврате: тогда всё обратно.
  Future<void> _setRefunded(Ref mine, String id, bool refunded) async {
    Payment? row() => ref.read(historyProvider).where((p) => p.id == id).firstOrNull;
    final billId = row()?.billId ?? '';
    // Сначала счёт: не вышло – строка прежняя, и в следующий раз спросим снова.
    if (refunded) {
      final again = ref.read(historyProvider).any((p) => p.id != id && p.billId == billId && !p.refunded);
      if (billId.isNotEmpty && !again && !await _reopen(mine, billId)) return;
    } else if (!await _markPaid(mine, billId, row()?.receiptNo ?? '')) {
      return;
    }
    if (!mine.mounted) return;
    if (row() case final fresh?) {
      ref.read(historyProvider.notifier)
          .replace(fresh.copyWith(status: refunded ? PayStatus.refunded : PayStatus.success));
    }
  }

  Future<bool> _reopen(Ref mine, String billId) async {
    if (!await _billsLoaded(mine)) return false;
    final bill = ref.read(billsProvider).value?.billById(billId);
    if (bill == null || !bill.paid) return true;
    return (await ref.read(billsProvider.notifier).reopen(billId)).isOk;
  }

  /// Больше не спрашиваем: служба вернула деньги или закрытый платёж ждали
  /// достаточно. О том, что ещё ждёт оплаты, решает сервер, а не часы телефона.
  bool _finished(PendingPay pay) => switch (pay.order?.status) {
        OrderStatus.refunded => true,
        OrderStatus.expired || OrderStatus.failed || OrderStatus.check =>
          ref.read(clockProvider)().isAfter(pay.askUntil),
        _ => false,
      };

  /// Записать свежее состояние; пришли деньги — отметить и убрать запись.
  /// Отдаёт запись, какой она стала.
  ///
  /// null — записи уже нет: платёж довели до конца раньше (экран и обход при
  /// возврате спрашивают одновременно) или человек вышел из аккаунта.
  /// В обоих случаях трогать историю и счета второй раз нельзя.
  Future<PendingPay?> _apply(IdempotencyKey key, PayOrder order) async {
    final mine = ref;
    // Берём запись, какая она сейчас: пока ждали ответ, её могли привязать к счёту.
    final was = state.where((p) => p.key == key).firstOrNull;
    if (was == null) return null;
    final pay = was.copyWith(
      // Номер набрали руками: какой месяц закроет оплата, решил сервер.
      to: was.to.period.isEmpty ? was.to.withPeriod(order.period) : null,
      order: order,
      startedAt: was.order == null ? ref.read(clockProvider)() : null,
    );
    // Ответ опоздал: о деньгах уже знаем, а он ещё о времени до них.
    if (was.hasMoney && !pay.hasMoney && order.status != OrderStatus.refunded) return was;
    await _put(pay);
    if (order.status == OrderStatus.paid && mine.mounted) _receipt(pay, order);
    if (mine.mounted) await _close(mine);
    return pay;
  }

  void _receipt(PendingPay pay, PayOrder order) {
    // id строки истории — ключ платежа: если приложение закроют посреди
    // отметки, при следующем запуске вторая квитанция не появится.
    // Тот же платёж бывает и под другим ключом: оплатили по номеру счёта, а
    // потом нажали «Оплатить» на самом счёте. Его узнаём по квитанции.
    final known = ref
        .read(historyProvider)
        .where((p) => p.id == pay.key.value || (p.methodId == Payment.viaBank && p.receiptNo == order.receiptNo))
        .firstOrNull;
    if (known != null && known.billId.isEmpty && pay.billId.isNotEmpty) {
      // Разовую оплату привязали к счёту уже после квитанции.
      ref.read(historyProvider.notifier).replace(known.copyWith(billId: pay.billId));
    }
    if (known == null) {
      ref.read(historyProvider.notifier).add([
        Payment(
          id: pay.key.value,
          title: pay.record.title,
          cat: pay.record.cat,
          amount: order.amount,
          date: order.paidAt?.toLocal() ?? ref.read(clockProvider)(),
          methodId: Payment.viaBank,
          receiptNo: order.receiptNo,
          objectId: pay.record.objectId,
          account: pay.record.account,
          period: pay.record.period,
          test: order.test,
          billId: pay.billId,
        ),
      ]);
      ref.read(analyticsProvider).track(AnalyticsEvent.payDone(order.amount, Payment.viaBank));
    }
  }

  /// Отметить счета оплаченных попыток и убрать их записи.
  ///
  /// Пока по другому коду за тот же долг ещё можно заплатить, запись остаётся:
  /// по ней экран с этим кодом узнаёт, что платить уже не нужно.
  Future<void> _close(Ref mine) async {
    for (final pay in state.where((p) => p.order?.status == OrderStatus.paid).toList()) {
      final marked = await _markPaid(mine, pay.billId, pay.order!.receiptNo);
      if (!mine.mounted) return;
      final rival = state.any((p) =>
          p.isOpen && !p.hasMoney && p.sameDebt(pay.to, amount: pay.record.amount, billId: pay.billId));
      if (marked && !rival) await _remove(pay);
    }
  }

  /// false — отметить пока не вышло: запись остаётся до следующего обхода.
  Future<bool> _markPaid(Ref mine, String billId, String receiptNo) async {
    if (billId.isEmpty) return true;
    if (!await _billsLoaded(mine)) return false;
    final bill = ref.read(billsProvider).value?.billById(billId);
    // Счёт отключили, пока ждали банк, или он уже отмечен.
    if (bill == null || bill.paid) return true;
    return (await ref.read(billsProvider.notifier).markPaid([billId], receiptNo: receiptNo)).isOk;
  }

  /// При запуске начисления ещё читаются, и отметка поверх незаконченной
  /// загрузки пропала бы вместе с ней.
  Future<bool> _billsLoaded(Ref mine) async {
    try {
      await ref.read(billsProvider.future).timeout(const Duration(seconds: 20));
      return mine.mounted;
    } catch (e) {
      Log.w(_tag, 'начисления не загрузились, отметим счёт позже: $e');
      return false;
    }
  }

  Future<void> _put(PendingPay pay) => _save([
        for (final p in state)
          if (p.key == pay.key) pay else p,
        if (!state.any((p) => p.key == pay.key)) pay,
      ]);

  Future<void> _remove(PendingPay pay) => _save([
        for (final p in state)
          if (p.key != pay.key) p,
      ]);

  Future<void> _save(List<PendingPay> list) {
    state = list;
    return ref.read(localStoreProvider).writeJson(
          CacheKeys.pendingPays,
          [for (final p in list) p.toJson()],
          now: ref.read(clockProvider)(),
        );
  }
}

final pendingPaysProvider = NotifierProvider<PendingPaysNotifier, List<PendingPay>>(PendingPaysNotifier.new);

/// Доводит до конца платежи, начатые раньше: при запуске, при возврате из
/// приложения банка и, пока приложение на виду, раз в 15 секунд — код с этого
/// экрана могли оплатить другим телефоном. Включается одной строкой
/// в ElTolomApp, как syncWatcher.
final pendingPayWatcherProvider = Provider<void>((ref) {
  if (!ref.watch(bankPayProvider)) return;
  PendingPaysNotifier pays() => ref.read(pendingPaysProvider.notifier);

  Timer? timer;
  var visible = true;
  void plan() {
    if (!visible || !pays().hurried) {
      timer?.cancel();
      timer = null;
      return;
    }
    // Идущий таймер не перезапускаем: экран ожидания обновляет список каждые
    // 3 секунды, и очередь остальных не дошла бы никогда.
    timer ??= Timer.periodic(const Duration(seconds: 15), (_) {
      if (pays().hurried) {
        pays().sweep(soon: true);
      } else {
        plan();
      }
    });
  }

  void see(bool now) {
    visible = now;
    plan();
  }

  final life = AppLifecycleListener(
    onShow: () => see(true),
    onHide: () => see(false),
    onResume: () {
      see(true);
      pays().sweep();
    },
  );
  ref.onDispose(() {
    timer?.cancel();
    life.dispose();
  });
  ref.listen(pendingPaysProvider, (_, _) => plan());
  pays().sweep();
  plan();
});

/// Какие службы принимают оплату в приложении. null — узнать не вышло:
/// тогда не запрещаем, о неподключённой службе скажет ответ на сам платёж.
///
/// autoDispose — спрашиваем при каждом открытии шторки: служба могла
/// подключиться час назад.
final payReadyProvider = FutureProvider.autoDispose<Set<String>?>((ref) async {
  final result = await ref
      .watch(paymentsRepoProvider)
      .readyServices()
      .timeout(const Duration(seconds: 5), onTimeout: () => const Fail(AppFailure.network()));
  return result.valueOrNull;
});
