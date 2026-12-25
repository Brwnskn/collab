"""Adds the app's words from tools/words.txt to its language files. Run it from the repository's main folder."""
import json, re, pathlib
folder = pathlib.Path('app/lib/l10n')
files = {l: json.loads((folder / f'app_{l}.arb').read_text()) for l in ('en', 'de')}
for line in pathlib.Path('tools/words.txt').read_text().strip().splitlines():
    key, en, de = line.split('|')
    names = re.findall(r'\{(\w+)\}', en)
    assert set(names) == set(re.findall(r'\{(\w+)\}', de)), key
    files['en'][key], files['de'][key] = en.replace('\\n', '\n'), de.replace('\\n', '\n')
    if names:
        files['en']['@' + key] = {'placeholders': {n: {'type': 'String'} for n in dict.fromkeys(names)}}
for l, words in files.items():
    (folder / f'app_{l}.arb').write_text(json.dumps(words, ensure_ascii=False, indent=2) + '\n')
