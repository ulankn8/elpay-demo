import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/failure.dart';
import '../../core/l10n/failure_text.dart';
import '../../core/l10n/s.dart';
import '../../core/result.dart';
import '../../core/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';

class OtpPage extends ConsumerStatefulWidget {
  const OtpPage({super.key, required this.method, required this.destination});
  final AuthMethod method;
  final String destination;

  @override
  ConsumerState<OtpPage> createState() => _OtpPageState();
}

class _OtpPageState extends ConsumerState<OtpPage> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  int _left = 59;
  bool _checking = false;
  bool _ok = false;
  String? _error;

  /// Код в демонстрации; null — вход настоящий, подсказывать нечего.
  String? get _demoCode => ref.read(authInfoProvider).value?.valueOrNull?.demoCode;
  int get _length => ref.read(authInfoProvider).value?.valueOrNull?.codeLength ?? 6;

  @override
  void initState() {
    super.initState();
    _startTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _left = 59);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_left > 0) setState(() => _left--);
      if (_left <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _verify(String code) async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final result = await ref.read(authRepoProvider).verify(
          method: widget.method,
          destination: widget.destination,
          code: code,
        );
    if (!mounted) return;
    switch (result) {
      case Ok(value: final session):
        setState(() => _ok = true);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!mounted) return;
        await ref.read(sessionProvider.notifier).signIn(session);
        if (!mounted) return;
        context.go(ref.read(prefsProvider).onboarded ? '/home' : '/setup');
      case Fail(:final failure):
        setState(() {
          _error = authErrorText(S.of(context), failure, demo: _demoCode != null);
          // Устаревший код ждать нечего: новый можно просить сразу.
          if (failure.field == 'old') _left = 0;
          _checking = false;
          _ctrl.clear();
        });
        HapticFeedback.heavyImpact();
    }
  }

  Future<void> _resend() async {
    setState(() => _error = null);
    _startTimer();
    final AppFailure? failure = (await ref
            .read(authRepoProvider)
            .sendCode(method: widget.method, destination: widget.destination))
        .failureOrNull;
    if (failure == null || !mounted) return;
    setState(() {
      _error = authErrorText(S.of(context), failure, demo: _demoCode != null);
      _left = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    final value = _ctrl.text;
    ref.watch(authInfoProvider);
    final length = _length;
    final demoCode = _demoCode;
    final sent = switch (widget.method) {
      AuthMethod.email => s.otpSentEmail(widget.destination),
      AuthMethod.telegram => '${s.byTelegram}: ${widget.destination}',
      AuthMethod.phone => s.otpSentPhone(widget.destination),
    };

    return Scaffold(
      appBar: AppBar(leading: const BackButton()),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: context.pagePadding(8, 20),
                children: [
                  Text(s.otpTitle, textAlign: TextAlign.center, style: context.t.headlineMedium),
                  const SizedBox(height: 8),
                  // Номер целиком на одной строке: разорванный посередине
                  // не сверить взглядом. «Изменить» — под ним.
                  Text(sent.replaceFirst(widget.destination, widget.destination.replaceAll(' ', '\u00A0')),
                      textAlign: TextAlign.center,
                      style: context.t.bodyMedium?.copyWith(color: c.muted)),
                  Center(
                    child: TextButton(
                      onPressed: () => context.pop(),
                      child: Text(s.otpChange),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: SizedBox(
                      width: length > 4 ? 340 : 300,
                      child: Stack(
                        children: [
                          Opacity(
                            opacity: 0,
                            alwaysIncludeSemantics: true,
                            child: TextField(
                              controller: _ctrl,
                              decoration: InputDecoration(labelText: s.otpTitle),
                              focusNode: _focus,
                              keyboardType: TextInputType.number,
                              maxLength: length,
                              autofillHints: const [AutofillHints.oneTimeCode],
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              onChanged: (v) {
                                setState(() {});
                                if (v.length == length) _verify(v);
                              },
                            ),
                          ),
                          // Имя для читалки экрана — у самого поля под клетками.
                          GestureDetector(
                            excludeFromSemantics: true,
                            onTap: () => _focus.requestFocus(),
                            child: Row(
                              children: [
                                for (var i = 0; i < length; i++) ...[
                                  if (i > 0) SizedBox(width: length > 4 ? 8 : 12),
                                  Expanded(
                                    child: _Cell(
                                      char: i < value.length ? value[i] : '',
                                      active: value.length == i && !_ok,
                                      ok: _ok,
                                      error: _error != null,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Center(
                    child: _Status(
                      checking: _checking && !_ok,
                      ok: _ok,
                      error: _error,
                      left: _left,
                      onResend: _resend,
                    ),
                  ),
                ],
              ),
            ),
            if (demoCode != null)
             Padding(
              padding: context.pagePadding(0, 12),
              child: InkWell(
                borderRadius: BorderRadius.circular(Brand.radiusRow),
                onTap: () {
                  _ctrl.text = demoCode;
                  setState(() {});
                  _verify(_ctrl.text);
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                      color: c.line2, borderRadius: BorderRadius.circular(Brand.radiusRow)),
                  child: Row(
                    children: [
                      Icon(
                          widget.method == AuthMethod.email
                              ? Icons.mail_outline_rounded
                              : widget.method == AuthMethod.telegram
                                  ? Icons.send_rounded
                                  : Icons.smartphone_rounded,
                          color: c.ink3),
                      const SizedBox(width: 12),
                      Expanded(child: Text(s.otpDemo, style: context.t.bodyLarge)),
                      Text(s.otpPaste,
                          style: TextStyle(
                              fontWeight: FontWeight.w700, color: c.accent, fontSize: 14)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.char, required this.active, required this.ok, required this.error});
  final String char;
  final bool active, ok, error;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final border = error
        ? Theme.of(context).colorScheme.error
        : ok
            ? Brand.primary
            : active
                ? Brand.primary
                : c.line;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: 72,
      decoration: BoxDecoration(
        color: ok ? c.chipOkBg : c.soft2,
        borderRadius: BorderRadius.circular(Brand.radiusRow),
        border: Border.all(color: border, width: 1.5),
        boxShadow: active
            ? [BoxShadow(color: Brand.primary.withValues(alpha: .14), blurRadius: 0, spreadRadius: 4)]
            : null,
      ),
      alignment: Alignment.center,
      child: Text(char,
          style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: ok ? Brand.p700 : Theme.of(context).colorScheme.onSurface)),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({
    required this.checking,
    required this.ok,
    required this.error,
    required this.left,
    required this.onResend,
  });
  final bool checking, ok;
  final String? error;
  final int left;
  final VoidCallback onResend;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    if (ok) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_rounded, color: Brand.primary, size: 20),
          const SizedBox(width: 8),
          Text(s.otpOk, style: TextStyle(fontWeight: FontWeight.w600, color: c.accent)),
        ],
      );
    }
    if (checking) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
          const SizedBox(width: 10),
          Text(s.otpChecking, style: context.t.bodyMedium?.copyWith(color: c.muted)),
        ],
      );
    }
    if (error != null) {
      return Column(
        children: [
          Semantics(
            liveRegion: true,
            child: Text(error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
          ),
          // Раньше после ошибки кнопка пропадала, и новый код было не попросить.
          if (left <= 0) TextButton(onPressed: onResend, child: Text(s.otpResend)),
        ],
      );
    }
    if (left > 0) {
      return Text(s.otpResendIn('0:${left.toString().padLeft(2, '0')}'),
          style: context.t.bodyMedium?.copyWith(color: c.muted));
    }
    return TextButton(onPressed: onResend, child: Text(s.otpResend));
  }
}
