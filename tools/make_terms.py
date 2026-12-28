"""Builds the terms and the privacy statement from tools/terms/*.txt. Run it from the repository's main folder.
"# terms" and "# privacy" start the two texts, "## " starts a part. A language without its own file shows English."""
import json, pathlib, sys
quote = lambda s: json.dumps(s, ensure_ascii=False).replace('$', r'\$')
bad, shape = [], None
out = ['// Made by tools/make_terms.py. Change tools/terms instead.',
       'const termsWords = <String, (List<(String, String)>, List<(String, String)>)>{']
for f in sorted(pathlib.Path('tools/terms').glob('*.txt'), key=lambda f: (f.stem != 'en', f.stem)):
    texts = []
    for line in f.read_text().splitlines():
        line = line.strip()
        if line.startswith('## '):
            texts[-1].append([line[3:], []])
        elif line.startswith('# '):
            texts.append([])
        elif line:
            texts[-1][-1][1].append(line)
    sizes = [len(t) for t in texts]
    shape = shape or sizes
    if sizes != shape or any(not b for t in texts for _, b in t):
        bad.append(f'{f.stem} does not have the same parts as English')
    out.append(f"  '{f.stem}': (")
    for t in texts:
        out.append('    [')
        out += [f'      ({quote(h)}, {quote(chr(10).join(b))}),' for h, b in t]
        out.append('    ],')
    out.append('  ),')
pathlib.Path('app/lib/terms_words.dart').write_text('\n'.join(out + ['};']) + '\n')
print('\n'.join(bad) or 'terms: ' + str(shape))
sys.exit(1 if bad else 0)
