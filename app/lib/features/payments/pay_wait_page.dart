import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/failure.dart';
import '../../core/format.dart';
import '../../core/l10n/s.dart';
import '../../core/result.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import 'pay_flow.dart';

/// Ждём деньги: кнопки банков, QR для другого телефона и срок.
///
/// Платит человек в приложении своего банка, а чем кончилось, знает сервер:
/// спрашиваем его, пока экран открыт, и сразу по возвращении. Уйти отсюда
/// можно в любой момент — платёж записан и доведётся до конца без экрана.
class PayWaitPage extends ConsumerStatefulWidget {
  const PayWaitPage({super.key, required this.pay, this.more = false});
  final PendingPay pay;

  /// В шторке под экраном остались неоплаченные счета.
  final bool more;

  @override
  ConsumerState<PayWaitPage> createState() => _PayWaitPageState();
}

class _PayWaitPageState extends ConsumerState<PayWaitPage> {
  static const _every = Duration(seconds: 3);
  static const _patience = Duration(seconds: 10);

  late PendingPay _pay = widget.pay;
  late PayOrder _order = widget.pay.order!;
  late final AppLifecycleListener _life;
  Timer? _timer;

  /// Номер вопроса: ответ на прошлый (долгий) не должен перебить свежий.
  int _turn = 0;
  bool _offline = false, _busy = false;

  /// Служба пересчитала начисление: новая попытка будет на эту сумму.
  double? _sum;

  /// Сервер такого платежа не знает — для человека это «не получилось».
  bool _lost = false;

  /// Уже сказали «оплачено»: обратно к коду не возвращаемся, даже если
  /// запись о той попытке закрылась.
  bool _settled = false;

  /// Другие попытки заплатить за то же, которые видел этот экран. Когда служба
  /// примет поздние деньги, запись о попытке закроется, а квитанция останется.
  final _others = <String>{};

