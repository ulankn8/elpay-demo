import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/failure.dart';
import '../../core/format.dart';
import '../../core/l10n/s.dart';
import '../../core/result.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../bills/bill_row.dart';
import 'pay_flow.dart';

/// Настоящая оплата: деньги идут службе через приложение банка.
///
/// Способа оплаты здесь нет — выбирать не из чего. Счетов может быть
/// несколько, но каждый платёж — отдельный: у каждой службы свой счёт
/// в банке, и одной суммой им не заплатить. Поэтому кнопка у каждого своя.
class DirectPaySheet extends ConsumerStatefulWidget {
  const DirectPaySheet({super.key, required this.bills, required this.records, this.to});

  /// Начисления; пусто — разовая оплата по реквизитам на [to].
  final List<Bill> bills;

  /// Будущие строки истории, по одной на платёж, в том же порядке.
  final List<Payment> records;
  final PayRecipient? to;

  @override
  ConsumerState<DirectPaySheet> createState() => _DirectPaySheetState();
}

class _DirectPaySheetState extends ConsumerState<DirectPaySheet> {
  /// Платёж, который сейчас создаётся: банк готовит его несколько секунд.
  int? _busy;

  /// Службы, которые ответили «оплату не принимаю» уже на сам платёж.
  final _refused = <String>{};

  /// Служба пересчитала начисление: сервер назвал верную сумму.
  final _sums = <int, double>{};

  /// Начали платить, а сервер ответил, что деньги уже пришли: раньше
  /// или с другого телефона.
  final _already = <int>{};

  /// У какого счёта и почему платёж не начался.
  (int, String)? _error;

  Payment _record(int i) {
    final record = widget.records[i];
    return _sums[i] == null ? record : record.copyWith(amount: _sums[i]);
  }

  bool _paid(int i) {
    if (_already.contains(i)) return true;
    if (widget.bills.isEmpty) return false;
    final bill = widget.bills[i];
    return (ref.watch(billsProvider).value?.billById(bill.id) ?? bill).paid;
  }

  /// Кому платить. null — счёт не привязан к службе из каталога: гадать,
  /// куда отправить деньги, нельзя.
  PayRecipient? _recipient(int i) {
    if (widget.bills.isEmpty) return widget.to;
    final bill = widget.bills[i];
    final account = ref.watch(accountsProvider).value?.byId(bill.accountId);
    if (account == null) return null;
    final period = bill.billingPeriod;
    return PayRecipient(
      providerId: account.providerId,
      account: account.accountNo,
      // Название услуги — из каталога, а не из начисления: у садика и школы
      // там имя ребёнка, и службе в платеже оно ни к чему.
      title: ref.watch(catalogNowProvider).providerById(account.providerId)?.subtitle ?? '',
      // Служба читает период по-русски, на каком языке ни было бы приложение.
      period: period == null ? bill.period : '${monthName(period.month)} ${period.year}',
    );
  }

  String _billId(int i) => widget.bills.isEmpty ? '' : widget.bills[i].id;

