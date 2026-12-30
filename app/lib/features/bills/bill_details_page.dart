import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../payments/pay_flow.dart';
import '../payments/pay_sheet.dart';
import 'bill_row.dart';

/// Разбор счёта: за что платим, как начислено и полные реквизиты.
/// Оплата — только кнопкой внизу, способ спрашиваем следующим шагом.
class BillDetailsPage extends ConsumerWidget {
  const BillDetailsPage({super.key, required this.bill});
  final Bill bill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final c = context.c;
    final state = ref.watch(billsProvider).value;
    final b = state?.bills.firstWhere((x) => x.id == bill.id, orElse: () => bill) ?? bill;
    final due = dueLabel(context, b, ref.watch(clockProvider)());
    final object = state?.objects.where((o) => o.id == b.objectId).firstOrNull;

    return Scaffold(
      appBar: AppBar(title: Text(s.tr(b.title))),
      body: SafeArea(
        top: false,
        // Нижняя панель сама отступает от края: иначе под ней серая полоса.
        bottom: b.paid,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: context.pagePadding(4, 20),
                children: [
                  AppCard(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                    child: Column(
                      children: [
                        CatTile(b.cat, catIcon(b.cat), size: 56, radius: 16),
                        const SizedBox(height: 10),
                        Text(s.tr(b.title),
                            textAlign: TextAlign.center, style: context.t.titleLarge),
                        const SizedBox(height: 3),
                        Text('${s.tr(b.subtitle)} · ${s.periodLabel(b.period, at: b.periodAt)}',
                            textAlign: TextAlign.center, style: context.t.bodySmall),
                        const SizedBox(height: 12),
                        Amount(som(b.amount), size: 30),
                        const SizedBox(height: 10),
                        AppChip(
                          b.paid ? s.paidTitle : due.text,
                          tone: b.paid
                              ? ChipTone.ok
                              : due.overdue
                                  ? ChipTone.bad
                                  : due.soon
                                      ? ChipTone.warn
                                      : ChipTone.soft,
                        ),
                      ],
                    ),
                  ),
                  if (!b.paid && ref.watch(historyProvider).any((p) => p.refunded && p.billId == b.id)) ...[
                    const SizedBox(height: 12),
                    Tip(s.payRefundedBill, icon: Icons.undo_rounded, tone: ChipTone.warn),
                  ],
                  SectionTitle(s.whatForTitle),
                  KeyValueBox([
                    if (object != null && object.address.isNotEmpty)
                      (s.address, object.address),
                    if (b.account.isNotEmpty) (s.tr('Лицевой счёт'), b.account),
                    (s.payBy, s.longDateText(b.due)),
                    if (object != null) (s.object, s.tr(object.name)),
                  ]),
                  if (b.calc.isNotEmpty) ...[
                    SectionTitle(s.howCharged),
                    KeyValueBox([for (final f in b.calc) (s.tr(f.label), s.tr(f.value))]),
                  ],
                  SectionTitle(s.requisites),
                  AppCard(
                    child: Column(
                      children: [
                        for (var i = 0; i < b.requisites.length; i++) ...[
                          if (i > 0) const RowDivider(indent: 16),
                          CopyRow(s.tr(b.requisites[i].label), s.tr(b.requisites[i].value),
                              copiedText: s.copied),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(s.requisitesHint,
                      style: context.t.labelSmall?.copyWith(color: c.muted, height: 1.45)),
                  if (!ref.watch(bankPayProvider)) ...[
                    const SizedBox(height: 16),
                    _AutopayRow(bill: b),
                  ],
                ],
              ),
            ),
            if (!b.paid)
              AppBottomBar(
                label: s.toPayShort,
                amount: som(b.amount),
                action: FilledButton(
                  onPressed: () => openPaySheet(
                    context,
                    ref,
                    amount: b.amount,
                    bills: [b],
                    records: recordsFromBills([b]),
                  ),
                  child: Text('${s.pay} ${som(b.amount)} ${s.som}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AutopayRow extends ConsumerWidget {
  const _AutopayRow({required this.bill});
  final Bill bill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(S.of(context).autopayDay(bill.due.day),
                style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
          ),
          Switch(
            value: bill.autopay,
            onChanged: (_) => ref.read(billsProvider.notifier).toggleAutopay(bill.id),
          ),
        ],
      ),
    );
  }
}
