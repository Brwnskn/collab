"""Makes the website's words in every language: server/public/words/XX.json. Run it from the repository's main folder, after
make_languages.py and make_help.py. Nearly all of them are the app's own words, so the two never say different things.
tools/web_words.txt holds the few that only the website and Apple's permission questions need: one line for each language, in this order."""
import json, pathlib, re, sys

ONLY_HERE = ['appleMicrophone', 'appleSpeech', 'signInAgain', 'unblocked', 'leftPay']
arb = pathlib.Path('app/lib/l10n')
site = pathlib.Path('server/public')
page = ''.join((site / f'{n}.html').read_text() for n in ('index', 'keys', 'legal', 'download'))
used = set(re.findall(r'data-t(?:-help)?="(\w+)"', page)) | set(re.findall(r"\bT\('(\w+)'", (site / 'site.js').read_text())) | set(re.findall(r": '@(\w+)'", (site / 'site.js').read_text()))
used.update({'download', 'errOffline'})
HELP = {'helpWhat': 'What a key is', 'helpAdd': 'Add a key', 'helpWhere': 'Where to get each key', 'helpWhose': 'Who is responsible for your keys', 'helpSafe': 'Keep your keys safe', 'helpSchedule': 'Scheduled items', 'helpLibrary': 'Library'}


def topics(code):
    found = []
    for line in pathlib.Path(f'tools/help/{code}.txt').read_text().splitlines():
        if line.startswith('## '):
            found.append([line[3:].strip(), []])
        elif line.startswith('# '):
            continue
        elif found and line.strip() and not line.startswith('!'):
            found[-1][1].append(line.strip())
    return found


own = {}
for line in pathlib.Path('tools/web_words.txt').read_text().strip().splitlines():
    code, *words = line.split('|')
    own[code] = dict(zip(ONLY_HERE, words, strict=True))
codes = sorted(p.stem.removeprefix('app_') for p in arb.glob('app_*.arb'))
marks = lambda s: sorted(re.findall(r'\{\w+\}', s))
bad = [f'{c}: no line in web_words.txt' for c in codes if c not in own]
picker = dict(re.findall(r"'(\w+)': '([^']+)'", pathlib.Path('app/lib/languages.dart').read_text().split('};')[0]))
where = {k: [t for t, _ in topics('en')].index(v) for k, v in HELP.items()}
(site / 'words').mkdir(exist_ok=True)
legal_ack = json.loads(pathlib.Path('tools/legal_acknowledgements.json').read_text())
legal_source = pathlib.Path('app/lib/agreements.dart').read_text()
legal_version = re.search(r"agreementVersion = '([^']+)'", legal_source)[1]
legal_date = re.search(r"legalUpdateDate = '([^']+)'", legal_source)[1]
if set(legal_ack) != set(codes):
    bad.append('Legal acknowledgement languages do not match')
for code in codes:
    app, mine, help_ = json.loads((arb / f'app_{code}.arb').read_text()), own.get(code, {}), topics(code)
    out = {}
    for key in sorted(used):
        if key in HELP:
            title, text = help_[where[key]]
            out[key] = [title, *text]
        else:
            out[key] = (mine if key in ONLY_HERE else app).get(key, '')
            if not out[key].strip() or marks(out[key]) != marks((own['en'] if key in ONLY_HERE else json.loads((arb / 'app_en.arb').read_text())).get(key, '')):
                bad.append(f'{code}: {key}')
    for key in ONLY_HERE:
        if not mine.get(key, '').strip() or marks(mine[key]) != marks(own['en'][key]):
            bad.append(f'{code}: {key}')
    texts = []
    for line in pathlib.Path(f'tools/terms/{code}.txt').read_text().splitlines():
        line = line.strip()
        if line.startswith('## '):
            texts[-1].append([line[3:]])
        elif line.startswith('# '):
            texts.append([])
        elif line:
            texts[-1][-1].append(line)
    address = re.search(r"businessAddress = '([^']+)'", pathlib.Path('app/lib/agreements.dart').read_text())[1].split('\\n')
    (site / f'words/legal_{code}.json').write_text(json.dumps({'terms': texts[0], 'privacy': texts[1], 'address': address, 'version': legal_version, 'updated': legal_date, **legal_ack[code]}, ensure_ascii=False) + '\n')
    (site / f'words/{code}.json').write_text(json.dumps(out, ensure_ascii=False, indent=0) + '\n')
(site / 'words/languages.json').write_text(json.dumps(picker, ensure_ascii=False, indent=0) + '\n')
if set(picker) != set(codes):
    bad.append('the list of languages does not match')
# Nothing on the pages may be in English only.
for name in ('index.html', 'keys.html', 'help.html', 'legal.html', 'download.html'):
    text = re.sub(r'(?s)<title>.*?</title>|<!--.*?-->', '', (site / name).read_text())
    for tag, words in re.findall(r'<([^<>]+)>([^<>]*[A-Za-z]{2}[^<>]*)<', text):
        if words.strip() != 'CollabRater':
            bad.append(f'{name}: only in English: {words.strip()[:50]}')
print('\n'.join(bad) or f'The website: {len(used)} texts in {len(codes)} languages')
sys.exit(1 if bad else 0)
