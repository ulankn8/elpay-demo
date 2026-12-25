import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/app_update.dart';
import '../../state/providers.dart';

/// Обновления поверх всего приложения: экран «Обновите ElTolom», плашка
/// «Доступна новая версия» и «Что нового» после обновления.
///
/// Стоит в `MaterialApp.builder` снаружи замка: версию, которую сервер уже
/// не понимает, кодом-паролем не открыть.
class UpdateGate extends ConsumerStatefulWidget {
  const UpdateGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends ConsumerState<UpdateGate> with WidgetsBindingObserver {
  DateTime _lastCheck = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Приложение могут не закрывать неделями: проверяем и при возврате,
    // но не чаще раза в полчаса.
    if (state != AppLifecycleState.resumed) return;
    if (DateTime.now().difference(_lastCheck) < const Duration(minutes: 30)) return;
    _lastCheck = DateTime.now();
    ref.read(updateProvider.notifier).check();
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(updateProvider);
    final force = st.decision is ForceUpdate;
    final soft = st.decision is SoftUpdate ? st.decision as SoftUpdate : null;
    final bottom = MediaQuery.paddingOf(context).bottom + 84;
    return Stack(
      children: [
        Offstage(offstage: force, child: TickerMode(enabled: !force, child: widget.child)),
        if (force) const Positioned.fill(child: ForceUpdateScreen()),
        if (!force && soft != null)
          Positioned(left: 12, right: 12, bottom: bottom, child: _SoftUpdateCard(update: soft))
        else if (!force && st.whatsNew != null)
          Positioned(left: 12, right: 12, bottom: bottom, child: _WhatsNewCard(notes: st.whatsNew!)),
      ],
    );
  }
}

/// «Обновите ElTolom»: версия ниже обязательной, дальше приложение не пускает.
class ForceUpdateScreen extends ConsumerStatefulWidget {
  const ForceUpdateScreen({super.key});

  @override
  ConsumerState<ForceUpdateScreen> createState() => _ForceUpdateScreenState();
}

class _ForceUpdateScreenState extends ConsumerState<ForceUpdateScreen> {
  bool _noStore = false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final st = ref.watch(updateProvider);
    final latest = (st.decision as ForceUpdate?)?.latest;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Brand.gutter),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                children: [
                  const BrandMark(size: 52),
                  const SizedBox(height: 20),
                  Text(s.updateForceTitle, style: context.t.headlineSmall, textAlign: TextAlign.center),
                  const SizedBox(height: 10),
                  Text(s.updateForceLead, textAlign: TextAlign.center, style: context.t.bodyMedium?.copyWith(color: context.c.muted)),
                  if (latest != null) ...[
                    const SizedBox(height: 14),
                    AppChip(s.updateSoftTitle('$latest'), tone: ChipTone.ok),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: st.busy
                          ? null
                          : () async {
                              final ok = await ref.read(updateProvider.notifier).update();
                              if (mounted) setState(() => _noStore = !ok);
                            },
                      icon: st.busy
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.system_update_rounded),
                      label: Text(s.updateNow),
                    ),
                  ),
                  if (_noStore) ...[
                    const SizedBox(height: 12),
                    Tip(s.updateNoStore, icon: Icons.storefront_outlined),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.icon, required this.title, required this.points, required this.actions});
  final IconData icon;
  final String title;
  final List<String> points;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Material(
        elevation: 10,
        shadowColor: Brand.ink.withValues(alpha: .25),
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(Brand.radiusCard),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(icon, color: Brand.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(title, style: context.t.titleMedium)),
                ],
              ),
              for (final p in points.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 34, right: 6),
                  child: Text('• $p', style: context.t.bodySmall),
                ),
              Align(alignment: Alignment.centerRight, child: Wrap(spacing: 4, children: actions)),
            ],
          ),
        ),
      );
}

class _SoftUpdateCard extends ConsumerWidget {
  const _SoftUpdateCard({required this.update});
  final SoftUpdate update;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final busy = ref.watch(updateProvider.select((u) => u.busy));
    final locale = Localizations.localeOf(context).languageCode;
    return _Card(
      icon: Icons.system_update_rounded,
      title: s.updateSoftTitle('${update.latest}'),
      points: update.notes?.forLocale(locale) ?? const [],
      actions: [
        TextButton(onPressed: () => ref.read(updateProvider.notifier).skip(), child: Text(s.updateLater)),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  final ok = await ref.read(updateProvider.notifier).update();
                  if (!ok && context.mounted) showAppSnack(context, s.updateNoStore);
                },
          child: Text(s.updateNow),
        ),
      ],
    );
  }
}

class _WhatsNewCard extends ConsumerWidget {
  const _WhatsNewCard({required this.notes});
  final ReleaseNotes notes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    return _Card(
      icon: Icons.auto_awesome_rounded,
      title: s.whatsNewTitle('${notes.version}'),
      points: notes.forLocale(locale),
      actions: [
        TextButton(onPressed: () => ref.read(updateProvider.notifier).closeWhatsNew(), child: Text(s.whatsNewOk)),
      ],
    );
  }
}
