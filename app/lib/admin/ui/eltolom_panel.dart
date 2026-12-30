import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/failure.dart';
import '../../core/format.dart';
import '../../core/result.dart';
import '../data/cabinet_api.dart';
import '../data/models.dart';
import '../state/admin_state.dart';
import '../state/server_state.dart';
import 'kit.dart';

/// Подключён ли ElTolom у службы и одна кнопка, чтобы подключить.
///
/// Один и тот же блок у службы («Приём оплаты») и у админа (карточка
/// службы). Настроек здесь нет намеренно: банк, тестовый режим и отключение
/// живут на сайте ElTolom, и две копии одних настроек разошлись бы.
///
/// Показывать только когда сервер есть ([cabinetApiProvider] не null).
class EltolomPanel extends ConsumerStatefulWidget {
  const EltolomPanel({super.key, required this.org, this.back});
  final Org org;

  /// С чем вернулись с сайта ElTolom: `?eltolom=ok|cancelled|error|live`.
  final String? back;

  @override
  ConsumerState<EltolomPanel> createState() => _EltolomPanelState();
}

class _EltolomPanelState extends ConsumerState<EltolomPanel> {
  bool _busy = false;

  /// Вкладка уже уходит на сайт ElTolom.
  bool _leaving = false;

  /// Настройки ElTolom открываются в другой вкладке. Когда человек вернулся
  /// сюда, приём оплаты там могли выключить — или подключить.
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _onResume);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  void _onResume() {
    // Вернулись кнопкой «Назад»: браузер показал прежнюю страницу как была,
    // с занятой кнопкой. Освобождаем её.
    if (_leaving) setState(() => _leaving = _busy = false);
    _reload();
  }

  void _reload() => ref.invalidate(eltolomLinkProvider(widget.org.id));

  Future<void> _connect() async {
    if (_busy) return; // второе нажатие успевает раньше перерисовки
    setState(() => _busy = true);
    final r = await ref.read(cabinetApiProvider)!.connect(widget.org.id);
    if (!mounted) return;
    switch (r) {
      case Ok(value: final url):
        // Кнопку не отпускаем: страница сейчас сменится.
        _leaving = true;
        ref.read(fileGatewayProvider).openHere(url);
      case Fail(:final failure):
        setState(() => _busy = false);
        final refused = failure.kind == FailureKind.validation && failure.message.isNotEmpty;
        toast(context, refused ? failure.message : 'Не получилось начать подключение. Попробуйте ещё раз.', bad: true);
        // Вход закончился или службу подключили из другой вкладки —
        // блок сам покажет, как есть.
        _reload();
    }
  }

  Future<void> _signInAgain() async {
    await ref.read(actionsProvider).signOut();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(eltolomLinkProvider(widget.org.id));
    final r = async.value; // при обновлении остаётся прежнее — блок не мигает
    final back = _backNote(r?.valueOrNull);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (back != null) ...[back, const SizedBox(height: 14)],
        Panel(
          child: switch (r) {
            null => const Row(
              children: [
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4)),
                SizedBox(width: 12),
                Expanded(child: Text('Проверяем, подключён ли приём оплаты…', style: T.body)),
              ],
            ),
            Ok(value: final link) => _link(link),
            Fail(:final failure) => _failure(failure, retrying: async.isLoading),
          },
        ),
      ],
    );
  }

  /// Сообщение после возврата. Адрес с `?eltolom=…` остаётся в истории и
  /// закладках, поэтому «Готово» — только если приём оплаты и правда
  /// подключён, а «не получилось» — только если нет.
  Note? _backNote(EltolomLink? link) {
    final on = link?.status == LinkStatus.on;
    return switch (widget.back) {
      'ok' when on => const Note(tone: Tone.ok, icon: Icons.check_circle_outline_rounded, child: Text('Готово, ElTolom подключён.')),
      'cancelled' when !on => const Note(tone: Tone.soft, child: Text('Вы отказались от подключения, ничего не изменилось. Подключить можно в любой момент.')),
      'error' when !on => const Note(
        tone: Tone.bad,
        child: Text('Подключить не получилось. Попробуйте ещё раз. Если снова не выйдет, напишите менеджеру ElTolom.'),
      ),
      'live' when !on => const Note(
        tone: Tone.warn,
        child: Text('Вы выбрали настоящие платежи, а вход в этот кабинет пока демонстрационный. Подключите ещё раз и выберите тестовый режим.'),
      ),
      _ => null,
    };
  }

  Widget _block(IconData icon, String title, {String? text, List<Widget> children = const []}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          SoftIcon(icon, size: 42),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: T.h2)),
        ],
      ),
      if (text != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(text, style: T.body),
        ),
      for (final c in children) Padding(padding: const EdgeInsets.only(top: 14), child: c),
    ],
  );

  Widget _connectButton(String label) => FilledButton(
    onPressed: _busy ? null : _connect,
    style: FilledButton.styleFrom(
      minimumSize: Size(isNarrow(context) ? double.infinity : 300, 54),
      textStyle: const TextStyle(fontFamily: K.font, fontSize: 16, fontWeight: FontWeight.w700),
    ),
    child: Text(_busy ? 'Открываем ElTolom…' : label, textAlign: TextAlign.center),
  );

  Widget _link(EltolomLink l) => switch (l.status) {
    LinkStatus.off => _block(
      Icons.qr_code_2_rounded,
      'Оплата в приложении ElTolom',
      text: 'Жители платят службе «${widget.org.name}» прямо в приложении, а деньги приходят сразу на её счёт. Банк вы выберете на сайте ElTolom, он откроется сам.',
      children: [_connectButton('Подключить ElTolom')],
    ),
    LinkStatus.on => _block(
      l.bank == false ? Icons.account_balance_outlined : Icons.check_rounded,
      l.bank == false ? 'Проверьте банк в ElTolom' : 'Подключено',
      // «Принимает» говорим только после первого созданного платежа: шлюз
      // подключает и магазин без банка, а банк подключают на его сайте.
      text: switch (l.bank) {
        true => 'Служба «${widget.org.name}» принимает оплату в приложении ElTolom.',
        false =>
          'Последний платёж жителя не создался: банк не подключён или не принял доступ. Подключите его в настройках заново. Если уже подключили, всё готово: надпись исчезнет после следующего платежа.',
        null => 'Жители могут платить службе «${widget.org.name}» в приложении. Проверьте в настройках, что банк подключён: без него платежи не создаются.',
      },
      children: [
        Kv([
          ('Магазин в ElTolom', l.shop),
          if (l.connectedAt case final at?) ('Дата подключения', '${longDate(at)}, ${hhmm(at)}'),
        ]),
        if (l.test) const Note(tone: Tone.warn, icon: Icons.science_outlined, child: Text('Тестовый режим: деньги не участвуют')),
        if (l.cabinetUrl case final url?)
          OutlinedButton.icon(
            onPressed: () => ref.read(fileGatewayProvider).openTab(url),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Настройки в ElTolom'),
          ),
      ],
    ),
    LinkStatus.lost => _block(
      Icons.link_off_rounded,
      'Подключение выключено в ElTolom',
      text: 'Сейчас жители не могут платить службе «${widget.org.name}» в приложении.',
      children: [_connectButton('Подключить снова')],
    ),
  };

  Widget _failure(AppFailure f, {required bool retrying}) {
    final retry = OutlinedButton(onPressed: retrying ? null : _reload, child: Text(retrying ? 'Проверяем…' : 'Повторить'));
    if (f.kind == FailureKind.auth) {
      final refusal = ref.read(serverSessionProvider).refusal;
      return _block(
        Icons.lock_outline_rounded,
        'Войдите ещё раз',
        // Вход на сервере один на весь браузер: в соседней вкладке могли
        // выйти или войти от другой службы.
        text: f.code == '403'
            ? 'В этом браузере вошли от другой службы, поэтому настройки службы «${widget.org.name}» закрыты.'
            : refusal.isNotEmpty
            ? 'Сервер не принял вход: $refusal'
            : 'Приём оплаты настраивают после входа, а он закончился или не дошёл до сервера.',
        children: [FilledButton(onPressed: _signInAgain, child: const Text('Войти ещё раз'))],
      );
    }
    if (f.kind == FailureKind.notFound) {
      return _block(
        Icons.hourglass_top_rounded,
        'Для этой службы оплата пока не открыта',
        text: 'Службу «${widget.org.name}» сначала добавляет команда ElTolom. После этого здесь появится кнопка подключения.',
        children: [retry],
      );
    }
    final refused = f.kind == FailureKind.validation && f.message.isNotEmpty;
    return _block(
      Icons.cloud_off_rounded,
      refused ? 'Сервер не принял запрос' : 'Сервер не отвечает',
      text: refused ? f.message : 'Проверьте интернет и попробуйте ещё раз. Остальной кабинет работает как обычно.',
      children: [retry],
    );
  }
}
