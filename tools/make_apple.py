"""Makes the iPhone, iPad and Mac projects. Run it from the app folder, on a Mac. They are made fresh for every
build, so nothing in app/ios or app/macos is kept. STORE_BUILD=1 leaves out ".test" from the app's permanent name."""
import json, os, pathlib, plistlib, re, shutil, subprocess

import open_fonts

own = pathlib.Path('platform/apple')
subprocess.run(['flutter', 'create', '--platforms=ios,macos', '--org', 'com.bsquared', '--project-name', 'collabrater', '.'], check=True)
# Listening is the same on both, so it is written once and put behind each.
ear = (own / 'Ear.swift').read_text()
for name, place in (('AppDelegate.swift', 'ios/Runner'), ('MainFlutterWindow.swift', 'macos/Runner')):
    pathlib.Path(place, name).write_text('import AVFoundation\nimport Speech\n' + (own / name).read_text() + ear)

name = 'com.bsquared.collabrater' + ('' if os.environ.get('STORE_BUILD') else '.test')
for file in ('ios/Runner.xcodeproj/project.pbxproj', 'macos/Runner/Configs/AppInfo.xcconfig'):
    path = pathlib.Path(file)
    text, changed = re.subn(r'(PRODUCT_BUNDLE_IDENTIFIER = )com\.bsquared\.collabrater(?!\.RunnerTests)', r'\g<1>' + name, path.read_text())
    assert changed, file
    path.write_text(text)

# The name in the Mac's menu and on the app itself.
path = pathlib.Path('macos/Runner/Configs/AppInfo.xcconfig')
text, changed = re.subn(r'PRODUCT_NAME = \S+', 'PRODUCT_NAME = CollabRater', path.read_text())
assert changed == 1
path.write_text(text)

# Tells Apple's settings which languages the app speaks.
# Apple has its own names for the two kinds of Chinese.
APPLE = {'zh': 'zh-Hans', 'zh_Hant': 'zh-Hant'}
own_words = dict(line.split('|', 1) for line in pathlib.Path('../tools/web_words.txt').read_text().strip().splitlines())
languages = sorted(APPLE.get(c, c) for c in own_words)


def change(file, **values):
    path = pathlib.Path(file)
    data = plistlib.loads(path.read_bytes())
    data.update(values)
    path.write_bytes(plistlib.dumps(data))


# Apple shows these when the user first taps the microphone. Apple refuses an app that listens without them.
asks = {
    'NSMicrophoneUsageDescription': 'So you can speak to your AIs. CollabRater never keeps your voice.',
    'NSCameraUsageDescription': json.loads(pathlib.Path('lib/l10n/app_en.arb').read_text())['callAsk'],
    'NSSpeechRecognitionUsageDescription': 'Turns what you say into words for your AIs. CollabRater never keeps your voice.',
}
change('ios/Runner/Info.plist', CFBundleDisplayName='CollabRater', CFBundleLocalizations=languages, **asks)
change('macos/Runner/Info.plist', CFBundleDisplayName='CollabRater', CFBundleLocalizations=languages, **asks)
# The same questions in every language.
for code, line in own_words.items():
    microphone, speech = line.split('|')[:2]
    camera = json.loads(pathlib.Path(f'lib/l10n/app_{code}.arb').read_text(encoding='utf-8'))['callAsk']
    for system in ('ios', 'macos'):
        folder = pathlib.Path(system, 'Runner', APPLE.get(code, code) + '.lproj')
        folder.mkdir(exist_ok=True)
        (folder / 'InfoPlist.strings').write_text(''.join(f'{k} = {json.dumps(v, ensure_ascii=False)};\n' for k, v in (
            ('NSCameraUsageDescription', camera), ('NSMicrophoneUsageDescription', microphone), ('NSSpeechRecognitionUsageDescription', speech))), encoding='utf-8')
subprocess.run(['ruby', '../tools/apple_languages.rb', *languages], check=True)
# The Mac app may reach the internet, and only the files the user picks.
for kind in ('DebugProfile', 'Release'):
    change(f'macos/Runner/{kind}.entitlements', **{
        'com.apple.security.network.client': True, 'com.apple.security.device.audio-input': True, 'com.apple.security.device.camera': True, 'com.apple.security.files.user-selected.read-write': True})

for system in ('ios', 'macos'):
    icons = pathlib.Path(system) / 'Runner/Assets.xcassets/AppIcon.appiconset'
    for image in json.loads((icons / 'Contents.json').read_text())['images']:
        size = round(float(image['size'].split('x')[0]) * int(image['scale'][0]))
        subprocess.run(['sips', '-z', str(size), str(size), str(own / 'icon.png'), '--out', str(icons / image['filename'])],
                       check=True, stdout=subprocess.DEVNULL)

# The same open fonts as the Android copy, so documents look alike and every language comes out right in a PDF.
open_fonts.add()
