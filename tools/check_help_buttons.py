"""Help has to name the buttons as the app names them, in every language. If a button gets another name and Help is not changed, this fails.
It compares names only. Whether an instruction is still right has to be read by a person."""
import json, pathlib, sys
KEYS = ['chooseAis', 'anyAi', 'testAndSave', 'free', 'sharedPlan', 'hearAll', 'combine', 'checkClaims', 'recentChats', 'talkEnd', 'copy', 'askAgain', 'listen', 'send',
        'textSize', 'defaultFont', 'vocabulary', 'readAloud', 'speechSpeed', 'doneSound', 'languageBlock', 'webDefault', 'shortcuts', 'legalNotice', 'pin', 'toNewest', 'devTools', 'canSearch', 'memory', 'saveText', 'mute', 'finances', 'signOutAll', 'payRestore', 'attachments', 'more', 'gallery', 'sources', 'checkAgain', 'projectZip', 'projectPick', 'projectSave', 'projectChanges', 'autoSeatLabel']
bad = []
for arb in sorted(pathlib.Path('app/lib/l10n').glob('app_*.arb')):
    code = arb.stem[4:]
    words, text = json.loads(arb.read_text()), pathlib.Path(f'tools/help/{code}.txt').read_text().lower()
    bad += [f'{code}: Help does not name "{words[k]}" ({k})' for k in KEYS if words[k].split(' (')[0].rstrip('.:。').lower() not in text]
print('\n'.join(bad) or 'Help names the buttons as the app does, in every language.')
sys.exit(1 if bad else 0)
