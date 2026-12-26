import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/cabinet_api.dart';
import '../../state/admin_state.dart';
import '../../state/server_state.dart';
import '../eltolom_panel.dart';
import '../kit.dart';
import '../shell.dart';

/// Кабинет, где есть сервер и подключение работает.
const _liveCabinet = 'https://app.eltolom.kg/admin/';

/// Приём оплаты: одна кнопка «Подключить ElTolom» и платежи из приложения.
class PayPage extends ConsumerWidget {
  const PayPage({super.key, this.back});

  /// `?eltolom=…` — с чем вернулись с сайта ElTolom.
  final String? back;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.admin;
    final me = s.session;
    if (me == null) return const SizedBox.shrink(); // вышли, роутер уже ведёт на вход
    if (ref.watch(cabinetApiProvider) == null) {
      return PageBody(
        maxWidth: 1000,
        children: [
          Panel(
            child: Empty(
              icon: Icons.qr_code_2_rounded,
              title: 'В этой демо-версии подключения нет',
              text: 'Здесь только демо-данные, поэтому настоящую оплату подключить нельзя. Кнопка «Подключить ElTolom» работает в кабинете на $_liveCabinet',
              action: OutlinedButton.icon(
                onPressed: () => ref.read(fileGatewayProvider).openTab(_liveCabinet),
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Открыть тот кабинет'),
              ),
            ),
          ),
        ],
      );
    }
    // Демо показывает всем сотрудникам реестр Ошводоканала, но деньги
    // настоящие: сотрудник подключает только свою службу.
    final org = s.isAdmin ? s.demoOrg : s.org(me.orgId);
    return PageBody(
      maxWidth: 1000,
      children: [
        EltolomPanel(org: org, back: back),
        // Пока сервер не узнал нас, списка нет: под одной ошибкой
        // стояла бы вторая такая же.
        if (ref.watch(eltolomLinkProvider(org.id)).value?.isOk ?? false) ...[const SizedBox(height: 14), _AppPayments(org: org.id)],
      ],
    );
  }
}

/// Последние платежи жителей с сервера. С демо-сводками кабинета не
/// складываются: там часы стоят на 14 октября 2026, а здесь время настоящее.
class _AppPayments extends ConsumerWidget {
  const _AppPayments({required this.org});
  final String org;

  static Chip2 _status(AppPayment p) => switch (p.status) {
    // Деньги пришли, но службе есть что сделать: вернуть лишнее или сверить.
    AppPaymentStatus.paid || AppPaymentStatus.check when p.reason == 'double_payment' => const Chip2('Оплачен дважды', tone: Tone.warn),
    AppPaymentStatus.check when p.reason == 'amount_mismatch' => const Chip2('Другая сумма', tone: Tone.warn),
    AppPaymentStatus.check when p.reason == 'paid_after_expiry' => const Chip2('Оплачен после срока', tone: Tone.warn),
    AppPaymentStatus.creating || AppPaymentStatus.waiting => const Chip2('Ждёт оплаты', tone: Tone.info),
    AppPaymentStatus.paid => const Chip2('Оплачен', tone: Tone.ok, icon: Icons.check_rounded),
    AppPaymentStatus.check => const Chip2('Проверьте', tone: Tone.warn),
    AppPaymentStatus.expired => const Chip2('Срок вышел'),
    AppPaymentStatus.failed => const Chip2('Не создан', tone: Tone.bad),
    AppPaymentStatus.refunded => const Chip2('Деньги вернули'),
    AppPaymentStatus.unknown => const Chip2('Уточняется'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(appPaymentsProvider(org));
    final r = async.value;
    final list = r?.valueOrNull ?? const <AppPayment>[];
    void reload() {
      ref.invalidate(appPaymentsProvider(org));
      // Если за это время закончился вход, об этом скажет блок выше.
      ref.invalidate(eltolomLinkProvider(org));
    }

    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                const Text('Платежи из приложения', style: T.h2),
                TextButton.icon(
                  onPressed: async.isLoading ? null : reload,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(async.isLoading ? 'Обновляем…' : 'Обновить'),
                ),
              ],
            ),
          ),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
              child: Text(
                r == null
                    ? 'Загружаем платежи…'
                    : r.isFail
                    ? 'Платежи не загрузились. Нажмите «Обновить».'
                    : 'Платежей пока нет',
                style: T.sub,
                textAlign: TextAlign.center,
              ),
            )
          else
            Grid(
              cols: const [
                Col('Номер', width: 140),
                Col('Лицевой', width: 104),
                Col('Сумма', width: 110, right: true),
                Col('Статус', flex: 3),
                Col('Создан', width: 120),
                Col('', width: 70),
              ],
              rows: [
                for (final p in list)
                  [
                    Text(p.receiptNo, style: T.num),
                    Text(p.account, style: T.num.copyWith(fontWeight: FontWeight.w700)),
                    // Крупный шрифт: сумма уменьшится, а не потеряет цифры.
                    FittedBox(fit: BoxFit.scaleDown, child: Money(p.amount)),
                    _status(p),
                    Text(dt(p.createdAt), style: T.td),
                    p.test ? const Chip2('тест') : const SizedBox.shrink(),
                  ],
              ],
            ),
        ],
      ),
    );
  }
}
