"""Builds the app's other languages from tools/languages/*.txt. Run it from the repository's main folder, after make_words.py.
Each line is "number|words". The numbers are the order of tools/languages/order.txt, which is only ever added to."""
import json, re, pathlib, sys
app = pathlib.Path('app/lib/l10n')
lang = pathlib.Path('tools/languages')
en = json.loads((app / 'app_en.arb').read_text())
keys = [k for k in en if not k.startswith('@')]
order = lang / 'order.txt'
known = order.read_text().split() if order.exists() else []
known += [k for k in keys if k not in known]
order.write_text('\n'.join(known) + '\n')
if '--list' in sys.argv:
    print('\n'.join(f'{i}|' + en[k].replace('\n', '\\n') for i, k in enumerate(known, 1) if k in en))
    sys.exit()
marks = lambda s: sorted(set(re.findall(r'\{\w+\}', s)))
bad = 0
for file in sorted(lang.glob('*.txt')):
    if file.name == 'order.txt':
        continue
    words = dict(line.split('|', 1) for line in file.read_text().strip().splitlines())
    out = {'@@locale': file.stem}
    for i, k in enumerate(known, 1):
        if k not in en:
            continue
        text = words.get(str(i), '').strip().replace('\\n', '\n')
        # Missing words, lost names like {ai}, and lost line breaks or numbers are all mistakes.
        problem = ('missing' if not text else 'names' if marks(text) != marks(en[k])
                   else 'lines' if text.count('\n') != en[k].count('\n') else None)
        if problem:
            bad += 1
            print(file.stem, i, k, problem, text[:60])
        out[k] = text or en[k]
    (app / f'app_{file.stem}.arb').write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n')

# The emails the server sends, numbered from 1001.
mail = {}
for file in sorted(lang.glob('*.txt')):
    if file.name == 'order.txt':
        continue
    words = dict(line.split('|', 1) for line in file.read_text().strip().splitlines())
    mail[file.stem] = [words.get(str(n), '').replace('\\n', '\n') for n in range(1001, 1009)]
    if not all(mail[file.stem]) or marks(mail[file.stem][1]) != ['{code}', '{minutes}'] or marks(mail[file.stem][7]) != ['{date}']:
        bad += 1
        print(file.stem, 'emails')
pathlib.Path('server/src/mail-words.js').write_text(
    '// Made by tools/make_languages.py. Change tools/languages instead.\nexport const mailWords = '
    + json.dumps(mail, ensure_ascii=False, indent=1) + ';\n')
sys.exit(1 if bad else 0)
