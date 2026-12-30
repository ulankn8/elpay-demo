import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'failure.dart';
import 'l10n/failure_text.dart';
import 'l10n/s.dart';
import 'tokens.dart';

/// Круглая иконка услуги: цветной градиент из брендбука.
class CatTile extends StatelessWidget {
  const CatTile(this.cat, this.icon, {super.key, this.size = 44, this.soft = false, this.radius = 12});
  final String cat;
  final IconData icon;
  final double size, radius;
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final colors = Brand.category[cat] ?? Brand.category['city']!;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: soft ? null : Brand.gradient(cat),
        color: soft ? colors.last.withValues(alpha: dark ? .22 : .14) : null,
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Icon(icon,
          size: size * .5,
          color: soft ? (dark ? colors.first : colors.last) : Colors.white),
    );
  }
}

/// Белая карточка-группа с мягкой тенью — базовый контейнер интерфейса.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding, this.onTap, this.margin});
  final Widget child;
  final EdgeInsets? padding, margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(Brand.radiusCard),
        border: dark ? Border.all(color: c.line2) : null,
        boxShadow: dark
            ? null
            : [BoxShadow(color: Brand.ink.withValues(alpha: .06), blurRadius: 2, offset: const Offset(0, 1))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      ),
    );
  }
}

/// Строка списка: иконка — заголовок с подписью — хвост.
class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.badge,
  });

  final Widget? leading, trailing;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final VoidCallback? onTap;
  final bool chevron;

  /// Метка под подписью: рядом с названием она отнимала у него всю строку.
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final toggle = trailing is Switch ? trailing! as Switch : null;
    final change = toggle?.onChanged;
    final row = InkWell(
      // Переключатель срабатывает от нажатия на всю строку, а не только
      // на сам ползунок.
      onTap: onTap ?? (change == null ? null : () => change(!toggle!.value)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.titleMedium),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: context.t.bodySmall?.copyWith(color: subtitleColor ?? c.muted)),
                    ),
                  if (badge != null) Padding(padding: const EdgeInsets.only(top: 6), child: badge),
                ],
              ),
            ),
            if (trailing != null) const SizedBox(width: 12),
            ?trailing,
            if (chevron)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(Icons.chevron_right_rounded, size: 20, color: c.muted2),
              ),
          ],
        ),
      ),
    );
    // Читалка экрана называет переключатель вместе с подписью строки.
    return toggle == null ? row : MergeSemantics(child: row);
  }
}

/// Разделитель внутри карточки — как в прототипе, с отступом под иконку.
class RowDivider extends StatelessWidget {
  const RowDivider({super.key, this.indent = 74});
  final double indent;
  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, thickness: 1, indent: indent, color: context.c.line2);
}

enum ChipTone { soft, ok, warn, bad }

class AppChip extends StatelessWidget {
  const AppChip(this.text, {super.key, this.tone = ChipTone.soft, this.icon});
  final String text;
  final ChipTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (bg, fg) = switch (tone) {
      ChipTone.ok => (c.chipOkBg, c.chipOkFg),
      ChipTone.warn => (c.chipWarnBg, c.chipWarnFg),
      ChipTone.bad => (c.chipBadBg, c.chipBadFg),
      ChipTone.soft => (c.chipSoftBg, c.chipSoftFg),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
          // Flexible — чтобы длинная подпись сжималась многоточием,
          // а не распирала строку жёлто-чёрной полосой.
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.w600, color: fg, height: 1.2)),
          ),
        ],
      ),
    );
  }
}

/// Сумма с приглушённым «сом».
class Amount extends StatelessWidget {
  const Amount(this.text, {super.key, this.size = 16, this.color});
  final String text;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => RichText(
        text: TextSpan(
          style: TextStyle(
            fontFamily: 'Montserrat',
            fontSize: size,
            fontWeight: FontWeight.w700,
            color: color ?? Theme.of(context).colorScheme.onSurface,
            letterSpacing: -.2,
          ),
          children: [
            TextSpan(text: text),
            TextSpan(
              text: ' сом',
              style: TextStyle(
                fontSize: size * .62,
                fontWeight: FontWeight.w600,
                color: context.c.muted,
              ),
            ),
          ],
        ),
      );
}

