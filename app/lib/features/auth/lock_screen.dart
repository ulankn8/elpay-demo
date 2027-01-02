import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/device_auth.dart';
import '../../core/format.dart';
import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// Обёртка над всем приложением: следит за фоном и закрывает экран
/// замком, пока не введён код-пароль.
///
/// Стоит в `MaterialApp.builder` — над навигатором, поэтому ни одна
/// ссылка и ни один «назад» замок не обходят.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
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
    final lock = ref.read(lockProvider.notifier);
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) lock.paused();
    if (state == AppLifecycleState.resumed) lock.resumed();
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(lockProvider);
    return Stack(
      children: [
        // Под замком приложение не рисуется: в переключателе задач
        // и на скриншоте не должно быть сумм и адресов.
        Offstage(offstage: locked, child: TickerMode(enabled: !locked, child: widget.child)),
        if (locked) const Positioned.fill(child: LockScreen()),
      ],
    );
  }
}

/// Экран замка: код-пароль и Face ID или отпечаток.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  bool _bio = false;
  bool _forgotAsked = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerBiometrics(auto: true));
  }

  Future<void> _offerBiometrics({bool auto = false}) async {
    final lock = ref.read(lockProvider.notifier);
    final ready = await lock.biometricsReady();
    if (!mounted) return;
    setState(() => _bio = ready);
    if (!ready) return;
    final r = await lock.unlockWithBiometrics(S.of(context).bioUnlockReason);
    if (!mounted || r == DeviceAuthResult.ok || auto) return;
    if (r == DeviceAuthResult.unavailable) setState(() => _error = S.of(context).bioUnavailable);
  }

  Future<bool> _onPin(String pin) async {
    final s = S.of(context);
    final lock = ref.read(lockProvider.notifier);
    final r = await lock.checkPin(pin);
    if (!mounted) return r == PinCheck.ok;
    switch (r) {
      case PinCheck.ok:
        return true;
      case PinCheck.wrong:
        setState(() => _error = s.lockWrong(lock.attemptsLeft));
        return false;
      case PinCheck.signedOut:
        showAppSnack(context, s.lockedOut);
        return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: Brand.gutter, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                children: [
                  const BrandMark(size: 44),
                  const SizedBox(height: 18),
                  Text(s.lockTitle, style: context.t.headlineSmall, textAlign: TextAlign.center),
                  const SizedBox(height: 22),
                  PinPad(
                    onComplete: _onPin,
                    error: _error,
                    onBiometrics: _bio ? () => _offerBiometrics() : null,
                  ),
                  const SizedBox(height: 14),
                  if (_forgotAsked) ...[
                    Text(s.lockForgotLead, textAlign: TextAlign.center, style: context.t.bodySmall?.copyWith(color: c.muted)),
                    TextButton(onPressed: () => ref.read(lockProvider.notifier).forgot(), child: Text(s.lockForgot)),
                  ] else
                    TextButton(onPressed: () => setState(() => _forgotAsked = true), child: Text(s.lockForgot)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Подтверждение личности перед крупным платежом.
///
/// Код-пароль выключен — остаётся осознанное согласие на сумму: личность
/// подтвердить нечем. Включён — сначала Face ID или отпечаток, если они
/// разрешены, иначе (или после «Отмены») — код-пароль в шторке.
Future<bool> confirmIdentity(BuildContext context, WidgetRef ref, double amount) async {
  final s = S.of(context);
  final sec = ref.read(securityProvider);
  if (!sec.pinOn) {
    final agreed = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        title: Text(s.confirmTitle),
        content: Text('${s.confirmBigLead}\n${som(amount)} ${s.som}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.pay)),
        ],
      ),
    );
    return agreed ?? false;
  }

  final lock = ref.read(lockProvider.notifier);
  if (await lock.biometricsReady()) {
    final r = await ref.read(deviceAuthProvider).authenticate(s.bioPayReason(som(amount)));
    if (r == DeviceAuthResult.ok) return true;
  }
  if (!context.mounted) return false;

  final ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _PinSheet(amount: amount),
  );
  return ok ?? false;
}

class _PinSheet extends ConsumerStatefulWidget {
  const _PinSheet({required this.amount});
  final double amount;

  @override
  ConsumerState<_PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends ConsumerState<_PinSheet> {
  String? _error;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AppSheet(
      title: s.payConfirmPin,
      lead: '${som(widget.amount)} ${s.som}',
      children: [
        PinPad(
          error: _error,
          onComplete: (pin) async {
            final lock = ref.read(lockProvider.notifier);
            final r = await lock.checkPin(pin);
            if (!context.mounted) return r == PinCheck.ok;
            if (r == PinCheck.ok) {
              Navigator.pop(context, true);
              return true;
            }
            if (r == PinCheck.signedOut) {
              Navigator.pop(context, false);
              return false;
            }
            setState(() => _error = s.lockWrong(lock.attemptsLeft));
            return false;
          },
        ),
      ],
    );
  }
}

/// Четыре точки и цифровая клавиатура.
///
/// Своя клавиатура, а не системная: системная показывает подсказки
/// и запоминает ввод, а здесь нужен ровно код из четырёх цифр.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.onComplete, this.error, this.onBiometrics, this.length = 4});

  /// Вызывается, когда набраны все цифры. false — код не подошёл,
  /// точки очищаются.
  final Future<bool> Function(String pin) onComplete;
  final String? error;
  final VoidCallback? onBiometrics;
  final int length;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  bool _busy = false;

  Future<void> _tap(String d) async {
    if (_busy || _pin.length >= widget.length) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += d);
    if (_pin.length < widget.length) return;
    _busy = true;
    final ok = await widget.onComplete(_pin);
    if (!mounted) return;
    if (!ok) HapticFeedback.heavyImpact();
    setState(() {
      _pin = '';
      _busy = false;
    });
  }

  void _back() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = S.of(context);
    Widget key(Widget child, {VoidCallback? onTap, String? label}) => Semantics(
          button: true,
          label: label,
          child: InkResponse(
            onTap: onTap,
            radius: 36,
            child: SizedBox(width: 76, height: 64, child: Center(child: child)),
          ),
        );
    Widget digit(String d) => key(
          Text(d, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600)),
          onTap: () => _tap(d),
          label: d,
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: '${_pin.length} / ${widget.length}',
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  margin: const EdgeInsets.symmetric(horizontal: 9),
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _pin.length ? Brand.primary : Colors.transparent,
                    border: Border.all(color: i < _pin.length ? Brand.primary : c.muted2, width: 1.6),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: Center(
            child: widget.error == null
                ? null
                : Text(widget.error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.error)),
          ),
        ),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final d in row) digit(d)]),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            widget.onBiometrics == null
                ? const SizedBox(width: 76, height: 64)
                : key(const Icon(Icons.fingerprint_rounded, size: 30, color: Brand.primary),
                    onTap: widget.onBiometrics, label: s.bioUnlockBtn),
            digit('0'),
            key(Icon(Icons.backspace_outlined, size: 24, color: c.muted), onTap: _back, label: '⌫'),
          ],
        ),
      ],
    );
  }
}
