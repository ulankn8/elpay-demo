import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/glow.dart';
import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// Первый экран. Вид перенесён из витрины (`index.html`, «Приветствие»):
/// летящие счета над тёмной карточкой «К оплате» и цветное свечение.
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> with TickerProviderStateMixin {
  /// Появление: строки всплывают друг за другом.
  late final _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  /// Полёт счетов: 4,5 секунды вверх, столько же вниз. Конечный: минуту
  /// на этом экране никто не проводит, а забытый телефон не греется.
  late final _fly = AnimationController(vsync: this, duration: const Duration(seconds: 9));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _enter.value = 1;
      _fly.value = 0;
    } else if (_enter.isDismissed) {
      _enter.forward();
      _fly.repeat(count: 5);
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _fly.dispose();
    super.dispose();
  }

  Widget _rise(int order, Widget child) => _Rise(enter: _enter, order: order, child: child);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(Brand.gutter, 8, Brand.gutter, 12),
                  child: _Narrow(
                    minHeight: math.max(0, box.maxHeight - 20),
                    child: Column(
                      // Лишняя высота делится поровну над картинкой и под текстом.
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _rise(0, const _Top()),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 22),
                            _WelcomeArt(rise: _rise, fly: _fly),
                            const SizedBox(height: 24),
                            _rise(
                              6,
                              Text(s.welcomeTitle,
                                  style: context.t.headlineMedium?.copyWith(fontSize: 30, height: 1.15)),
                            ),
                            const SizedBox(height: 8),
                            _rise(
                              7,
                              Text(s.welcomeLead,
                                  style: context.t.bodyMedium?.copyWith(fontSize: 15, height: 1.5, color: c.muted)),
                            ),
                          ],
                        ),
                        const SizedBox.shrink(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Brand.gutter, 8, Brand.gutter, 12),
              child: _Narrow(
                child: Column(
                  children: [
                    FilledButton.icon(
                      onPressed: () => context.push('/login'),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                      iconAlignment: IconAlignment.end,
                      label: Text(s.start),
                    ),
                    TextButton(
                      onPressed: () => context.push('/login'),
                      child: Text(s.haveAccount),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.location_on_outlined, size: 14, color: c.muted),
                        const SizedBox(width: 6),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(s.welcomeCity, style: context.t.bodySmall?.copyWith(color: c.muted)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// На широком экране — та же колонка, что на телефоне: картинка собрана под
/// его ширину и растянутой разваливается. Прокрутка при этом остаётся во весь
/// экран, иначе свечение обрежется по краю колонки.
class _Narrow extends StatelessWidget {
  const _Narrow({required this.child, this.minHeight = 0});
  final Widget child;
  final double minHeight;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight, maxWidth: 440 - 2 * Brand.gutter),
          child: child,
        ),
      );
}

/// Всплывает на 12 точек, каждая следующая строка на 60 мс позже.
class _Rise extends StatelessWidget {
  const _Rise({required this.enter, required this.order, required this.child});
  final AnimationController enter;
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final from = (order + 1) * .06;
    final show = enter.drive(CurveTween(curve: Interval(from, from + .5, curve: const Cubic(.22, .8, .24, 1))));
    return FadeTransition(
      opacity: show,
      child: AnimatedBuilder(
        animation: show,
        builder: (_, child) => Transform.translate(offset: Offset(0, 12 * (1 - show.value)), child: child),
        child: child,
      ),
    );
  }
}

