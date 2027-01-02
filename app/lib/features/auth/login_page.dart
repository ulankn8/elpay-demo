import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/failure.dart';
import '../../core/format.dart';
import '../../core/l10n/failure_text.dart';
import '../../core/l10n/s.dart';
import '../../core/result.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../state/providers.dart';

/// Вход: телефон (OTP), почта (OTP) и Telegram.
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  AuthMethod? _picked;
  final _phone = TextEditingController();
  final _email = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _tgWaiting = false;
  bool _opened = false;

  /// Как войти прямо сейчас, говорит сервер.
  Result<AuthInfo>? get _info => ref.read(authInfoProvider).value;
  List<AuthMethod> get _methods => _info?.valueOrNull?.methods ?? const [];
  bool get _demo => _info?.valueOrNull?.isDemo ?? false;
  AuthMethod get _method => _methods.contains(_picked) ? _picked! : _methods.firstOrNull ?? AuthMethod.phone;

  @override
  void dispose() {
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  String get _destination => switch (_method) {
        AuthMethod.phone => '+996 ${phoneMask(_phone.text)}',
        AuthMethod.email => _email.text.trim(),
        AuthMethod.telegram => '@eltolom_bot',
      };

  Future<void> _submit() async {
    final s = S.of(context);
    setState(() => _error = null);
    if (_method == AuthMethod.phone &&
        _phone.text.replaceAll(RegExp(r'\D'), '').length != 9) {
      setState(() => _error = s.phoneError);
      return;
    }
    if (_method == AuthMethod.email && !isValidEmail(_email.text)) {
      setState(() => _error = s.emailError);
      return;
    }
    final (method, to) = (_method, _destination);
    setState(() => _busy = true);
    final failure = (await ref.read(authRepoProvider).sendCode(method: method, destination: to)).failureOrNull;
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = switch (failure) {
        null => null,
        AppFailure(field: 'to') => method == AuthMethod.phone ? s.phoneError : s.emailError,
        _ => authErrorText(s, failure, demo: _demo),
      };
    });
    if (failure == null) context.push('/otp', extra: (method, to));
  }

  Future<void> _telegram() async {
    final s = S.of(context);
    final repo = ref.read(authRepoProvider);
    final requestId = 'req-${DateTime.now().millisecondsSinceEpoch}';
    final uri = repo.telegramLoginUri(requestId);
    setState(() => _tgWaiting = true);
    // Ссылку открывает бот-клиент; в этой сборке показываем её и ждём подтверждения.
    await Clipboard.setData(ClipboardData(text: uri.toString()));
    if (mounted) showAppSnack(context, s.telegramWait);
    final handle = (await repo.telegramApproval(requestId)).valueOrNull;
    if (!mounted) return;
    setState(() => _tgWaiting = false);
    if (handle != null) context.push('/otp', extra: (AuthMethod.telegram, handle));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    final info = ref.watch(authInfoProvider);
    final failure = info.value?.failureOrNull;
    final ready = _methods.isNotEmpty;
    if (ready && !_opened) {
      _opened = true;
      // Пример номера — только в демонстрации: настоящий житель стирал бы чужой.
      if (_demo) _phone.text = '555 12 34 56';
    }
    return Scaffold(
      appBar: AppBar(leading: const BackButton()),
      body: SafeArea(
        child: ListView(
          padding: context.pagePadding(8, 28),
          children: [
            Text(s.loginTitle, style: context.t.headlineMedium),
            const SizedBox(height: 8),
            Text(s.loginLead, style: context.t.bodyMedium?.copyWith(color: c.muted)),
            const SizedBox(height: 22),
            if (_methods.length > 1) ...[
              AppSegmented<AuthMethod>(
                items: [
                  for (final m in _methods)
                    switch (m) {
                      AuthMethod.phone => (m, s.byPhone, Icons.smartphone_rounded),
                      AuthMethod.email => (m, s.byEmail, Icons.mail_outline_rounded),
                      AuthMethod.telegram => (m, s.byTelegram, Icons.send_rounded),
                    },
                ],
                value: _method,
                onChanged: (m) => setState(() {
                  _picked = m;
                  _error = null;
                }),
              ),
              const SizedBox(height: 22),
            ],
            if (!ready) ...[
              if (info.isLoading)
                const Center(child: CircularProgressIndicator())
              else if (failure != null)
                ErrorView(failure: failure, onRetry: () => ref.invalidate(authInfoProvider))
              else
                EmptyState(
                  icon: Icons.lock_clock_outlined,
                  title: s.loginClosed,
                  action: OutlinedButton(
                    onPressed: () => ref.invalidate(authInfoProvider),
                    child: Text(s.retryAction),
                  ),
                ),
            ] else if (_method == AuthMethod.phone) ...[
              LabeledField(
                label: s.phoneLabel,
                child: TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  autofocus: true,
                  onChanged: (v) {
                    final masked = phoneMask(v);
                    if (masked != v) {
                      _phone.value = TextEditingValue(
                        text: masked,
                        selection: TextSelection.collapsed(offset: masked.length),
                      );
                    }
                    if (_error != null) setState(() => _error = null);
                  },
                  decoration: InputDecoration(
                    hintText: s.phoneHint,
                    errorText: _error,
                    prefixIcon: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 15, 8, 15),
                      child: Text('+996',
                          style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 0),
                  ),
                ),
              ),
            ] else if (_method == AuthMethod.email) ...[
              LabeledField(
                label: s.emailLabel,
                child: TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofocus: true,
                  autofillHints: const [AutofillHints.email],
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  decoration: InputDecoration(
                    hintText: s.emailHint,
                    errorText: _error,
                    prefixIcon: Icon(Icons.mail_outline_rounded, color: c.muted2),
                  ),
                ),
              ),
            ] else ...[
              Tip(s.telegramLead, icon: Icons.telegram_rounded),
              const SizedBox(height: 16),
              AppCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: Color(0xFF2AABEE),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.send_rounded, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('@eltolom_bot', style: context.t.titleMedium),
                          Text(_tgWaiting ? s.telegramWait : 't.me/eltolom_bot',
                              style: context.t.bodySmall),
                        ],
                      ),
                    ),
                    if (_tgWaiting)
                      const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 22),
            if (ready)
              FilledButton(
                onPressed: _busy || _tgWaiting
                    ? null
                    : (_method == AuthMethod.telegram ? _telegram : _submit),
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Brand.onPrimary))
                    : Text(_method == AuthMethod.telegram ? s.openTelegram : s.getCode),
              ),
            const SizedBox(height: 14),
            Text(s.agreement,
                textAlign: TextAlign.center,
                style: context.t.labelSmall?.copyWith(color: c.muted, height: 1.4)),
          ],
        ),
      ),
    );
  }
}
