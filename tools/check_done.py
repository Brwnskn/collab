"""Guards Carl's to-do list, records/TODO.csv. It fails when
- a line that was ever on the list is gone, or says something else under the same number,
- Carl's box is filled in without proof beside it,
- Carl's box was filled in by Claude. Only a change Carl makes himself on GitHub counts."""
import csv, io, subprocess, sys
FILE = 'records/TODO.csv'
git = lambda *a: subprocess.run(['git', *a], capture_output=True, text=True, check=True).stdout
read = lambda text: {r['no']: r for r in csv.DictReader(io.StringIO(text))}
now = read(open(FILE).read())
bad = []
for commit in git('log', '--format=%H', '--', FILE).split():
    for no, row in read(git('show', f'{commit}:{FILE}')).items():
        if no not in now:
            bad.append(f'line {no} is gone: {row["what"]}')
        elif now[no]['what'] != row['what']:
            bad.append(f'line {no} was changed. It said: {row["what"]}')
who = {}
author = ''
for line in git('blame', '--line-porcelain', '--', FILE).split('\n'):
    if line.startswith('author '):
        author = line[7:]
    elif line.startswith('\t') and not line.startswith('\tno,'):
        who[line[1:].split(',', 1)[0]] = author
for no, row in now.items():
    if row['carl_saw_it'].strip():
        if not row['proof'].strip():
            bad.append(f'line {no} is ticked without proof')
        if who.get(no, '').lower() in ('claude', 'not committed yet', ''):
            bad.append(f'line {no} was ticked by {who.get(no)}, not by Carl')
done = sum(bool(r['carl_saw_it'].strip()) for r in now.values())
print(f'{done} of {len(now)} done.')
for b in sorted(set(bad)):
    print('NOT ALLOWED:', b)
sys.exit(1 if bad else 0)
