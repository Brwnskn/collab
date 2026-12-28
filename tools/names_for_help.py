"""Prints the short button names the Help mentions, in English and in one language: python3 tools/names_for_help.py XX"""
import json
import pathlib
import sys

words = pathlib.Path(__file__).parent.parent / 'app/lib/l10n'
en = json.loads((words / 'app_en.arb').read_text())
own = json.loads((words / f'app_{sys.argv[1]}.arb').read_text())
help_text = (pathlib.Path(__file__).parent / 'help/en.txt').read_text() + (pathlib.Path(__file__).parent / 'help/tips.en.txt').read_text() + (pathlib.Path(__file__).parent / 'terms/en.txt').read_text()
for key, value in en.items():
    if key[0] != '@' and isinstance(value, str) and len(value) < 45 and value[:1].isupper() and value in help_text:
        print(f'{value} = {own[key]}')