  OrderStatus get _status => _lost ? OrderStatus.failed : _order.status;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _ask);
    _ask();
  }

  @override
  void dispose() {
    _life.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _ask() async {
    _timer?.cancel();
    final turn = ++_turn;
    final result = await ref
        .read(pendingPaysProvider.notifier)
        .refresh(_pay)
        .timeout(_patience, onTimeout: () => const Fail(AppFailure.network()));
    if (!mounted || turn != _turn) return;

    // Деньги пришли с другого телефона, и сервер отдал тот платёж вместо
    // нашего: экран успеха выглядел бы как вторая оплата.
    final fresh = result.valueOrNull;
    if (fresh?.status == OrderStatus.paid && fresh!.receiptNo != _order.receiptNo) {
      setState(() {
        _order = fresh;
        _settled = true;
      });
      return;
    }

    // Поверх могли открыть другой экран (уведомление): его не подменяем,
    // успех покажем, когда человек вернётся сюда.
    if (result.valueOrNull?.status == OrderStatus.paid && (ModalRoute.of(context)?.isCurrent ?? true)) {
      context.pushReplacement('/success', extra: (result.valueOrNull!, widget.more));
      return;
    }
    setState(() {
      switch (result) {
        case Ok(:final value):
          _order = value;
          _offline = false;
        case Fail(:final failure):
          _lost = failure.kind == FailureKind.notFound;
          _offline = !_lost;
      }
    });
    _askLater();
  }

  /// Деньги за то же самое уже пришли по другой попытке: банк подтвердил её
  /// с опозданием, пока человек смотрел на новый код. Платить снова нельзя.
  /// true — счёт оплачен, false — платёж проверит служба, null — не пришли.
  bool? _paidElsewhere() {
    final pays = ref.watch(pendingPaysProvider);
    final bill = _pay.billId.isEmpty ? null : ref.watch(billsProvider).value?.billById(_pay.billId);
    // Деньги пришли по этому же платежу (его запись уже закрыта или вот-вот
    // закроется): об этом скажут его собственное состояние и экран успеха.
    final own = pays.where((p) => p.key == _pay.key).firstOrNull;
    if (own?.hasMoney ?? false) return null;
    final others = pays.where(
        (p) => p.key != _pay.key && p.sameDebt(_pay.to, amount: _pay.record.amount, billId: _pay.billId));
    _others.addAll(others.map((p) => p.key.value));
    if (ref.watch(historyProvider).any((p) => _others.contains(p.id) && !p.refunded)) return true;
    if (own == null) return null;
    if (bill?.paid ?? false) return true;
    return others.any((p) => p.hasMoney) ? false : null;
  }

  /// После срока спрашиваем дальше: банк мог подтвердить с опозданием.
  /// Остальное само за минуту не изменится.
  void _askLater() {
    const soon = [OrderStatus.creating, OrderStatus.waiting, OrderStatus.expired, OrderStatus.paid];
    if (soon.contains(_status)) _timer = Timer(_every, _ask);
  }

  /// Новая попытка — новый платёж с новым ключом: старый уже не оплатить.
  Future<void> _again() async {
    final s = S.of(context);
    if (_sum case final sum?) {
      final agreed = await confirmBigPayment(context, ref, sum);
      if (!mounted || !agreed) return;
    }
    _timer?.cancel();
    _turn++;
    setState(() => _busy = true);
    final result = await ref
        .read(pendingPaysProvider.notifier)
        .start(to: _pay.to, record: _pay.record, billId: _pay.billId);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Ok(:final value):
        setState(() {
          _pay = value;
          _order = value.order!;
          _lost = _offline = false;
          _sum = null;
          // За это уже заплатили раньше или с другого телефона: экран успеха
          // выглядел бы как вторая оплата.
          _settled = _order.status == OrderStatus.paid;
        });
        if (!_settled) _ask();
      case Fail(:final failure):
        if (failure case AppFailure(field: 'amount', :final value?)) {
          setState(() {
            _sum = value.toDouble();
            _pay = _pay.copyWith(record: _pay.record.copyWith(amount: _sum));
          });
          _askLater();
          return; // сказано над кнопкой: всплывающая строка закрыла бы её
        }
        showAppSnack(
          context,
          switch (failure) {
            AppFailure(kind: FailureKind.notFound) => s.payNotReady,
            _ => payFailureText(s, failure),
          },
        );
        _askLater();
    }
  }

  Future<void> _open(String url) async {
    final s = S.of(context);
    final opened = await ref.read(openLinkProvider)(url);
    if (!opened && mounted) showAppSnack(context, s.payLinkFail);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final order = _order;
    final status = _status;
    final now = _paidElsewhere();
    _settled = _settled || now == true;
    final elsewhere = _settled ? true : now;
    // Новую сумму называем, только пока предлагаем заплатить ещё раз. Пришли
    // деньги по старому коду — говорим, сколько пришло.
    final again =
        elsewhere == null && const [OrderStatus.expired, OrderStatus.failed, OrderStatus.refunded].contains(status);
    final amount = again ? _sum ?? order.amount : order.amount;
    return Scaffold(
      appBar: AppBar(title: Text(s.checkoutOne)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: context.pagePadding(4, 28),
          children: [
            Center(child: FittedBox(fit: BoxFit.scaleDown, child: Amount(som(amount), size: 34))),
            const SizedBox(height: 16),
            KeyValueBox([
              (s.payService, s.tr(order.title)),
              (s.account, order.account),
              // Номер нужен для разговора со службой и банком.
              if (status != OrderStatus.creating && status != OrderStatus.waiting)
                (s.receiptNo, order.receiptNo),
            ]),
            if (order.test) ...[
              const SizedBox(height: 12),
              Tip(s.payTest, icon: Icons.science_outlined, tone: ChipTone.warn),
            ],
            const SizedBox(height: 18),
            ...switch (status) {
              _ when elsewhere != null => [
                  _Outcome(
                    icon: elsewhere ? Icons.check_circle_outline_rounded : Icons.hourglass_top_rounded,
                    title: elsewhere ? s.payAlready : s.payChecking,
                    lead: elsewhere ? s.payAlreadyLead : s.payCheckingLead,
                  ),
                ],
              OrderStatus.creating => [_Waiting(title: s.payPreparing, offline: _offline)],
              OrderStatus.waiting => _waiting(s, order),
              // Сейчас откроется успех. Кнопок банка здесь быть уже не должно.
              OrderStatus.paid => [_Waiting(title: s.payWaiting, offline: _offline)],
              OrderStatus.check => [
                  _Outcome(
                    icon: Icons.hourglass_top_rounded,
                    title: s.payChecking,
                    lead: s.payCheckingLead,
                  ),
                ],
              OrderStatus.expired => _retry(s, Icons.timer_off_outlined, s.payExpired, s.payExpiredLead),
              OrderStatus.failed => _retry(s, Icons.error_outline_rounded, s.payFailed, s.payFailedLead),
              OrderStatus.refunded => _retry(s, Icons.undo_rounded, s.payRefunded, s.payRefundedLead),
            },
          ],
        ),
      ),
    );
  }

  List<Widget> _waiting(S s, PayOrder order) {
    final qr = order.qrData ?? order.checkoutUrl;
    return [
      if (order.expiresAt case final until?) ...[
        Text(s.payUntil(hhmm(until.toLocal())),
            textAlign: TextAlign.center, style: context.t.titleMedium),
        const SizedBox(height: 14),
      ],
      if (order.banks.isEmpty) ...[
        if (order.checkoutUrl.isNotEmpty)
          FilledButton(
            onPressed: () => _open(order.checkoutUrl),
            child: Text(s.payOpenPage, textAlign: TextAlign.center),
          ),
      ] else ...[
        SectionTitle(s.payPickBank),
        AppCard(
          child: Column(
            children: [
              for (final (i, bank) in order.banks.indexed) ...[
                if (i > 0) const RowDivider(),
                AppRow(
                  leading: CatTile('paid', Icons.account_balance_rounded, soft: true),
                  title: bank.title,
                  chevron: true,
                  onTap: () => _open(bank.url),
                ),
              ],
            ],
          ),
        ),
      ],
      const SizedBox(height: 18),
      _Waiting(title: s.payWaiting, lead: s.payWaitingLead, offline: _offline),
      if (qr.isNotEmpty) ...[
        const SizedBox(height: 22),
        Text(s.payQrLead, textAlign: TextAlign.center, style: context.t.bodySmall),
        const SizedBox(height: 12),
        Center(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(Brand.radiusRow),
              border: Border.all(color: context.c.line),
            ),
            child: QrImageView(
              key: ValueKey(qr),
              data: qr,
              size: 200,
              padding: EdgeInsets.zero,
              backgroundColor: Colors.white,
              eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Brand.ink),
              dataModuleStyle:
                  const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Brand.ink),
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _retry(S s, IconData icon, String title, String lead) => [
        _Outcome(icon: icon, title: title, lead: _sum == null ? lead : s.payOtherAmount(som(_sum!))),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _again,
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4, color: Brand.onPrimary))
              : Text(s.payAgain, textAlign: TextAlign.center),
        ),
      ];
}

/// Строка ожидания. Обрыв связи — не ошибка: платёж от этого не пропал,
/// поэтому меняются только слова.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.title, required this.offline, this.lead});
  final String title;
  final String? lead;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (offline)
              Icon(Icons.wifi_off_rounded, size: 18, color: c.muted)
            else
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2.2, color: c.accent),
              ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(offline ? s.payNoLink : title,
                  style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        if (lead case final lead?) ...[
          const SizedBox(height: 6),
          Text(lead, textAlign: TextAlign.center, style: context.t.bodySmall),
        ],
      ],
    );
  }
}

/// Чем кончилось, если не оплатой: значок, что случилось и что делать.
class _Outcome extends StatelessWidget {
  const _Outcome({required this.icon, required this.title, required this.lead});
  final IconData icon;
  final String title, lead;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Icon(icon, size: 44, color: context.c.muted),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: context.t.titleLarge),
          const SizedBox(height: 8),
          Text(lead, textAlign: TextAlign.center, style: context.t.bodyMedium?.copyWith(height: 1.45)),
        ],
      );
}
