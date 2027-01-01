"""Measures every required language in the same way and writes records/LANGUAGE_COMPLETION.csv.
Run it from the repository's main folder. With --release it fails until every language is complete.
Without it, it fails on missing keys, malformed messages, or incomplete written translations.
The current catalog uses only simple {name} messages; complex ICU messages require a parser upgrade.
Flutter gen-l10n remains the authoritative build-time validator.
It counts what is written. It cannot tell whether a translation is good: a fluent reader has to."""
import csv, json, pathlib, re, sys

NAMES = dict(ar='Arabic', bn='Bengali', bg='Bulgarian', zh='Chinese (Simplified)', zh_Hant='Chinese (Traditional)', hr='Croatian',
             cs='Czech', da='Danish', nl='Dutch', en='English', et='Estonian', fi='Finnish', fr='French', de='German', el='Greek',
             hi='Hindi', hu='Hungarian', ga='Irish', it='Italian', ja='Japanese', lv='Latvian', lt='Lithuanian', mt='Maltese',
             pl='Polish', pt='Portuguese', ro='Romanian', ru='Russian', sk='Slovak', sl='Slovenian', es='Spanish', sv='Swedish',
             tr='Turkish', uk='Ukrainian')
ROOT = pathlib.Path(__file__).resolve().parent.parent
app, tools, out = ROOT / 'app/lib', ROOT / 'tools', ROOT / 'records/LANGUAGE_COMPLETION.csv'

# Strict subset of ICU used by all currently shipped ARB messages.
# Reject unrecognized braces rather than silently accepting broken/unsupported ICU.
_PLACEHOLDER_RE = re.compile(r'\{([A-Za-z_][A-Za-z0-9_]*)\}')

def marks(message: str) -> list[str]:
    if not isinstance(message, str):
        raise ValueError('message must be a string')
    names = _PLACEHOLDER_RE.findall(message)
    remainder = _PLACEHOLDER_RE.sub('', message)
    if '{' in remainder or '}' in remainder:
        raise ValueError('malformed or unsupported ICU syntax')
    return sorted(names)

def mismatched(reference, translated):
    try:
        return marks(reference) != marks(translated)
    except ValueError:
        return True
arb = lambda g: {k: v for k, v in json.loads((app / f'l10n/app_{g}.arb').read_text()).items() if k[0] != '@'} if (app / f'l10n/app_{g}.arb').exists() else {}
en = arb('en')
allowed = json.loads((tools / 'same_as_english.json').read_text())
source = lambda g: dict(l.split('|', 1) for l in (tools / f'languages/{g}.txt').read_text().splitlines() if '|' in l) if (tools / f'languages/{g}.txt').exists() else {}
order = (tools / 'languages/order.txt').read_text().split()
picker = (app / 'languages.dart').read_text().split('};')[0]


def topics(path):
    """How many topics have words under them, without the notes about pictures."""
    if not path.exists():
        return 0
    found, has = 0, True
    for line in path.read_text().splitlines():
        if line.startswith('## '):
            has = False
        elif line.strip() and line[0] not in '#!' and not has:
            found, has = found + 1, True
    return found


tips = lambda g: len({l for l in (tools / f'help/tips.{g}.txt').read_text().splitlines() if l.strip()}) if (tools / f'help/tips.{g}.txt').exists() else 0
want = dict(help=topics(tools / 'help/en.txt'), tips=tips('en'), terms=topics(tools / 'terms/en.txt'), emails=8)
before = {r['locale']: r for r in csv.DictReader(out.open())} if out.exists() else {}
review = {g: before.get(g, {}).get('fluent_review', 'NOT DONE') for g in NAMES}
rows, lost, unfinished = [], [], []
for g, name in NAMES.items():
    words, own = arb(g), source(g)
    same = [k for k in en if g != 'en' and words.get(k) == en[k]]
    # A phrase copied from English counts as untranslated unless its own language file says it on purpose.
    written = lambda k: g == 'de' or (k in order and own.get(str(order.index(k) + 1), '').strip())
    excused = [k for k in same if k in allowed.get(g, []) + allowed['*'] and written(k)]
    missing = [k for k in en if k not in words or not isinstance(words[k], str) or not words[k].strip()] + [k for k in same if k not in excused]
    broken = [k for k in en if k in words and mismatched(en[k], words[k])]
    emails = 8 if g in ('en', 'de') else sum(bool(own.get(str(n), '').strip()) for n in range(1001, 1009))
    have = dict(help=topics(tools / f'help/{g}.txt'), tips=tips(g), terms=topics(tools / f'terms/{g}.txt'), emails=emails)
    done = len(en) - len(missing)
    total, got = len(en) + sum(want.values()), done + sum(min(have[k], want[k]) for k in want)
    row = dict(language=name, locale=g, app_phrases_required=len(en), app_phrases_done=done, app_phrases_left=len(missing),
               same_as_english=len(same), approved_same_as_english=len(excused), broken_placeholders=len(broken),
               **{f'{k}_missing': want[k] - have[k] for k in want}, in_language_list='yes' if f"'{g}':" in picker else 'NO',
               written_percent=f'{100 * got / total:.1f}', fluent_review=review[g],
               verified='yes' if got == total and not broken and review[g] == 'DONE' else 'NO')
    rows.append(row)
    if got < total or broken or row['in_language_list'] == 'NO':
        unfinished.append(name)
    old = before.get(g)
    if old and int(old['app_phrases_required']) == len(en) and float(old['written_percent']) > float(row['written_percent']) or broken:
        lost.append(name)
out.parent.mkdir(exist_ok=True)
with out.open('w', newline='') as f:
    table = csv.DictWriter(f, rows[0], lineterminator='\n')
    table.writeheader()
    table.writerows(rows)
for r in rows:
    print(f"{r['language']:22} app {r['app_phrases_done']}/{len(en)}  help -{r['help_missing']}  tips -{r['tips_missing']}  terms -{r['terms_missing']}  emails -{r['emails_missing']}  {r['written_percent']}%")
print(f"\nWritten in full: {len(rows) - len(unfinished)} of {len(rows)}. Checked by a fluent reader: {sum(v == 'DONE' for v in review.values())} of {len(rows)}.")
if lost:
    print('Lost or damaged:', ', '.join(lost), file=sys.stderr)
if unfinished:
    print('Incomplete or invalid:', ', '.join(unfinished), file=sys.stderr)
sys.exit(1 if lost or unfinished or ('--release' in sys.argv and any(r['verified'] == 'NO' for r in rows)) else 0)
