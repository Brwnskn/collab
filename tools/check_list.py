"""Carl's one list, checked against the code. Every build prints it first, so nothing can be left out without being seen.
A line counts as IN only when the code has it (tools/check_fixes.py) or an automatic test carries its number, written as LIST-23.
Nobody can tick a line by hand here. With --all it fails while anything is missing. IN means the code is there, not that Carl has seen it work."""
import csv, pathlib, re, sys
sys.argv, args = [sys.argv[0], '.', '.'], sys.argv[1:]
root = pathlib.Path(__file__).resolve().parent.parent
source = (root / 'tools/check_fixes.py').read_text().split('old, new = ')[0]
space = {}
exec(compile(source, 'check_fixes.py', 'exec'), space)
CODE = {name: f for name, f in space['CHECKS']}
# Lines whose code was written before this list was tied to the tests.
KNOWN = {
    1: ['Three sections on a tablet held sideways', 'The yellow test bar is gone'], 2: ['Google no longer listens on Android', 'The app has its own ear and voice'],
    3: ['Talk has its own button'], 5: ['The app has its own ear and voice'], 6: ['Search rule for every AI with a key', 'Free AIs that can search'],
    7: ['When one AI fails, the others still answer'], 8: ['A pull-out list of AIs'], 9: ['Add any AI'], 11: ['"I already have an account" works'],
    12: ['The Round Table shows on tablets'], 13: ['No practice answers in a finished app', 'The pretend ad is gone'],
    57: ['No Lead AI: no label and no button', 'Each AI answers you'], 58: ['A button to question one AI', 'A button to accept the answer that counts'],
    59: ['Every AI shows its sources, or says it has none'], 60: ['No tester code in any build'], 61: ['Free for everyone until you start selling'],
    62: ['A message about the price on the day you start selling'], 38: ['Every build uses the same parts'],
}
tests = ''.join(p.read_text(errors='ignore') for d in ('app/test', 'app/integration_test', 'server/test', 'calls/test') for p in (root / d).rglob('*') if p.suffix in ('.dart', '.js'))
tagged = {int(n) for n in re.findall(r'LIST-(\d+)\b', tests)}
missing, waiting, complete = [], [], []
rows = []
for r in csv.DictReader(open(root / 'records/TODO.csv')):
    no = int(r['no'])
    here = no in tagged or (no in KNOWN and all(CODE[k](root) for k in KNOWN[no]))
    print(f"{'IN     ' if here else 'NOT IN ' if r['group'].startswith('Not built') else 'LOOK   '} {no:3}  {r['what']}")
    rows.append((no, r['what'], here, r['carl_saw_it'].strip()))
    if here:
        complete.append(no)
    else:
        (missing if r['group'].startswith('Not built') else waiting).append(no)
if '--write' in args:
    # Two lists for Carl, always written from the check above and never by hand.
    note = 'Written by tools/check_list.py from the code itself. Do not change it by hand.\n\n'
    left = [x for x in rows if not x[2]]
    done = [x for x in rows if x[2]]
    (root / 'records/TO_COMPLETE.md').write_text(f'# To complete: {len(left)}\n' + note + ''.join(f'- [ ] {no}. {what}{" (needs Carl, somebody else or a device)" if no in waiting else ""}\n' for no, what, _, _ in left))
    (root / 'records/COMPLETED.md').write_text(f'# Completed: {len(done)}\n' + note + 'Completed means that the code has it and the check found it. Whether it works on your tablet stands beside it.\n\n'
        + ''.join(f'- [x] {no}. {what} ({"Carl saw it work: " + saw if saw else "not yet tried on the tablet"})\n' for no, what, _, saw in done))
counted = len(complete) + len(missing)
print(f'\n{100 * len(complete) // counted if counted else 0}% IN: {len(complete)} of {counted}.')
print(f'{len(missing)} NOT IN. {len(waiting)} more need Carl, somebody else or a check on a device.')
sys.exit(1 if missing and '--all' in args else 0)
