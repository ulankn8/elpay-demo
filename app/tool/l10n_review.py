# -*- coding: utf-8 -*-
"""Кыргызский перевод на проверку носителю языка — и обратно в код.

    python3 tool/l10n_review.py export docs/ky_review.xlsx
    python3 tool/l10n_review.py apply  docs/ky_review.xlsx

export — таблица Excel: лист «Интерфейс» (все строки S: ключ, русский,
кыргызский) и лист «Названия» (словарь _kyData: поставщики, подписи
реквизитов, афиша). Носитель языка заполняет колонку «Исправление»
только там, где перевод неверен, и может оставить комментарий.

apply — переносит исправления в SKy и _kyData файла lib/core/l10n/s.dart.
Строку с подстановками ($n, ${sum}) скрипт не тронет, если в исправлении
потерялась хоть одна подстановка: такой перевод сломал бы сборку или смысл.

Нужен openpyxl: pip install openpyxl
"""
import io
import re
import sys

P = 'lib/core/l10n/s.dart'

ENTRY = re.compile(r"@override\s+(String\s+(?:get\s+)?(\w+)[^=]*?)\s*=>\s*(.+?);\s*\n", re.S)
SIMPLE = re.compile(r"^'((?:[^'\\]|\\.)*)'$", re.S)
DATA = re.compile(r'^  "((?:[^"\\]|\\.)*)": "((?:[^"\\]|\\.)*)",?\s*$', re.M)
PARAM = re.compile(r'\$\{?\w+\}?')


def _block(s, head):
    i = s.index(head)
    return i, s.index('\n}\n', i)


def entries(s, head):
    i, j = _block(s, head)
    out = {}
    for m in ENTRY.finditer(s, i, j):
        out[m.group(2)] = (m.group(3).strip(), m.start(3), m.end(3))
    return out


def shown(expr):
    m = SIMPLE.match(' '.join(expr.split()))
    return m.group(1).replace("\\'", "'") if m else expr


def export(path):
    from openpyxl import Workbook
    from openpyxl.styles import Alignment, Font, PatternFill

    s = io.open(P, encoding='utf-8').read()
    ru, ky = entries(s, 'class SRu implements S {'), entries(s, 'class SKy implements S {')
    wb = Workbook()
    ws = wb.active
    ws.title = 'Интерфейс'
    head = ['Ключ', 'Русский', 'Кыргызский (сейчас)', 'Исправление', 'Комментарий']
    ws.append(head)
    for key, (expr, _, _) in ru.items():
        if key == 'tr' or key not in ky:
            continue
        ws.append([key, shown(expr), shown(ky[key][0]), '', ''])
    names = wb.create_sheet('Названия')
    names.append(['Русский', 'Кыргызский (сейчас)', 'Исправление', 'Комментарий'])
    for m in DATA.finditer(s[s.index('const Map<String, String> _kyData'):]):
        names.append([m.group(1), m.group(2), '', ''])
    for sheet, widths in ((ws, [26, 50, 50, 50, 30]), (names, [40, 40, 40, 30])):
        for col, w in enumerate(widths):
            sheet.column_dimensions[chr(65 + col)].width = w
        for cell in sheet[1]:
            cell.font = Font(bold=True)
            cell.fill = PatternFill('solid', fgColor='DEF3EC')
        for row in sheet.iter_rows(min_row=2):
            for cell in row:
                cell.alignment = Alignment(wrap_text=True, vertical='top')
        sheet.freeze_panes = 'A2'
    wb.save(path)
    print('строк интерфейса: %d, названий: %d → %s' % (ws.max_row - 1, names.max_row - 1, path))


def _lit(text):
    return "'" + text.replace('\\', '\\\\').replace("'", "\\'") + "'"


def apply(path):
    from openpyxl import load_workbook

    s = io.open(P, encoding='utf-8').read()
    wb = load_workbook(path)
    ky = entries(s, 'class SKy implements S {')
    edits, skipped = [], []
    for key, _ru, _now, fix, *_ in wb['Интерфейс'].iter_rows(min_row=2, values_only=True):
        fix = (fix or '').strip()
        if not fix or key not in ky:
            continue
        expr, a, b = ky[key]
        if not SIMPLE.match(' '.join(expr.split())):
            skipped.append('%s — сложное выражение, править руками' % key)
            continue
        if sorted(PARAM.findall(shown(expr))) != sorted(PARAM.findall(fix)):
            skipped.append('%s — в исправлении не те подстановки (%s)' % (key, ', '.join(PARAM.findall(shown(expr)))))
            continue
        edits.append((a, b, _lit(fix)))
    for a, b, new in sorted(edits, reverse=True):
        s = s[:a] + new + s[b:]
    data_fixed = 0
    for ru, _now, fix, *_ in wb['Названия'].iter_rows(min_row=2, values_only=True):
        fix = (fix or '').strip()
        if not fix:
            continue
        pat = re.compile(r'^(  "%s": )"(?:[^"\\]|\\.)*"' % re.escape(ru), re.M)
        s, n = pat.subn(lambda m: m.group(1) + '"' + fix.replace('"', '\\"') + '"', s, count=1)
        data_fixed += n
    io.open(P, 'w', encoding='utf-8').write(s)
    print('исправлено строк интерфейса: %d, названий: %d' % (len(edits), data_fixed))
    for line in skipped:
        print('пропущено:', line)


if __name__ == '__main__':
    if len(sys.argv) != 3 or sys.argv[1] not in ('export', 'apply'):
        print(__doc__)
        sys.exit(1)
    (export if sys.argv[1] == 'export' else apply)(sys.argv[2])
