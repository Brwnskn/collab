"""Looks for every reported fix in the code of two versions: the copy that was installed, and the code of today.
Use: check_fixes.py OLD_FOLDER NEW_FOLDER. It finds code, it doesn't prove that it works on a device."""
import re, sys, json, subprocess
from pathlib import Path

def has(file, pattern):
    def f(root):
        p = root / file
        return p.exists() and re.search(pattern, p.read_text(errors='ignore'), re.S) is not None
    return f
def hasnt(folder, pattern):
    return lambda root: not any(re.search(pattern, p.read_text(errors='ignore')) for p in (root / folder).rglob('*') if p.is_file() and p.suffix in ('.kt', '.java', '.dart', '.xml'))
def count(file, pattern, least):
    return lambda root: (root / file).exists() and len(set(re.findall(pattern, (root / file).read_text()))) >= least

CHECKS = [
    ('Talk has its own button', has('app/lib/screen.dart', r"FilledButton\.icon\(key: const Key\('talk'\)")),
    ('Google no longer listens on Android', hasnt('app/platform/android', r'android\.speech\.SpeechRecognizer|SpeechRecognizer\.create|ACTION_RECOGNIZE_SPEECH')),
    ('The app has its own ear and voice', has('app/lib/voice.dart', r'class InsideVoice')),
    ('The build fetches the ear and the voice', has('codemagic.yaml', r'get_voice\.sh')),
    ('A second tap on the microphone keeps your words', has('app/lib/screen.dart', r'finishListening') ),
    ('No practice answers in a finished app', has('app/lib/main.dart', r'A finished app can.t give any')),
    ('Search rule for every AI with a key', has('app/lib/workspace.dart', r'_searchRule')),
    ('Free AIs that can search', has('app/lib/ai.dart', r'browser_search')),
    ('When one AI fails, the others still answer', has('app/lib/workspace.dart', r'helpers\.removeAt\(0\)|for \(final s in c\.inOrder\)')),
    ('A pull-out list of AIs', has('app/lib/ai.dart', r'fieldAis')),
    ('Add any AI', has('app/lib/ai.dart', r'class OwnAi')),
    ('A list for each region', has('app/lib/panels.dart', r"Key\('area-")),
    ('Added AIs can run bots', has('app/lib/team.dart', r'botAis')),
    ('The Round Table shows on tablets', has('app/lib/screen.dart', r'wide \? 440 : 640')),
    ('Three sections on a tablet held sideways', has('app/lib/screen.dart', r'>= 900')),
    ('The yellow test bar is gone', has('app/lib/screen.dart', r"key: 'testTools'")),
    ('The pretend ad is gone', lambda r: not re.search(r'adBox|_Ad\(|sampleAd|Key\(.ad.\)', (r / 'app/lib/screen.dart').read_text())),
    ('"I already have an account" works', has('app/lib/api.dart', r'so everyone gets a code')),
    ('Help names the buttons right, checked by a program', has('tools/check_help_buttons.py', r'.')),
    ('The app shows when it was made', has('app/lib/screen.dart', r"Key\('madeOn'\)")),
    ('A video call button in the menu', has('app/lib/screen.dart', r"t\.ownCall, 'call'\)")),
    ('A video call window with picture, sound and hang up', has('app/lib/media.dart', r"class OwnCallTool.*callMic.*callCamera.*callHangUp")),
    ('Permission for the camera on Android', has('app/platform/android/AndroidManifest.xml', r'permission\.CAMERA')),
    ('Permission for the camera on Apple', has('tools/make_apple.py', r'NSCameraUsageDescription')),
    ('The words of the call in all 33 languages', lambda r: sum('"callHangUp"' in p.read_text() for p in (r / 'app/lib/l10n').glob('app_*.arb')) == 33),
    ("The server's part of the call", has('server/src/calls.js', r'class Room')),
    ('No Lead AI: no label and no button', lambda r: not re.search(r't\.lead\b|t\.makeLead|setLead', ''.join((r / f'app/lib/{f}.dart').read_text() for f in ('screen', 'windows', 'panels', 'workspace')))),
    ('Each AI answers you', has('app/lib/workspace.dart', r'All AIs at this table are equal')),
    ('Every AI shows its sources, or says it has none', has('app/lib/screen.dart', r'm\.bare\) Text\(t\.noSource')),
    ('No tester code in any build', lambda r: 'TESTER_KEY=' not in (r / 'codemagic.yaml').read_text()),
    ('Free for everyone until you start selling', has('server/wrangler.toml', r'SELLING = "no"')),
    ('A message about the price on the day you start selling', has('app/lib/screen.dart', r"Key\('sellNews'\)")),
    ('A button to question one AI', has('app/lib/screen.dart', r"askBack-")),
    ('A button to accept the answer that counts', has('app/lib/screen.dart', r"accept-")),
    ('The same suggestion is asked only once', has('app/lib/workspace.dart', r'_fresh\(c, proposals\)')),
    ('Grok and MiniMax are understood when they refuse a key', has('app/lib/ai.dart', r'2049')),
    ('Every build uses the same parts', lambda r: (r / 'app/pubspec.lock').exists() and 'flutter: 3.50.4' in (r / 'codemagic.yaml').read_text() and not any('-b stable' in p.read_text() for p in (r / '.github/workflows').glob('*.yml'))),
    ('Only you can mark a line as done', has('tools/check_done.py', r'.')),
]
old, new = Path(sys.argv[1]), Path(sys.argv[2])
rows = [(name, f(old), f(new)) for name, f in CHECKS]
for name, a, b in rows: print(f"{'yes' if a else 'no ':3} -> {'yes' if b else 'NO '}  {name}")
json.dump(rows, open('/tmp/fixes.json', 'w'))
