import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../state/providers.dart';

/// Способ оплаты с подставленным остатком кошелька.
///
/// Остаток кошелька живёт не в каталоге, а в состоянии, поэтому единственное
/// место, где он попадает в [PayMethodItem], — здесь. Раньше эти шесть
/// строк были скопированы в три экрана.
PayMethodItem withWalletBalance(PayMethodItem item, double balance) {
  if (!item.isWallet) return item;
  return PayMethodItem(
    id: item.id,
    title: item.title,
    subtitle: item.subtitle,
    badge: item.badge,
    isWallet: true,
    balance: balance,
  );
}

/// Способ оплаты по id — с актуальным балансом кошелька.
///
/// Каталог читается через `ref.watch`, а остаток кошелька больше не берётся
/// через `ref.read`: иначе показанный баланс не обновлялся, пока экран сам
/// не перестроится (так было в event_page). Вызывать только из `build`.
PayMethodItem methodById(WidgetRef ref, String id) {
  final methods = ref.watch(catalogNowProvider).methods;
  final item = methods.isEmpty
      ? _unknownMethod(id)
      : methods.firstWhere((m) => m.id == id, orElse: () => methods.first);
  return withWalletBalance(item, ref.watch(walletProvider));
}

/// Каталога ещё нет: холодный старт без кэша или источник упал на первом
/// запуске. Способ оплаты не выдумываем — отдаём тот же id с пустым
/// названием, а [MethodTile] подписывает такую плитку строкой s.payMethod.
PayMethodItem _unknownMethod(String id) => PayMethodItem(
      id: id,
      title: '',
      subtitle: '',
      badge: '—',
      isWallet: id == 'wallet',
    );

/// Шторка выбора способа оплаты — одна на все экраны оплаты.
Future<void> openMethodPicker(BuildContext context, WidgetRef ref) {
  final s = S.of(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: Consumer(
        builder: (ctx, ref2, _) {
          final selected = ref2.watch(payMethodProvider);
          final wallet = ref2.watch(walletProvider);
          final methods = ref2.watch(catalogNowProvider).methods;
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(Brand.gutter, 4, Brand.gutter, 16),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12, left: 2),
                child: Text(s.payMethod, style: context.t.headlineSmall),
              ),
              if (methods.isEmpty)
                // Каталог ещё не доехал: пустая шторка без объяснения
                // выглядит как поломка, поэтому говорим прямо.
                EmptyState(
                  icon: Icons.credit_card_off_rounded,
                  title: s.nothingFound,
                  lead: s.loadingData,
                ),
              for (final m in methods)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: MethodTile(
                    item: withWalletBalance(m, wallet),
                    selected: selected == m.id,
                    onTap: () {
                      ref2.read(payMethodProvider.notifier).select(m.id);
                      Navigator.pop(ctx);
                    },
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

/// Плитка способа оплаты: бейдж банка, название, баланс или подпись.
class MethodTile extends StatelessWidget {
  const MethodTile({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
    this.showRadio = true,
    this.subtitleOverride,
  });
  final PayMethodItem item;
  final bool selected, showRadio;
  final VoidCallback onTap;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    return Semantics(
      // Выбранный способ виден рамкой; читалке экрана о нём говорит это поле.
      inMutuallyExclusiveGroup: showRadio ? true : null,
      checked: showRadio ? selected : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(Brand.radiusRow),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? Brand.light2.withValues(alpha: .6) : Colors.transparent,
            border: Border.all(color: selected ? Brand.primary : c.line, width: 1.5),
            borderRadius: BorderRadius.circular(Brand.radiusRow),
          ),
          child: Row(
            children: [
              MethodBadge(item: item),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title.isEmpty ? s.payMethod : s.tr(item.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.titleMedium),
                    Text(
                      item.isWallet
                          ? '${s.walletBalance} ${som(item.balance ?? 0)} ${s.som}'
                          : (subtitleOverride ?? s.tr(item.subtitle)),
                      style: context.t.bodySmall,
                    ),
                  ],
                ),
              ),
              if (showRadio)
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: selected ? Brand.primary : c.muted2,
                        width: selected ? 7 : 1.5),
                  ),
                )
              else
                Icon(Icons.chevron_right_rounded, size: 20, color: c.muted2),
            ],
          ),
        ),
      ),
    );
  }
}

class MethodBadge extends StatelessWidget {
  const MethodBadge({super.key, required this.item});
  final PayMethodItem item;

  @override
  Widget build(BuildContext context) => Container(
        width: 44,
        height: 30,
        decoration: BoxDecoration(
          color: item.isWallet ? Brand.p700 : context.c.heroBg,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: Text(item.badge,
            style: const TextStyle(
                fontSize: 8.5, fontWeight: FontWeight.w700, color: Colors.white)),
      );
}
