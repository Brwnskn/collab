#!/usr/bin/env python3
"""Makes the small files in tools/world that help the second ear. Needs numpy, onnx and OpenCC's word lists; only run it when the ear changes.
letters-normal.bin  how likely the ear finds each sign by itself, as Meta made it.
letters-hindi.bin   the same for Hindi: every sign that Hindi does not use is switched off. Otherwise the ear writes Hindi in Urdu letters.
traditional.txt     Chinese words in both ways of writing, because the ear only writes the simplified one. From OpenCC, Apache License 2.0.
Use: python3 tools/make_world.py model.int8.onnx tokens.txt opencc/dictionary"""
import pathlib, sys
import numpy as np, onnx
model, tokens, words = map(pathlib.Path, sys.argv[1:4])
to = pathlib.Path(__file__).resolve().parent / 'world'
QUIET = 4  # How much less often it may say "nothing here" or "a space". Tried from 2 to 7 with 28 sentences; 4 was best.
bias = next(i for i in onnx.load(model).graph.initializer if i.name == 'model.final_proj.bias')
normal = onnx.numpy_helper.to_array(bias).astype('<f4')
data = model.read_bytes()
assert data.count(normal.tobytes()) == 1
print('the letters start at', data.find(normal.tobytes()), 'and there are', len(normal))
hindi = normal.copy()
for line in tokens.read_text(encoding='utf-8').split('\n'):
    if ' ' not in line: continue
    sign, n = line.rsplit(' ', 1); n = int(n)
    if n == 0 or (n > 3 and not sign.strip()): hindi[n] -= QUIET
    elif n > 3 and not (sign in "'-’" or sign.isdigit() or all(0x900 <= ord(c) < 0x980 for c in sign)): hindi[n] = -1e4
(to / 'letters-normal.bin').write_bytes(normal.tobytes())
(to / 'letters-hindi.bin').write_bytes(hindi.tobytes())
read = lambda f: dict((a, b.split(' ')[0]) for a, b in (l.split('\t') for l in (words / f).read_text(encoding='utf-8').splitlines() if '\t' in l))
one, many = read('STCharacters.txt'), read('STPhrases.txt')
plain = lambda s: ''.join(one.get(c, c) for c in s)
pairs = {a: b for a, b in one.items() if a != b}
# Only the words that are not simply their signs one by one. A word that is says so too when it holds back a shorter one.
pairs |= {a: b for a, b in many.items() if plain(a) != b}
held = [a for a in many if a not in pairs and any(a[i:j] in pairs for i in range(len(a)) for j in range(i + 2, len(a) + 1))]
pairs |= {a: many[a] for a in held}
(to / 'traditional.txt').write_text('\n'.join(f'{a}\t{b}' for a, b in sorted(pairs.items())) + '\n', encoding='utf-8')
print(len(pairs), 'Chinese words,', (to / 'traditional.txt').stat().st_size, 'bytes')
