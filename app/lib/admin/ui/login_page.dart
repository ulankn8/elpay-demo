import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/result.dart';
import '../../core/tokens.dart';
import '../data/models.dart';
import '../state/admin_state.dart';
import '../state/server_state.dart';
import 'kit.dart';

/// Вход: рабочая почта → код из письма. Регистрации нет — доступ выдаёт ElTolom.
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  String? _emailError, _codeError;
  /// Куда послан код; null — ещё не просили. Имя известно только в демо.
  String? _sentTo;
  Staff? _who;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final info = ref.read(loginInfoProvider).value?.valueOrNull;
    if (_busy || info == null) return;
    final email = _email.text.trim();
    final Result<Staff>? known = info.demoCode == null ? null : ref.read(adminStoreProvider).requestCode(email);
    setState(() => _busy = true);
    final f = known?.failureOrNull ?? (await ref.read(cabinetApiProvider)?.requestCode(email))?.failureOrNull;
    if (!mounted) return;
    setState(() {
      _busy = false;
      // Второй код попросили рано — первый ещё действует, поле для него не прячем.
      if (f != null && _sentTo == email) {
        _codeError = known?.failureOrNull?.message ?? loginFailureText(f);
        return;
      }
      _emailError = f == null ? null : known?.failureOrNull?.message ?? loginFailureText(f);
      _who = known?.valueOrNull;
      _sentTo = f == null ? email : null;
      _codeError = null;
    });
  }

  Future<void> _enter() async {
    setState(() => _busy = true);
    final r = await ref.read(actionsProvider).signIn(_email.text, _code.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      final f = r.failureOrNull;
      _codeError = f == null ? null : loginFailureText(f);
      if (f != null) _code.clear();
    });
    final s = r.valueOrNull;
    if (s != null) context.go(s.role == Role.admin ? '/adm/orgs' : '/svc/overview');
  }

  Future<void> _demo(String email, String code) async {
    _email.text = email;
    await _send();
    if (mounted && _sentTo != null) _code.text = code;
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(loginInfoProvider);
    final demoCode = info.value?.valueOrNull?.demoCode;
    final length = info.value?.valueOrNull?.codeLength ?? 6;
    final wide = MediaQuery.sizeOf(context).width >= 520 + 80 + 440 + 64; // рядом помещаются оба столбца с полями
    final card = Container(
      width: 440,
      padding: const EdgeInsets.fromLTRB(32, 32, 32, 28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 40, offset: Offset(0, 18))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Вход в кабинет службы', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -.4)),
          const SizedBox(height: 6),
          const Text('Рабочая почта сотрудника — пришлём на неё код', style: T.sub),
          const SizedBox(height: 22),
          Field2(
            label: 'Рабочая почта',
            child: TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'имя@служба.kg',
                errorText: _emailError,
                errorMaxLines: 3,
                prefixIcon: const Icon(Icons.mail_outline_rounded, size: 18),
                suffixIcon: _sentTo != null ? const Icon(Icons.check_circle_rounded, color: Brand.primary, size: 20) : null,
              ),
              onChanged: (_) {
                if (_sentTo != null || _emailError != null) {
                  setState(() {
                    _sentTo = _who = null;
                    _emailError = null;
                  });
                }
              },
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(height: 14),
          if (info.value case Fail())
            Note(
              tone: Tone.bad,
              action: TextButton(onPressed: () => ref.invalidate(loginInfoProvider), child: const Text('Повторить')),
              child: const Text('Сервер не отвечает'),
            )
          else if (_sentTo == null)
            FilledButton(
              onPressed: _busy || !info.hasValue ? null : _send,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('Получить код'),
            )
          else ...[
            Note(
              tone: Tone.ok,
              icon: Icons.mark_email_read_outlined,
              child: Text(switch (_who) {
                final who? => 'Код отправлен на ${who.email}. ${who.name}${who.pending ? ', это ваш первый вход' : ''}.',
                null => 'Код отправлен на $_sentTo. Он действует 10 минут.',
              }),
            ),
            const SizedBox(height: 14),
            Field2(
              label: 'Код из письма',
              hint: demoCode == null ? null : 'В демо код всегда $demoCode',
              child: TextField(
                controller: _code,
                autofocus: true, // код вводят сразу после «Получить код»
                keyboardType: TextInputType.number,
                maxLength: length,
                autofillHints: const [AutofillHints.oneTimeCode],
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 8),
                decoration: InputDecoration(counterText: '', errorText: _codeError, errorMaxLines: 3, hintText: '•' * length),
                onChanged: (v) {
                  if (v.length == length) _enter();
                },
                onSubmitted: (_) => _enter(),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _busy ? null : _enter,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: Text(_busy ? 'Входим…' : 'Войти в кабинет'),
            ),
            const SizedBox(height: 6),
            TextButton(onPressed: _busy ? null : _send, child: const Text('Отправить код ещё раз')),
          ],
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 12),
          Text(
            demoCode == null
                ? 'Нет доступа? Попросите коллегу пригласить вас или напишите менеджеру ElTolom.'
                : 'Нет доступа? Напишите менеджеру ElTolom: Азамат Кадыров, a.kadyrov@eltolom.example',
            style: T.sub,
          ),
          if (demoCode != null) ...[
            const SizedBox(height: 16),
            const Text('ДЕМО-ВХОД', style: T.th),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, email) in const [
                  ('Жыпар · Ошводоканал', 'jypar@oshvodokanal.kg'),
                  ('Нургуль · первый вход', 'nurgul@oshvodokanal.kg'),
                  ('Админ ElTolom', 'a.kadyrov@eltolom.example'),
                ])
                  ActionChip(label: Text(label), onPressed: () => _demo(email, demoCode)),
              ],
            ),
          ],
        ],
      ),
    );

    final pitch = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Brand.primary, borderRadius: BorderRadius.circular(12)),
              child: const Text(
                'El',
                style: TextStyle(fontWeight: FontWeight.w700, color: Brand.onPrimary, fontSize: 18),
              ),
            ),
            const SizedBox(width: 12),
            const Flexible(
              child: Text(
                'ElTolom · Кабинет службы',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 40),
        const Text(
          'Ваши абоненты\nи их оплаты — в одном окне',
          style: TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w700, height: 1.15, letterSpacing: -1),
        ),
        const SizedBox(height: 18),
        const Text('Для водоканала, электросети, вывоза мусора, садиков и школ Оша.', style: TextStyle(color: K.sideInk, fontSize: 16, height: 1.5)),
        const SizedBox(height: 32),
        for (final (i, t) in const [
          (Icons.upload_rounded, 'Абоненты и начисления — файлом из 1С, как есть'),
          (Icons.verified_rounded, 'Кто оплатил и сколько — по каждому лицевому, сразу'),
          (Icons.download_rounded, 'Реестр платежей обратно в 1С — каждый день в 18:00'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: const Color(0x291FB886), borderRadius: BorderRadius.circular(10)),
                  child: Icon(i, color: Brand.primary, size: 19),
                ),
                const SizedBox(width: 14),
                Flexible(
                  child: Text(
                    t,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [K.side, Color(0xFF123B31), Color(0xFF0B2420)]),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: wide
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(width: 520, child: pitch),
                      const SizedBox(width: 80),
                      card,
                    ],
                  )
                : card,
          ),
        ),
      ),
    );
  }
}
