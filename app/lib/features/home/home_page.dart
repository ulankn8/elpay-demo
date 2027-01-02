import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/s.dart';
import '../../core/tokens.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../payments/service_row.dart';
import '../stories/stories_strip.dart';
import 'object_card.dart';

/// Главная: сторисы, карточки объектов, «Новая оплата» и значки услуг.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final session = ref.watch(sessionProvider);
    final billsAsync = ref.watch(billsProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.read(billsProvider.notifier).refresh(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              // Шапка и сторисы видны всегда — даже пока грузятся начисления.
              Padding(
                padding: context.pagePadding(4, 12),
                child: _Header(
                  name: session?.firstName ?? '',
                  address: session?.address ?? '',
                ),
              ),
              const StoriesStrip(),
              const SizedBox(height: 18),
              // Загрузка, ошибка и пустота — одной триадой. Сырое '$e'
              // в интерфейс больше не попадает ни одним путём: текст
              // ошибки берётся из S внутри AsyncSection.
              //
              // Плашка офлайна остаётся здесь, а не отдаётся AsyncSection:
              // BillsState сам несёт fromCache и failure (сеть упала, а
              // кэш есть), и плашке нужен горизонтальный отступ, которого
              // карусель объектов не терпит — она идёт от края до края.
              AsyncSection<BillsState>(
                value: billsAsync,
                onRetry: () => ref.read(billsProvider.notifier).refresh(),
                skeleton: Padding(
                  padding: EdgeInsets.symmetric(horizontal: context.gutter),
                  child: const LoadingRows(count: 3),
                ),
                data: (state) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Вид ошибки разводится так же, как в AsyncSection: нет
                    // сети — честная плашка «показываем сохранённое», всё
                    // остальное (500, битый кэш, notFound) — своя причина из
                    // failure_text. Проверка kind стоит ПЕРВОЙ: refresh()
                    // выставляет fromCache вместе с failure, и порядок
                    // наоборот снова выдавал бы ошибку сервера за офлайн.
                    if (state.failure case final f? when !f.isNetwork) ...[
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: context.gutter),
                        child: ErrorView(
                          failure: f,
                          compact: true,
                          onRetry: () => ref.read(billsProvider.notifier).refresh(),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ] else if (state.failure != null || state.fromCache) ...[
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: context.gutter),
                        child: OfflineBanner(
                          onRetry: () => ref.read(billsProvider.notifier).refresh(),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (state.objects.isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: context.gutter),
                        child: AppCard(
                          child: EmptyState(
                            icon: Icons.home_outlined,
                            title: s.nothingYet,
                            lead: s.objectsLead,
                            action: FilledButton(
                              onPressed: () => context.push('/objects'),
                              child: Text(s.createObjectAction),
                            ),
                          ),
                        ),
                      )
                    else
                      _ObjectCarousel(state: state),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: context.gutter),
                child: OutlinedButton.icon(
                  onPressed: () => openNewPaymentSheet(context),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 21),
                  label: Text(s.newPayment),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                ),
              ),
              const SizedBox(height: 18),
              const ServiceIconsRow(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.name, required this.address});
  final String name, address;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final c = context.c;
    final unread = ref.watch(unreadNoticesProvider);

    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Brand.primary, Brand.p600]),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            name.isEmpty ? 'ЭП' : name.characters.take(2).toString().toUpperCase(),
            style: const TextStyle(
                fontWeight: FontWeight.w700, color: Brand.onPrimary, fontSize: 15),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.hello(name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
              if (address.isNotEmpty)
                Row(
                  children: [
                    Icon(Icons.location_on_outlined, size: 13, color: c.muted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(address,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.t.bodySmall),
                    ),
                  ],
                ),
            ],
          ),
        ),
        IconButton(
          onPressed: () => context.push('/notices'),
          tooltip: s.noticesTitle,
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: const Icon(Icons.notifications_none_rounded),
          ),
        ),
      ],
    );
  }
}

class _ObjectCarousel extends ConsumerStatefulWidget {
  const _ObjectCarousel({required this.state});
  final BillsState state;

  @override
  ConsumerState<_ObjectCarousel> createState() => _ObjectCarouselState();
}

class _ObjectCarouselState extends ConsumerState<_ObjectCarousel> {
  final _controller = PageController(viewportFraction: .93);
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final objects = widget.state.objects;
    // Карточка растёт вместе со шрифтом телефона: в прежней высоте крупный
    // шрифт сдвигал кнопку «Оплатить» за нижний край.
    final font = math.max(1.0, MediaQuery.textScalerOf(context).scale(16) / 16);
    return Column(
      children: [
        SizedBox(
          height: 322 + 110 * (font - 1),
          // На широком окне карточки листаются в той же колонке, что и всё
          // остальное. Поле слева — внутри карточки, поэтому колонка шире.
          width: math.min(MediaQuery.sizeOf(context).width, Brand.maxColumn + 2 * Brand.gutter),
          child: PageView.builder(
            // Тень карточки иначе обрезается прямоугольником.
            clipBehavior: context.gutter > Brand.gutter ? Clip.hardEdge : Clip.none,
            controller: _controller,
            itemCount: objects.length,
            padEnds: false,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => Padding(
              padding: EdgeInsets.fromLTRB(Brand.gutter, 0, i == objects.length - 1 ? Brand.gutter : 8, 0),
              child: ObjectCard(
                object: objects[i],
                bills: widget.state.byObject(objects[i].id),
                now: ref.watch(clockProvider)(),
                onPay: () => context.push('/object', extra: objects[i].id),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < objects.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == _page ? Brand.primary : context.c.muted2.withValues(alpha: .5),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
