"""Adds the open look-alike fonts to pubspec.yaml, for systems that do not come with Arial and the others."""
import pathlib

fonts = 'platform/android/fonts'


def add():
    # pubspec.yaml ends with its own list of fonts, and these go on that list.
    lines = []
    for family, file in {'Arial': 'arial', 'Calibri': 'calibri', 'Georgia': 'georgia', 'Times New Roman': 'times',
                         'Verdana': 'verdana', 'Courier New': 'courier'}.items():
        lines += [f'    - family: {family}', '      fonts:', f'        - asset: {fonts}/{file}.ttf',
                  f'        - {{asset: {fonts}/{file}-bold.ttf, weight: 700}}',
                  f'        - {{asset: {fonts}/{file}-italic.ttf, style: italic}}',
                  f'        - {{asset: {fonts}/{file}-bolditalic.ttf, weight: 700, style: italic}}']
    spec = pathlib.Path('pubspec.yaml')
    text = spec.read_text()
    picture = '    - assets/opening.png'
    assert picture in text and '\n  fonts:\n' in text
    spec.write_text(text.replace(picture, f'{picture}\n    - {fonts}/LICENSES.txt').rstrip('\n') + '\n' + '\n'.join(lines) + '\n')
