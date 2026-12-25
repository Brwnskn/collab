"""Builds the help menu and the tips from tools/help/*.txt. Run it from the repository's main folder.
In a help file, "# " starts a section, "## " a topic and "! " describes a picture still to be drawn, which the app does not show.
A language without its own file shows the English help, and no tips."""
import json, pathlib, sys
folder = pathlib.Path('tools/help')
bad = []

def topics(file):
    sections = []
    for number, line in enumerate(file.read_text().splitlines(), 1):
        line = line.strip()
        if not line or line.startswith('! '):
            continue
        if line.startswith('# '):
            sections.append((line[2:], []))
        elif line.startswith('## '):
            sections[-1][1].append([line[3:], []])
        elif not sections or not sections[-1][1]:
            bad.append(f'{file.name} line {number} has no topic')
        else:
            sections[-1][1][-1][1].append(line)
    bad.extend(f'{file.name}: {t[0]} is empty' for _, ts in sections for t in ts if not t[1])
    return sections

quote = lambda s: json.dumps(s, ensure_ascii=False).replace('$', r'\$')
help_files = {f.stem: topics(f) for f in sorted(folder.glob('*.txt')) if not f.name.startswith('tips.')}
tips = {f.name.split('.')[1]: [t for t in f.read_text().splitlines() if t.strip()] for f in sorted(folder.glob('tips.*.txt'))}
shape = [len(ts) for _, ts in help_files['en']]
for lang, sections in help_files.items():
    if [len(ts) for _, ts in sections] != shape:
        bad.append(f'{lang} does not have the same topics as English')
for lang, lines in tips.items():
    if len(lines) != 100 or len(set(lines)) != 100:
        bad.append(f'{lang} has {len(set(lines))} different tips, not 100')
out = ['// Made by tools/make_help.py. Change tools/help instead.',
       'typedef Topic = ({String title, String text});',
       'typedef Section = ({String title, List<Topic> topics});', '',
       'const helpWords = <String, List<Section>>{']
for lang, sections in help_files.items():
    out.append(f"  '{lang}': [")
    for title, ts in sections:
        out.append(f'    (title: {quote(title)}, topics: [')
        out += [f'      (title: {quote(t)}, text: {quote(chr(10).join(body))}),' for t, body in ts]
        out.append('    ]),')
    out.append('  ],')
out += ['};', '', 'const tipWords = <String, List<String>>{']
for lang, lines in tips.items():
    out.append(f"  '{lang}': [")
    out += [f'    {quote(t)},' for t in lines]
    out.append('  ],')
out.append('};')
pathlib.Path('app/lib/help_words.dart').write_text('\n'.join(out) + '\n')
print('\n'.join(bad) or f'{sum(shape)} topics, {len(tips["en"])} tips')
sys.exit(1 if bad else 0)