/// Заголовок секции: «Счета» + необязательная подпись справа.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 26, 2, 12),
        child: Row(
          children: [
            Expanded(
              child: Semantics(header: true, child: Text(title, style: context.t.titleLarge)),
            ),
            ?trailing,
          ],
        ),
      );
}

/// Подсказка-плашка (информационная).
class Tip extends StatelessWidget {
  const Tip(this.text, {super.key, this.icon = Icons.info_outline_rounded, this.tone});
  final String text;
  final IconData icon;
  final ChipTone? tone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (bg, fg) = switch (tone) {
      ChipTone.ok => (c.chipOkBg, c.chipOkFg),
      ChipTone.warn => (c.chipWarnBg, c.chipWarnFg),
      ChipTone.bad => (c.chipBadBg, c.chipBadFg),
      _ => (c.tipBg, c.tipFg),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Brand.radiusRow)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 13.5, height: 1.45, fontWeight: FontWeight.w500, color: fg)),
          ),
        ],
      ),
    );
  }
}

/// Таблица «ключ — значение»: карточка, значения ровно по правому краю.
class KeyValueBox extends StatelessWidget {
  const KeyValueBox(this.rows, {super.key});
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.line2),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: Text(rows[i].$1,
                        style: context.t.bodyMedium?.copyWith(color: c.muted)),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 3,
                    child: Text(rows[i].$2,
                        textAlign: TextAlign.right,
                        style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Копируемая строка реквизитов.
class CopyRow extends StatelessWidget {
  const CopyRow(this.label, this.value, {super.key, required this.copiedText});
  final String label, value, copiedText;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return InkWell(
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: value));
        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text('$label: $copiedText')));
        }
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.t.labelSmall?.copyWith(color: c.muted)),
                  const SizedBox(height: 2),
                  Text(value,
                      style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            Icon(Icons.copy_rounded, size: 18, color: c.muted2),
          ],
        ),
      ),
    );
  }
}

/// Пустое состояние.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.lead, this.action});
  final IconData icon;
  final String title;
  final String? lead;

  /// Куда идти дальше: пустой экран без кнопки — тупик.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: c.chipOkBg, shape: BoxShape.circle),
            child: Icon(icon, color: c.accent, size: 28),
          ),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: context.t.titleMedium),
          if (lead != null) ...[
            const SizedBox(height: 6),
            Text(lead!, textAlign: TextAlign.center, style: context.t.bodySmall),
          ],
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}

void showAppSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Короткое подтверждение опасного действия.
Future<bool?> confirmDialog(BuildContext context, String question, String action) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(question),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: Theme.of(ctx).colorScheme.error),
          child: Text(action),
        ),
      ],
    ),
  );
}

/// Экран ошибки с понятной причиной и кнопкой «Повторить».
/// Текст берётся по типу ошибки, а не из технического сообщения.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.failure, this.onRetry, this.compact = false});

  final AppFailure failure;
  final VoidCallback? onRetry;
  final bool compact;

  /// Оставлено для экранов, которым нужен только заголовок (шторка кода,
  /// снек). Сам текст живёт в core/l10n/failure_text.dart — там же, где
  /// подписи и правило про кнопку «Повторить».
  static String titleFor(BuildContext context, AppFailure f) =>
      failureTitle(S.of(context), f);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    final title = failureTitle(s, failure);
    final lead = failureLead(s, failure);

    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: c.chipBadBg,
          borderRadius: BorderRadius.circular(Brand.radiusRow),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 18, color: c.chipBadFg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w600, color: c.chipBadFg)),
            ),
            if (onRetry != null)
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  foregroundColor: c.chipBadFg,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Text(s.retryAction),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: c.chipBadBg, shape: BoxShape.circle),
            child: Icon(
              failure.isNetwork ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
              color: c.chipBadFg,
              size: 28,
            ),
          ),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: context.t.titleMedium),
          if (lead != null) ...[
            const SizedBox(height: 6),
            Text(lead, textAlign: TextAlign.center, style: context.t.bodySmall),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(s.retryAction),
            ),
          ],
        ],
      ),
    );
  }
}

