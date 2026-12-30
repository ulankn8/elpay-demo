import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../bills/bill_row.dart';
import 'method_picker.dart';

/// Вкладка «Платежи»: кошелёк, быстрые действия, каталог получателей.
///
/// Когда оплата идёт через банк, кошелька, карт и автоплатежа нет: деньги
/// через ElTolom не проходят, и обещать их здесь нельзя. Вместо кошелька —
/// незаконченные платежи, если они есть.
class PaymentsPage extends ConsumerWidget {
  const PaymentsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final bank = ref.watch(bankPayProvider);
    final wallet = ref.watch(walletProvider);
    final method = ref.watch(payMethodProvider);
    final autopay =
        ref.watch(billsProvider).value?.bills.where((b) => b.autopay).length ?? 0;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: context.pagePadding(8, 28),
          children: [
            Text(s.paymentsTitle, style: context.t.displaySmall),
            const SizedBox(height: 18),
            if (bank)
              const _OpenPays()
            else ...[
              _WalletCard(
                balance: wallet,
                onTopUp: () => _topUpSheet(context, ref),
              ),
              const SizedBox(height: 14),
            ],
            // Высота плиток общая: перенос заголовка в одной не делает
            // соседнюю короче.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _ActionTile(
                      icon: Icons.receipt_long_rounded,
                      cat: 'power',
                      title: s.newPayment,
                      lead: s.newPaymentLead,
                      onTap: () => context.push('/new-payment'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionTile(
                      icon: Icons.qr_code_scanner_rounded,
                      cat: 'kid',
                      title: s.qrPay,
                      lead: s.qrPayLead,
                      onTap: () => context.push('/qr'),
                    ),
                  ),
                ],
              ),
            ),
            if (bank) const SizedBox(height: 14) else SectionTitle(s.sectionHistoryAuto),
            AppCard(
              child: Column(
                children: [
                  AppRow(
                    leading: CatTile('net', Icons.history_rounded, soft: true),
                    title: s.historyTitle,
                    subtitle: s.historyLead,
                    chevron: true,
                    onTap: () => context.push('/history'),
                  ),
                  const RowDivider(),
                  AppRow(
                    leading: CatTile('market', Icons.local_activity_outlined, soft: true),
                    title: s.marketTitle,
                    subtitle: s.marketLead,
                    chevron: true,
                    onTap: () => context.push('/market'),
                  ),
                  if (!bank) ...[
                    const RowDivider(),
                    AppRow(
                      leading: CatTile('water', Icons.autorenew_rounded, soft: true),
                      title: s.autopayTitle,
                      subtitle: autopay == 0
                          ? s.autopayLead
                          : '${s.autopayOn} · ${s.billsCount(autopay)}',
                      chevron: true,
                      onTap: () => context.push('/autopay'),
                    ),
                  ],
                ],
              ),
            ),
            if (bank) ...[
              const SizedBox(height: 18),
              Tip(s.payDirect),
            ] else ...[
              SectionTitle(s.methodsTitle),
              // Способы оплаты приходят из каталога, а не из Demo: пока экран
              // читал демо-данные напрямую, подмена apiProvider на него
              // не влияла. Загрузка, ошибка и офлайн — одной триадой.
              AsyncSection<Catalog>(
                value: ref.watch(catalogProvider),
                onRetry: () => ref.read(catalogProvider.notifier).refresh(),
                isEmpty: (c) => c.methods.isEmpty,
                empty: EmptyState(
                  icon: Icons.credit_card_off_rounded,
                  title: s.nothingFound,
                  lead: s.loadingData,
                ),
                data: (catalog) => AppCard(
                  child: Column(
                    children: [
                      for (final m in catalog.methods) ...[
                        if (m.id != catalog.methods.first.id) const RowDivider(indent: 16),
                        AppRow(
                          leading: MethodBadge(item: withWalletBalance(m, wallet)),
                          title: s.tr(m.title),
                          subtitle: m.isWallet
                              ? '${s.walletBalance} ${som(wallet)} ${s.som}'
                              : s.tr(m.subtitle),
                          // Было захардкоженное 'Основной' — в кыргызской
                          // локали оставалось русским. Новой строки не
                          // выдумываем: берём существующую.
                          trailing:
                              method == m.id ? AppChip(s.selected, tone: ChipTone.ok) : null,
                          onTap: () {
                            ref.read(payMethodProvider.notifier).select(m.id);
                            showAppSnack(context, '${s.tr(m.title)} · ${s.payMethod}');
                          },
                        ),
                      ],
                      const RowDivider(indent: 16),
                      AppRow(
                        leading: CatTile('trash', Icons.add_rounded, soft: true, size: 44),
                        title: s.addCard,
                        subtitle: s.paymentsStub,
                        onTap: () => showAppSnack(context, s.paymentsStub),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Tip(s.paymentsStub, icon: Icons.construction_rounded, tone: ChipTone.warn),
            ],
          ],
        ),
      ),
    );
  }

  void _topUpSheet(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => _TopUpSheet(title: s.topUpTitle),
    );
  }
}

