#!/usr/bin/env python3
"""Turns the result of an app check into records/test_runs/app.json: the result of every single test, tied to the exact code that was tested.
Use: record_app_run.py RESULT_FILES FOLDER_WITH_THAT_CODE REVISION RUN DATE
RESULT_FILES are the results of one run on the same code, with commas between them: Linux, Mac, and the real voice.
A log of one test file alone does not name that file. Write it in front then: app/test/voice_test.dart=LOG
RESULT_FILE is what `flutter test --file-reporter json:FILE` writes (the app check keeps it since Dec 31, 2026), or the log of `--reporter expanded`.
A test only gets a result that the file proves for that one test. Everything else is "unclear", and that is no proof."""
import json, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from check_proof import APP, fingerprint

LINE = re.compile(r'(?:^|\s)\d\d:\d\d \+(\d+)(?: ~(\d+))?(?: -(\d+))?: (.*)$')
WORST = ('failed', 'unclear', 'skipped', 'passed')


def note(results, name, state):
    """The same name can be there more than once. The worst result counts."""
    results[name] = min(state, results.get(name, 'passed'), key=WORST.index)


def short(path):
    m = re.search(r'(?:^|/)(app/test/\S+?\.dart|test/\S+?\.dart)$', path)
    return None if not m else m[1] if m[1].startswith('app/') else 'app/' + m[1]


def read_json(text):
    """The machine's own list: each test has a number, a start and an end."""
    files, tests, results, total, whole = {}, {}, {}, dict(passed=0, skipped=0, failed=0, unclear=0), 0
    begun = 0
    for line in text.splitlines():
        if not line.startswith('{'):
            continue
        e = json.loads(line)
        if e['type'] == 'start':
            begun += 1
            files, tests = {}, {}
        elif e['type'] == 'suite':
            files[e['suite']['id']] = short(e['suite']['path'])
        elif e['type'] == 'testStart':
            t = e['test']
            tests[t['id']] = f"{files.get(t['suiteID'])}: {t['name']}"
        elif e['type'] == 'testDone':
            name = tests.pop(e['testID'])
            if e.get('hidden') and e['result'] == 'success':
                continue
            state = 'skipped' if e.get('skipped') else 'passed' if e['result'] == 'success' else 'failed'
            total[state] += 1
            note(results, name, state)
        elif e['type'] == 'done':
            whole += 1
            for name in tests.values():
                total['unclear'] += 1
                note(results, name, 'unclear')
            tests = {}
    if not begun or begun != whole:
        sys.exit('This result is not whole. Nothing was written.')
    return results, total


def read_log(text):
    """The log for people. It names the first test that runs, and only that one, with the numbers so far.
    So a test has passed for certain when the name changes and the number of passed ones went up by exactly one, and nothing else did.
    The same name again with a higher number means that another test, without a name in the log, has ended."""
    results, total = {}, dict(passed=0, skipped=0, failed=0, unclear=0)
    last, before, whole, begun, marked = None, (0, 0, 0), 0, 0, 0
    for raw in text.splitlines():
        m = LINE.search(raw)
        if not m:
            continue
        now, words = tuple(int(x or 0) for x in m.groups()[:3]), m[4]
        if not begun or any(a < b for a, b in zip(now, before)):
            if last:
                note(results, last, 'unclear')
            last, before, begun = None, (0, 0, 0), begun + 1
        words = re.sub(r'^\S*/(app/test/\S+?\.dart): ', r'\1: ', words)
        step = tuple(a - b for a, b in zip(now, before))
        for k, n in zip(('passed', 'skipped', 'failed'), step):
            total[k] += n
        before = now
        if words.endswith('[E]'):
            name = re.sub(r'^loading \S*/(app/test/\S+?\.dart)', r'\1: (loading)', words[:-3].strip())
            note(results, name, 'failed')
            marked += 1
            if last == name:
                last = None
            continue
        if last and words != last:
            note(results, last, {(1, 0, 0): 'passed', (0, 1, 0): 'skipped'}.get(step, 'unclear'))
        last = words if words.startswith('app/test/') else None
        whole += words.startswith(('All tests passed', 'Some tests failed'))
    if last:
        note(results, last, 'unclear')
    if not begun or begun != whole or total['failed'] != marked:
        sys.exit('This log is not whole, or a failed test has no name in it. Nothing was written.')
    total['unclear'] = sum(v == 'unclear' for v in results.values())
    return results, total


def read(text, alone=''):
    if alone:
        text = re.sub(r'(?m)^(.*?\d\d:\d\d \+\d+(?: ~\d+)?(?: -\d+)?: )(?!loading |All tests passed|Some tests failed|\(|\S*/?app/test/)', lambda m: f'{m[1]}{alone}: ', text)
    return read_json(text) if text.lstrip().startswith('{') else read_log(text)


def together(parts):
    """Several results of the same code. A test that failed anywhere has failed. One that passed somewhere has passed, when it was only skipped
    or had no name in the others: the log on Linux does not name every test, and some need a part that only one computer has."""
    order = ('unclear', 'skipped', 'passed', 'failed')
    results = {}
    for part in parts:
        for name, state in part.items():
            results[name] = max(state, results.get(name, 'unclear'), key=order.index)
    return results


if __name__ == '__main__':
    logs, code, revision, run, date = sys.argv[1:]
    results = together(read(pathlib.Path(log.split('=')[-1]).read_text(errors='replace'), log.rpartition('=')[0])[0] for log in logs.split(','))
    total = {k: list(results.values()).count(k) for k in ('passed', 'skipped', 'failed', 'unclear')}
    out = pathlib.Path(__file__).resolve().parent.parent / 'records/test_runs/app.json'
    out.write_text(json.dumps({'revision': revision, 'run': run, 'date': date, 'machine': 'GitHub, Linux and Mac', 'fingerprint': fingerprint(pathlib.Path(code), APP), 'total': total, 'results': results}, indent=1, ensure_ascii=False) + '\n')
    print(total, 'with a name:', {k: list(results.values()).count(k) for k in WORST})