/// Плашка «нет сети» — показываем над данными из кэша.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, this.onRetry});
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = context.c;
    return Container(
      padding: EdgeInsets.fromLTRB(14, onRetry == null ? 10 : 0, onRetry == null ? 14 : 2, onRetry == null ? 10 : 0),
      decoration: BoxDecoration(
        color: c.chipWarnBg,
        borderRadius: BorderRadius.circular(Brand.radiusRow),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 17, color: c.chipWarnFg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(s.offlineBanner,
                style: TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w600, color: c.chipWarnFg)),
          ),
          if (onRetry != null)
            IconButton(
              onPressed: onRetry,
              tooltip: s.retryAction,
              icon: Icon(Icons.refresh_rounded, size: 20, color: c.chipWarnFg),
            ),
        ],
      ),
    );
  }
}

/// Скелет списка на время первой загрузки — вместо пустого экрана.
class LoadingRows extends StatelessWidget {
  const LoadingRows({super.key, this.count = 3});
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AppCard(
      child: Column(
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const RowDivider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                        color: c.line2, borderRadius: BorderRadius.circular(12)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(height: 12, width: 140, color: c.line2),
                        const SizedBox(height: 8),
                        Container(height: 10, width: 90, color: c.line2),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Единая триада «загрузка → ошибка → данные» поверх AsyncValue.
///
/// До неё каждый экран писал свои восемь строк `when(...)`, и выходило
/// по-разному: где скелетон, где пустота, где `Text('$e')`. Здесь одно
/// правило на всё приложение:
///
/// * данных ещё нет и идёт загрузка → [skeleton] или [LoadingRows];
/// * данных нет и есть ошибка → [ErrorView] с текстом из S и повтором;
/// * данные есть → [data], а над ними [OfflineBanner], если они
///   сохранённые ([stale]) или последнее обновление упало по сети;
/// * данные есть, но пустые → [empty], если он задан.
///
/// Ошибка приводится к AppFailure через `failureOf`, поэтому сырое
/// исключение до пользователя не доходит ни одним путём.
///
/// Возвращает блок, а не экран: ставится внутрь прокручиваемой колонки
/// (ListView, SingleChildScrollView), как это уже сделано в accounts_page.
class AsyncSection<T> extends StatelessWidget {
  const AsyncSection({
    super.key,
    required this.value,
    required this.data,
    this.onRetry,
    this.skeleton,
    this.empty,
    this.isEmpty,
    this.stale = false,
    this.compactError = false,
    this.gap = 12,
  });

  final AsyncValue<T> value;

  /// Что рисовать, когда данные есть.
  final Widget Function(T data) data;

  /// Нажатие «Повторить» — и в ErrorView, и в плашке офлайна.
  final VoidCallback? onRetry;

  /// Чем занять место на первой загрузке. По умолчанию — [LoadingRows].
  final Widget? skeleton;

  /// Что показать, если [isEmpty] сказал «пусто». null — рисуем [data].
  final Widget? empty;
  final bool Function(T value)? isEmpty;

  /// Репозиторий отдал сохранённые данные (Cached.fromCache).
  final bool stale;

  /// Ошибка без данных рисуется плашкой, а не на весь экран.
  final bool compactError;

  /// Отступ между плашкой и содержимым.
  final double gap;

  @override
  Widget build(BuildContext context) {
    final v = value;

    if (!v.hasValue) {
      if (v.hasError) {
        return ErrorView(
          failure: failureOf(v.error),
          onRetry: onRetry,
          compact: compactError,
        );
      }
      return skeleton ?? const LoadingRows();
    }

    final loaded = v.requireValue;
    final showEmpty = empty != null && (isEmpty?.call(loaded) ?? false);
    final content = showEmpty ? empty! : data(loaded);

    // Данные есть, но обновить их не удалось. Нет сети — это офлайн, и
    // честная плашка «показываем сохранённое»; всё остальное — ошибка,
    // и её нельзя выдавать за офлайн.
    final failure = v.hasError ? failureOf(v.error) : null;
    final Widget? banner = stale || (failure?.isNetwork ?? false)
        ? OfflineBanner(onRetry: onRetry)
        : failure == null
            ? null
            : ErrorView(failure: failure, onRetry: onRetry, compact: true);

    if (banner == null) return content;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [banner, SizedBox(height: gap), content],
    );
  }
}

/// Липкая панель внизу экрана: «Итого» и главное действие.
///
/// Ровно та разметка, что уже стоит в object_page, bill_details_page и
/// new_payment_page — вынесена без изменения вида, чтобы три копии
/// перестали расходиться по отступам и цвету границы.
class AppBottomBar extends StatelessWidget {
  const AppBottomBar({
    super.key,
    required this.action,
    this.label,
    this.amount,
    this.amountSize = 22,
    this.note,
  });

  /// Кнопка (или Row из кнопок) — всегда во всю ширину панели.
  final Widget action;

  /// Подпись слева: «Итого», «Выбрано 2 из 5».
  final String? label;

  /// Уже отформатированная сумма — панель не знает про деньги и форматы.
  final String? amount;
  final double amountSize;

  /// Строка между итогом и кнопкой: подсказка, предупреждение, чипы.
  final Widget? note;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final hasTotal = label != null || amount != null;
    return Container(
      padding: EdgeInsets.fromLTRB(
        context.gutter,
        12,
        context.gutter,
        MediaQuery.of(context).padding.bottom + 14,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(top: BorderSide(color: c.line2)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasTotal) ...[
            Row(
              children: [
                Expanded(child: Text(label ?? '', style: context.t.titleMedium)),
                if (amount != null) Amount(amount!, size: amountSize),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (note != null) ...[note!, const SizedBox(height: 12)],
          action,
        ],
      ),
    );
  }
}

/// Каркас шторки: клавиатура не закрывает поля, вырез не режет кнопку.
///
/// `viewInsets` + SafeArea + Column(min, stretch) + заголовок
/// headlineSmall — это было скопировано примерно в двенадцати шторках,
/// и в половине из них про viewInsets забыли, поэтому поле ввода
/// уезжало под клавиатуру. Ставится в `builder` у showModalBottomSheet.
class AppSheet extends StatelessWidget {
  const AppSheet({
    super.key,
    required this.children,
    this.title,
    this.lead,
    this.header,
  });

  /// Содержимое под заголовком. Длинный список оборачивают в
  /// `Flexible(child: SingleChildScrollView(...))` — как в pay_sheet.
  final List<Widget> children;

  final String? title;
  final String? lead;

  /// Шапка над заголовком: иконка услуги, строка счёта.
  final Widget? header;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Brand.gutter, 6, Brand.gutter, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (header != null) ...[header!, const SizedBox(height: 18)],
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 3),
                    child: Text(title!, style: context.t.headlineSmall),
                  ),
                if (lead != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 13),
                    child: Text(lead!, style: context.t.bodySmall),
                  ),
                ...children,
              ],
            ),
          ),
        ),
      );
}