/// Знак, имя и язык: язык нужен до входа, в профиль ещё не попасть.
class _Top extends ConsumerWidget {
  const _Top();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final now = ref.watch(settingsProvider).locale.languageCode;
    return Row(
      children: [
        const BrandMark(size: 30),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            const TextSpan(children: [
              TextSpan(text: 'El', style: TextStyle(color: Brand.primary)),
              TextSpan(text: 'Tolom'),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 22, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurface),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: c.line2, borderRadius: BorderRadius.circular(14)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (code, name, full) in const [('ru', 'RU', 'Русский'), ('ky', 'KY', 'Кыргызча')])
                Semantics(
                  button: true,
                  selected: now == code,
                  label: full,
                  excludeSemantics: true,
                  onTap: () => ref.read(settingsProvider.notifier).setLocale(code),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(11),
                    onTap: () => ref.read(settingsProvider.notifier).setLocale(code),
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: now == code ? Theme.of(context).colorScheme.surface : null,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: now == code ? Theme.of(context).colorScheme.onSurface : c.muted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Пятна свечения за счетами: голубое, розовое и жёлтое.
const _glow = [
  GlowSpot(Color(0x99A9C8F8),
      size: 190, anchor: Alignment.topLeft, shift: Offset(55, 105), drift: Offset(80, -30), grow: .9),
  GlowSpot(Color(0x99FFC6E0),
      size: 170, anchor: Alignment.topRight, shift: Offset(-35, 165), drift: Offset(-70, 50), grow: 1.15),
  GlowSpot(Color(0x99FFE3A8),
      size: 150, anchor: Alignment(-.3, -1), shift: Offset(75, 55), drift: Offset(-70, 50), grow: 1.15),
];

/// Летящие счета и карточка «К оплате» — «всё в одном месте» без слов.
///
/// Это картинка: читалке экрана она не нужна, а крупный шрифт телефона
/// её не раздвигает — смысл сказан заголовком ниже.
class _WelcomeArt extends StatelessWidget {
  const _WelcomeArt({required this.rise, required this.fly});
  final Widget Function(int order, Widget child) rise;
  final Animation<double> fly;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    // Названия и суммы — те же, что в живом списке счетов: на кыргызском
    // первый экран переводится вместе со всем приложением.
    final bills = [
      ('trash', Icons.delete_outline_rounded, 'Ош-Тазалык', 180.0, 0.0, -4.0, 0.0),
      ('power', Icons.bolt_rounded, 'Электросеть', 564.44, .18, 3.0, 1.2),
      ('water', Icons.water_drop_outlined, 'Водоканал', 205.0, .03, -2.0, 2.4),
      ('kid', Icons.child_care_rounded, 'Садик «Балапан»', 3500.0, .14, 2.5, 3.3),
    ];
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: SizedBox(
          height: 296,
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              clipBehavior: Clip.none,
              children: [
                const Positioned.fill(child: Glow(spots: _glow)),
                for (final (i, (cat, icon, title, sum, left, angle, delay)) in bills.indexed)
                  Positioned(
                    top: 48.0 * i,
                    left: box.maxWidth * left,
                    width: math.min(290, box.maxWidth * .82),
                    child: rise(
                      i + 1,
                      AnimatedBuilder(
                        animation: fly,
                        builder: (_, child) => Transform.translate(
                          // Туда и обратно за 9 секунд, у каждого счёта свой сдвиг.
                          offset: Offset(0, -3.5 * (1 - math.cos(2 * math.pi * (fly.value + delay / 9)))),
                          child: Transform.rotate(angle: angle * math.pi / 180, child: child),
                        ),
                        child: _FlyingBill(cat: cat, icon: icon, title: s.tr(title), sum: '${som(sum)} ${s.som}'),
                      ),
                    ),
                  ),
                Positioned(top: 190, left: 0, right: 0, height: 106, child: rise(5, const _Total())),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FlyingBill extends StatelessWidget {
  const _FlyingBill({required this.cat, required this.icon, required this.title, required this.sum});
  final String cat, title, sum;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        height: 52,
        padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          boxShadow: _shadow(context),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(gradient: Brand.gradient(cat), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, size: 18, color: Colors.white),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            Text(sum, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

class _Total extends StatelessWidget {
  const _Total();

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: context.c.heroBg,
        // Зелёный отсвет из правого верхнего угла.
        gradient: RadialGradient(
          center: Alignment.topRight,
          radius: 2.2,
          colors: [Color.alphaBlend(const Color(0x4D1FB886), context.c.heroBg), context.c.heroBg],
          stops: const [0, .55],
        ),
        borderRadius: BorderRadius.circular(Brand.radiusCard),
        boxShadow: _shadow(context),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${s.toPay} · ${s.billsCount(4)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF9FB4AC))),
          const SizedBox(height: 4),
          Row(
            children: [
              // На узком телефоне сумма уменьшается, а не выталкивает кнопку.
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text('${som(4449.44)} ${s.som}',
                      style: const TextStyle(
                          fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -.26, color: Colors.white)),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(color: Brand.primary, borderRadius: BorderRadius.circular(12)),
                child: Text(s.payAll,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Brand.onPrimary)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

List<BoxShadow> _shadow(BuildContext context) => [
      Theme.of(context).brightness == Brightness.dark
          ? const BoxShadow(color: Color(0x8C000000), blurRadius: 36, offset: Offset(0, 14))
          : const BoxShadow(color: Color(0x1A1E2A32), blurRadius: 32, offset: Offset(0, 12)),
    ];