/// Начатые и не оплаченные платежи: закрыл экран — найти его можно здесь.
/// Для разовой оплаты это единственное место, начисления у неё нет.
class _OpenPays extends ConsumerWidget {
  const _OpenPays();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final bills = ref.watch(billsProvider).value;
    final all = ref.watch(pendingPaysProvider);
    // Долг успели закрыть другой попыткой — звать платить второй раз нельзя.
    bool closed(PendingPay pay) =>
        (bills?.billById(pay.billId)?.paid ?? false) ||
        all.any((p) =>
            p.order?.status == OrderStatus.paid &&
            p.sameDebt(pay.to, amount: pay.record.amount, billId: pay.billId));
    final pays = [
      for (final p in all)
        if (p.isOpen && p.order != null && !closed(p)) p,
    ];
    if (pays.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Text(s.paysOpenTitle, style: context.t.titleMedium),
        ),
        AppCard(
          child: Column(
            children: [
              for (final p in pays) ...[
                if (p != pays.first) const RowDivider(),
                AppRow(
                  leading: CatTile(p.record.cat, catIcon(p.record.cat), soft: true),
                  title: s.tr(p.order!.title),
                  subtitle: p.order!.status == OrderStatus.check
                      ? s.payChecking
                      : '${som(p.order!.amount)} ${s.som} · ${p.to.account}',
                  chevron: true,
                  onTap: () => context.push('/pay-wait', extra: (p, false)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }
}

class _TopUpSheet extends ConsumerStatefulWidget {
  const _TopUpSheet({required this.title});
  final String title;

  @override
  ConsumerState<_TopUpSheet> createState() => _TopUpSheetState();
}

class _TopUpSheetState extends ConsumerState<_TopUpSheet> {
  final _ctrl = TextEditingController(text: '1000');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Brand.gutter, 4, Brand.gutter, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 14, left: 2),
                child: Text(widget.title, style: context.t.headlineSmall),
              ),
              TextField(
                controller: _ctrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: s.amountLabel, suffixText: s.som),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final v in [500, 1000, 2000, 5000])
                    ActionChip(
                      label: Text('$v'),
                      onPressed: () => setState(() => _ctrl.text = '$v'),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Tip(s.paymentsStub, icon: Icons.construction_rounded, tone: ChipTone.warn),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  final v = double.tryParse(_ctrl.text.replaceAll(RegExp(r'[^0-9.]'), ''));
                  if (v == null || v <= 0) {
                    showAppSnack(context, s.amountError);
                    return;
                  }
                  ref.read(walletProvider.notifier).topUp(v);
                  Navigator.pop(context);
                  showAppSnack(context, '${s.topUpDone} · ${som(v)} ${s.som}');
                },
                child: Text(s.topUp),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletCard extends StatelessWidget {
  const _WalletCard({required this.balance, required this.onTopUp});
  final double balance;
  final VoidCallback onTopUp;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
      decoration: BoxDecoration(
        color: context.c.heroBg,
        borderRadius: BorderRadius.circular(Brand.radiusCard),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.account_balance_wallet_rounded,
                        size: 16, color: Brand.primary),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(s.walletTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: .7))),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(fontFamily: 'Montserrat', color: Colors.white),
                      children: [
                        TextSpan(
                            text: som(balance),
                            style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.6)),
                        TextSpan(
                            text: ' ${s.som}',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: .7))),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: onTopUp,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 18),
            ),
            child: Text(s.topUp),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.cat,
    required this.title,
    required this.lead,
    required this.onTap,
  });
  final IconData icon;
  final String cat, title, lead;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CatTile(cat, icon, size: 40, radius: 11),
            const SizedBox(height: 10),
            Text(title, style: context.t.titleMedium),
            const SizedBox(height: 2),
            Text(lead,
                maxLines: 2,
                style: context.t.bodySmall?.copyWith(height: 1.3)),
          ],
        ),
      );
}