/// Галочка-квадрат 26×26 из прототипа в области нажатия 48×48: по самому
/// квадрату пальцем не попасть. Отступы вокруг ставят с учётом [slack].
///
/// Material Checkbox выглядит иначе и не даёт нужного радиуса, поэтому
/// в экранах жила своя копия — дважды, с разным цветом рамки.
/// [onTap] == null делает галочку недоступной: именно это нужно
/// заблокированному кандидату в мастере подключения.
class AppCheckbox extends StatelessWidget {
  const AppCheckbox({
    super.key,
    required this.on,
    this.onTap,
    this.size = 26,
    this.radius = 8,
    this.iconSize = 16,
    this.label,
  });

  static const tapSize = 48.0;

  /// Пустое поле вокруг квадрата внутри области нажатия.
  static const slack = (tapSize - 26) / 2;

  final bool on;
  final VoidCallback? onTap;
  final double size, radius, iconSize;

  /// Что отмечает галочка — для читалки экрана.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onTap != null;
    final border = on ? Brand.primary : (enabled ? c.muted2 : c.line2);
    return Semantics(
      checked: on,
      enabled: enabled,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox.square(
          dimension: tapSize,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: on ? Brand.primary : Colors.transparent,
                border: Border.all(color: border, width: 1.6),
                borderRadius: BorderRadius.circular(radius),
              ),
              child: on
                  ? Icon(Icons.check_rounded, size: iconSize, color: Brand.onPrimary)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Поле с подписью над ним. Подпись отдана самому полю: иначе читалка экрана
/// объявляет его без имени.
class LabeledField extends StatelessWidget {
  const LabeledField({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 2),
            child: ExcludeSemantics(child: Text(label, style: context.t.labelMedium)),
          ),
          Semantics(label: label, child: child),
        ],
      );
}