  Future<void> _pay(int i, PayRecipient to, {required bool more}) async {
    final s = S.of(context);
    final pays = ref.read(pendingPaysProvider.notifier);
    final record = _record(i);
    // Начатый платёж только открываем: сумму для него уже подтверждали.
    if (pays.openFor(to, amount: record.amount, billId: _billId(i)) == null) {
      final agreed = await confirmBigPayment(context, ref, record.amount);
      if (!mounted || !agreed) return;
    }

    setState(() {
      _busy = i;
      _error = null;
    });
    final result = await pays.start(to: to, record: record, billId: _billId(i));
    if (!mounted) return;
    setState(() => _busy = null);

    switch (result) {
      // Экран успеха выглядел бы как вторая оплата.
      case Ok(value: PendingPay(order: PayOrder(status: OrderStatus.paid))):
        setState(() => _already.add(i));
      case Ok(:final value):
        final router = GoRouter.of(context);
        // Один счёт — шторка своё отработала. Несколько — остаётся под
        // экраном ожидания: вернулся и заплатил следующий.
        if (widget.records.length == 1) Navigator.of(context).pop();
        router.push('/pay-wait', extra: (value, more));
      case Fail(:final failure):
        setState(() {
          if (failure.kind == FailureKind.notFound) {
            _refused.add(to.providerId);
          } else {
            if (failure case AppFailure(field: 'amount', :final value?)) _sums[i] = value.toDouble();
            _error = (i, payFailureText(s, failure));
          }
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final ready = ref.watch(payReadyProvider);
    final loading = ready.isLoading || (widget.bills.isNotEmpty && ref.watch(accountsProvider).isLoading);
    // Перерисовать кнопки, когда платёж начат или закончен.
    ref.watch(pendingPaysProvider);

    final several = widget.records.length > 1;
    final paid = [for (var i = 0; i < widget.records.length; i++) _paid(i)];
    return AppSheet(
      title: several ? s.checkoutTitle : s.checkoutOne,
      lead: several ? s.paySeparate : s.payDirect,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (var i = 0; i < widget.records.length; i++)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                    child: _item(i, ready.value, loading: loading, paid: paid),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _item(int i, Set<String>? ready, {required bool loading, required List<bool> paid}) {
    final to = _recipient(i);
    final record = _record(i);
    final open = to == null
        ? null
        : ref.read(pendingPaysProvider.notifier).openFor(to, amount: record.amount, billId: _billId(i));
    // Начатый платёж открывается, даже если служба с тех пор отключилась.
    final accepts = open?.order != null ||
        (to != null && !_refused.contains(to.providerId) && (ready == null || ready.contains(to.providerId)));
    return _PayItem(
      record: record,
      service: to == null ? '' : ref.watch(catalogNowProvider).providerById(to.providerId)?.title ?? '',
      open: open?.order,
      paid: paid[i],
      already: _already.contains(i),
      refunded: ref.watch(historyProvider).any((p) => p.refunded && p.billId.isNotEmpty && p.billId == _billId(i)),
      accepts: accepts || loading,
      error: _error?.$1 == i ? _error?.$2 : null,
      busy: _busy == i,
      onPay: to == null || loading || !accepts || _busy != null
          ? null
          : () => _pay(i, to, more: [for (var j = 0; j < paid.length; j++) j != i && !paid[j]].contains(true)),
    );
  }
}

/// Один платёж: служба, лицевой счёт, сумма и своя кнопка.
class _PayItem extends StatelessWidget {
  const _PayItem({
    required this.record,
    required this.service,
    required this.open,
    required this.paid,
    required this.already,
    required this.refunded,
    required this.accepts,
    required this.error,
    required this.busy,
    required this.onPay,
  });

  final Payment record;
  final String service;

  /// Начатый и не законченный платёж за то же самое.
  final PayOrder? open;
  final bool paid, accepts, busy;

  /// Деньги пришли раньше этого нажатия.
  final bool already;

  /// За этот счёт уже платили, и служба вернула деньги.
  final bool refunded;

  /// Почему платёж только что не начался.
  final String? error;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    final note = paid
        ? (already ? s.payAlreadyLead : null)
        : !accepts
            ? s.payNotReady
            : error ??
              switch (open?.status) {
                null => refunded ? s.payRefunded : null,
                OrderStatus.check => s.payChecking,
                _ => s.payStarted,
              };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(Brand.radiusRow)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CatTile(record.cat, catIcon(record.cat), size: 40, radius: 11),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.tr(service.isEmpty ? record.title : service), style: context.t.titleMedium),
                    const SizedBox(height: 2),
                    Text(record.account, style: context.t.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          if (paid) ...[
            const SizedBox(height: 10),
            // Своей строкой: рядом с названием на узком экране не помещается.
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppChip(already ? s.payAlready : s.paidTitle, tone: ChipTone.ok, icon: Icons.check_rounded),
            ),
          ],
          if (note != null) ...[
            const SizedBox(height: 10),
            Text(note, style: context.t.bodySmall?.copyWith(color: paid || (accepts && error == null) ? null : c.chipBadFg)),
          ],
          if (!paid) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onPay,
              child: busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: Brand.onPrimary))
                  : Text(
                      open == null || !accepts ? '${s.pay} ${som(record.amount)} ${s.som}' : s.payOpen,
                      textAlign: TextAlign.center,
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
