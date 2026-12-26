"""Makes the iPhone, iPad and Mac projects. Run it from the app folder, on a Mac. They are made fresh for every
build, so nothing in app/ios or app/macos is kept. STORE_BUILD=1 leaves out ".test" from the app's permanent name."""
import json, os, pathlib, plistlib, re, shutil, subprocess

own = pathlib.Path('platform/apple')
fonts = 'platform/android/fonts'
subprocess.run(['flutter', 'create', '--platforms=ios,macos', '--org', 'com.bsquared', '--project-name', 'collabrater', '.'], check=True)
shutil.copy(own / 'AppDelegate.swift', 'ios/Runner/AppDelegate.swift')
shutil.copy(own / 'MainFlutterWindow.swift', 'macos/Runner/MainFlutterWindow.swift')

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
languages = sorted(p.stem.removeprefix('app_') for p in pathlib.Path('lib/l10n').glob('app_*.arb'))


def change(file, **values):
    path = pathlib.Path(file)
    data = plistlib.loads(path.read_bytes())
    data.update(values)
    path.write_bytes(plistlib.dumps(data))


change('ios/Runner/Info.plist', CFBundleDisplayName='CollabRater', CFBundleLocalizations=languages)
change('macos/Runner/Info.plist', CFBundleDisplayName='CollabRater', CFBundleLocalizations=languages)
# The Mac app may reach the internet, and only the files the user picks.
for kind in ('DebugProfile', 'Release'):
    change(f'macos/Runner/{kind}.entitlements', **{
        'com.apple.security.network.client': True, 'com.apple.security.files.user-selected.read-write': True})

for system in ('ios', 'macos'):
    icons = pathlib.Path(system) / 'Runner/Assets.xcassets/AppIcon.appiconset'
    for image in json.loads((icons / 'Contents.json').read_text())['images']:
        size = round(float(image['size'].split('x')[0]) * int(image['scale'][0]))
        subprocess.run(['sips', '-z', str(size), str(size), str(own / 'icon.png'), '--out', str(icons / image['filename'])],
                       check=True, stdout=subprocess.DEVNULL)

# The same open fonts as the Android copy, so documents look alike and every language comes out right in a PDF.
lines = ['  fonts:']
for family, file in {'Arial': 'arial', 'Calibri': 'calibri', 'Georgia': 'georgia', 'Times New Roman': 'times',
                     'Verdana': 'verdana', 'Courier New': 'courier'}.items():
    lines += [f'    - family: {family}', '      fonts:', f'        - asset: {fonts}/{file}.ttf',
              f'        - {{asset: {fonts}/{file}-bold.ttf, weight: 700}}',
              f'        - {{asset: {fonts}/{file}-italic.ttf, style: italic}}',
              f'        - {{asset: {fonts}/{file}-bolditalic.ttf, weight: 700, style: italic}}']
spec = pathlib.Path('pubspec.yaml')
text = spec.read_text()
picture = '    - assets/opening.png'
assert picture in text
spec.write_text(text.replace(picture, f'{picture}\n    - {fonts}/LICENSES.txt').rstrip('\n') + '\n' + '\n'.join(lines) + '\n')