/// Переключатель разделов: одна дорожка, выбранный — белой плашкой.
///
/// Раньше жил тремя копиями (вход, отчёты, подключение счёта) разной высоты,
/// все ниже 48 точек и без имени для читалки экрана и клавиатуры.
class AppSegmented<T> extends StatelessWidget {
  const AppSegmented({super.key, required this.items, required this.value, required this.onChanged});

  final List<(T, String, IconData?)> items;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final scheme = Theme.of(context).colorScheme;
    // Длинной подписи — больше места: поровну «По лицевому счёту» сжималось
    // и было мельче соседней вкладки. Короткие стоят поровну.
    final long = items.any((e) => e.$2.length > 12) ||
        MediaQuery.textScalerOf(context).scale(10) > 11;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.line2, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          for (final (id, label, icon) in items)
            Expanded(
              flex: long ? label.length + 5 : 1,
              child: Semantics(
                button: true,
                selected: id == value,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  height: 48,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: id == value ? scheme.surface : scheme.surface.withValues(alpha: 0),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: id == value
                        ? [
                            BoxShadow(
                                color: Brand.ink.withValues(alpha: .08),
                                blurRadius: 8,
                                offset: const Offset(0, 2)),
                          ]
                        : null,
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: () => onChanged(id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Center(
                          // Крупный шрифт и узкий телефон: подпись сжимается
                          // целиком, а не обрывается многоточием.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (icon != null) ...[
                                  Icon(icon,
                                      size: 17, color: id == value ? scheme.onSurface : c.muted),
                                  const SizedBox(width: 7),
                                ],
                                Text(label,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: id == value ? scheme.onSurface : c.muted,
                                    )),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Знак ElTolom: зелёная опора и три перекладины, как в брендбуке ELBAGAR.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28, this.ink});
  final double size;

  /// Цвет верхних перекладин; по умолчанию — цвет текста темы.
  final Color? ink;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _MarkPainter(ink ?? Theme.of(context).colorScheme.onSurface)),
      );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.ink);
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 240;
    final green = Paint()..color = Brand.primary;
    final dark = Paint()..color = ink;
    RRect r(double x, double y, double w, double h) => RRect.fromRectAndRadius(
          Rect.fromLTWH(x * k, y * k, w * k, h * k),
          Radius.circular(3 * k),
        );
    canvas.drawRRect(r(45, 40, 38, 160), green);
    canvas.drawRRect(r(45, 162, 150, 38), green);
    canvas.drawRRect(r(95, 40, 100, 38), dark);
    canvas.drawRRect(r(95, 101, 100, 38), dark);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.ink != ink;
}
