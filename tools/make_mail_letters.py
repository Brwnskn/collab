#!/usr/bin/env python3
"""Writes app/lib/mail_east.dart: the older Japanese, Chinese and Korean letters that emails still use.
They come from Python's own tables. Run it only when a table has to change."""
from pathlib import Path


def letter(code, name):
    try:
        text = bytes(code).decode(name)
    except UnicodeDecodeError:
        return '\ufffd'
    return text if len(text) == 1 and ord(text) < 0x10000 and not 0xd800 <= ord(text) < 0xf900 else '\ufffd'


def table(rows):
    # Dart leaves away the first line break after the quotes, so there is always one.
    # An empty end of a row is left away, because the app fills it with the sign for an unknown letter.
    return "'''\n" + '\n'.join(''.join(r).rstrip('\ufffd') for r in rows).replace('\\', '\\\\').replace('$', '\\$') + "'''"


def sjis(row, cell):
    lead = row // 2 + (0x81 if row < 62 else 0xc1)
    trail = cell + 0x9f if row % 2 else cell + (0x40 if cell < 63 else 0x41)
    return letter((lead, trail), 'cp932')


tables = {
    'gbk': [[letter((a, b), 'gb18030') for b in range(0x40, 0xff)] for a in range(0x81, 0xff)],
    'big5': [[letter((a, b), 'cp950') for b in range(0x40, 0xff)] for a in range(0x81, 0xff)],
    'korean': [[letter((a, b), 'cp949') for b in range(0x40, 0xff)] for a in range(0x81, 0xff)],
    'japanese': [[sjis(r, c) for c in range(94)] for r in range(120)],
}
out = "/// Older Japanese, Chinese and Korean letters that emails still use, one line for each first byte.\n/// Made by tools/make_mail_letters.py. Don't change it by hand.\nconst eastLetters = {\n"
out += ''.join(f"  '{k}': {table(v)},\n" for k, v in tables.items()) + '};\n'
Path(__file__).resolve().parent.parent.joinpath('app/lib/mail_east.dart').write_text(out, encoding='utf-8')
print(f'mail_east.dart: {len(out.encode()) // 1024} KB')
