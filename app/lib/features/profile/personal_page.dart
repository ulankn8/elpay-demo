import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/failure.dart';
import '../../core/format.dart';
import '../../core/l10n/failure_text.dart';
import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../state/providers.dart';

/// Личные данные: имя, почта, номер телефона.
/// Смену номера подтверждаем кодом — как при входе.
class PersonalPage extends ConsumerStatefulWidget {
  const PersonalPage({super.key});

  @override
  ConsumerState<PersonalPage> createState() => _PersonalPageState();
}

class _PersonalPageState extends ConsumerState<PersonalPage> {
  late final _name = TextEditingController(text: ref.read(sessionProvider)?.name ?? '');
  late final _email = TextEditingController(text: ref.read(sessionProvider)?.email ?? '');
  late final _address = TextEditingController(text: ref.read(sessionProvider)?.address ?? '');
  String? _emailError;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _address.dispose();
    super.dispose();
  }

  void _save() {
    final s = S.of(context);
    final email = _email.text.trim();
    if (email.isNotEmpty && !isValidEmail(email)) {
      setState(() => _emailError = s.emailError);
      return;
    }
    setState(() => _emailError = null);
    final session = ref.read(sessionProvider);
    if (session == null) return;
    ref.read(sessionProvider.notifier).update(session.copyWith(
          name: _name.text.trim(),
          email: email.isEmpty ? null : email,
          address: _address.text.trim(),
        ));
    showAppSnack(context, s.saved);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final session = ref.watch(sessionProvider);

    return Scaffold(
      appBar: AppBar(title: Text(s.personalData)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: context.pagePadding(8, 28),
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: s.nameFull),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: s.emailLabel,
                hintText: s.emailHint,
                errorText: _emailError,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _address,
              decoration: InputDecoration(labelText: s.addressLabel),
            ),
            const SizedBox(height: 18),
            AppCard(
              child: AppRow(
                leading: CatTile('power', Icons.smartphone_rounded, soft: true),
                title: session?.phone ?? '—',
                subtitle: s.phoneChangeLead,
                // Под номером, а не сбоку: рядом с длинной кыргызской подписью
                // кнопки номер рвался на две строки.
                badge: OutlinedButton(
                  onPressed: () => _changePhone(context),
                  child: Text(s.phoneChange),
                ),
              ),
            ),
            const SizedBox(height: 22),
            FilledButton(onPressed: _save, child: Text(s.save)),
          ],
        ),
      ),
    );
  }

  void _changePhone(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => const _PhoneSheet(),
      );
}

/// Смена номера: новый номер → код на него → сохранить.
class _PhoneSheet extends ConsumerStatefulWidget {
  const _PhoneSheet();
  @override
  ConsumerState<_PhoneSheet> createState() => _PhoneSheetState();
}

class _PhoneSheetState extends ConsumerState<_PhoneSheet> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _phoneError, _codeError;

  /// Куда уже послан код; null — ещё не просили.
  String? _sentTo;
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  String? get _demoCode => ref.read(authInfoProvider).value?.valueOrNull?.demoCode;

  Future<void> _send() async {
    final s = S.of(context);
    if (_phone.text.replaceAll(RegExp(r'\D'), '').length != 9) {
      return setState(() => _phoneError = s.phoneError);
    }
    final to = '+996 ${phoneMask(_phone.text)}';
    setState(() => _busy = true);
    final failure = (await ref.read(authRepoProvider).sendCode(method: AuthMethod.phone, destination: to)).failureOrNull;
    if (!mounted) return;
    setState(() {
      _busy = false;
      _phoneError = switch (failure) {
        null => null,
        AppFailure(field: 'to') => s.phoneError,
        _ => authErrorText(s, failure, demo: _demoCode != null),
      };
      if (failure == null) _sentTo = to;
    });
  }

  Future<void> _save() async {
    final s = S.of(context);
    final to = _sentTo!;
    setState(() => _busy = true);
    final failure = (await ref
            .read(authRepoProvider)
            .changeContact(method: AuthMethod.phone, destination: to, code: _code.text.trim()))
        .failureOrNull;
    if (!mounted) return;
    if (failure != null) {
      return setState(() {
        _busy = false;
        _codeError = authErrorText(s, failure, demo: _demoCode != null);
      });
    }
    final session = ref.read(sessionProvider);
    if (session != null) await ref.read(sessionProvider.notifier).update(session.copyWith(phone: to));
    if (!mounted) return;
    showAppSnack(context, s.saved);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    ref.watch(authInfoProvider);
    final sentTo = _sentTo;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          Brand.gutter, 4, Brand.gutter, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 6, left: 2),
              child: Text(s.phoneChange, style: context.t.headlineSmall),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14, left: 2),
              child: Text(s.phoneChangeLead, style: context.t.bodySmall),
            ),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              // Номер поправили — прежний код к нему не подойдёт.
              onChanged: (_) => setState(() {
                _phoneError = null;
                _sentTo = null;
              }),
              decoration: InputDecoration(
                labelText: s.phoneLabel,
                prefixText: '+996 ',
                hintText: s.phoneHint,
                errorText: _phoneError,
                errorMaxLines: 3,
              ),
            ),
            if (sentTo != null) ...[
              const SizedBox(height: 12),
              Text(s.otpSentPhone(sentTo.replaceAll(' ', '\u00A0')), style: context.t.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: _code,
                autofocus: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                onChanged: (_) => setState(() => _codeError = null),
                decoration: InputDecoration(labelText: s.otpTitle, errorText: _codeError, errorMaxLines: 3),
              ),
              if (_demoCode != null) ...[
                const SizedBox(height: 10),
                Tip(s.otpDemo),
              ],
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _busy ? null : (sentTo == null ? _send : _save),
              child: Text(sentTo == null ? s.getCode : s.save),
            ),
            // Новый код: сюда же приходят, когда прежний устарел.
            if (sentTo != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: _busy ? null : _send, child: Text(s.otpResend)),
            ],
          ],
        ),
      ),
    );
  }
}
