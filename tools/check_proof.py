#!/usr/bin/env python3
"""The proof for every failure on the list. Reads records/failure_proof.txt and writes records/FAILURE_PROOF.md with --write.

A test that is named is only an address, never a proof. What counts is its RESULT:
- The server tests and the checks in tools/ are run here, now, on the files that are here.
- The app's tests need Flutter. Their results come from the log of the last run on GitHub (records/test_runs/app.json, made by record_app_run.py).
  That file holds a fingerprint of the code that was tested. When the app has changed since, the result counts as OLDER and proves nothing about today.
It fails when a failure has no entry, a file or a test is not there, or a named test failed or could not be run here.
With --all it also fails as long as anything is not proven for exactly these files."""
import datetime, hashlib, json, os, pathlib, re, subprocess, sys, xml.etree.ElementTree as ET
root = pathlib.Path(__file__).resolve().parent.parent
# Everything that a test run is made of: the whole folders, with the native parts, the settings and the versions of all parts, and how the run is started.
APP, SERVER = ('app', 'calls', 'tools/get_voice.sh', '.github/workflows/app-checks.yml'), ('server', '.github/workflows/server-tests.yml')
# Only what a build or a test makes fresh is left out. These are the names in .gitignore, so they are never part of the code.
FRESH_FOLDERS = {'node_modules', '__pycache__', '.dart_tool', 'build', '.wrangler', '.idea', 'voice-packs'}
FRESH_FILES = re.compile(r'^app/(windows|android)/|^app/assets/voice/(?!README\.txt$)|/app_localizations[^/]*\.dart$|/\.flutter-plugins[^/]*$|\.iml$|/\.metadata$|\.db$|/\.dev\.vars$|/\.env$')
CASE = re.compile(r"^\s*(?:test|testWidgets)\(\s*(?:'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\"|`([^`]*)`)", re.M)
CHECKS = ('check_languages', 'check_help_buttons', 'check_list', 'test_preflight_repairs', 'test_no_ads')
SAYS = {'now': 'PASSED now, on exactly these files', 'failed': 'FAILED', 'skipped': 'SKIPPED in the last run, so it proves nothing', 'none': 'NOT RUN YET', 'unclear': 'UNCLEAR: the log does not show how it ended, so it proves nothing', 'here': 'COULD NOT BE RUN HERE'}


def fingerprint(base, places):
    """One number for the whole content of these places. It changes with a single letter, and when a file comes or goes."""
    h = hashlib.sha256()
    for place in places:
        p = base / place
        if not p.exists():
            raise SystemExit(f'{place} is missing, so nobody can say which code this is.')
        for f in sorted([p] if p.is_file() else [x for x in p.rglob('*') if x.is_file()]):
            name = str(f.relative_to(base))
            if FRESH_FOLDERS & set(f.relative_to(base).parts[:-1]) or FRESH_FILES.search('/' + name if '/' not in name else name):
                continue
            h.update(name.encode() + b'\0' + hashlib.sha256(f.read_bytes()).digest())
    return h.hexdigest()[:16]


def pattern(name):
    """What the log shows for a name in the code: $size and ${size.width} stand for anything."""
    return ''.join('.+?' if re.fullmatch(r'\$\{[^}]*\}|\$\w+', part) else re.escape(re.sub(r"\\(.)", r'\1', part)) for part in re.split(r'(\$\{[^}]*\}|\$\w+)', name))


def run_server():
    """Every server test with its result: passed, failed or skipped. None when they can't be run here."""
    try:
        r = subprocess.run(['node', '--test', '--test-reporter=junit'], cwd=root / 'server', capture_output=True, text=True, timeout=600, env={k: v for k, v in os.environ.items() if k != 'NODE_TEST_CONTEXT'})
        cases = ET.fromstring(r.stdout).iter('testcase')
    except (OSError, ET.ParseError, subprocess.TimeoutExpired):
        return None
    out = {}
    for c in cases:
        state = 'failed' if c.find('failure') is not None or c.find('error') is not None else 'skipped' if c.find('skipped') is not None else 'passed'
        # The same name twice: the worse one counts.
        out[c.get('name')] = state if out.get(c.get('name'), 'passed') == 'passed' else out[c.get('name')]
    return out or None


def run_check(name):
    return subprocess.run([sys.executable, str(root / f'tools/{name}.py')], cwd=root, capture_output=True).returncode == 0


def main():
    server = run_server()
    app = json.loads((root / 'records/test_runs/app.json').read_text())
    same = app['fingerprint'] == fingerprint(root, APP)
    when = f'{app["machine"]}, {app["date"]}, run {app["run"]}, version {app["revision"]}'
    code = {str(p.relative_to(root)): p.read_text() for d, g in (('app/test', '*_test.dart'), ('server/test', '*.test.js')) for p in sorted((root / d).glob(g))}
    checks, wrong, broken, rows, counts = {}, [], [], [], dict(proven=0, older=0, open=0, without=0, unsolved=0)
    listed = list(dict.fromkeys(re.findall(r'^\| (F\d+) \|', (root / 'records/FAILURE_REGISTER.md').read_text(), re.M)))
    entries = {}
    for line in (root / 'records/failure_proof.txt').read_text().splitlines():
        parts = line.split('|')
        if len(parts) != 6:
            wrong.append(f'{parts[0]}: {len(parts)} parts in place of 6')
        elif parts[0] in entries:
            wrong.append(f'{parts[0]} is there twice')
        else:
            entries[parts[0]] = parts[1:]
    wrong += [f'{x} has no entry' for x in listed if x not in entries] + [f'{x} is not on the list of failures' for x in entries if x not in listed]
    for no in sorted(entries, key=lambda x: int(x[1:])):
        see, cause, files, proof, left = (x.strip() for x in entries[no])
        wrong += [f'{no}: {f.strip()} is not there' for f in files.split(',') if f.strip() and not (root / f.strip()).exists()]
        said, states = [], []
        for t in filter(None, (x.strip() for x in proof.split(';'))):
            kind, name = t[0], t[2:].strip()
            if kind == 't':
                if name not in CHECKS:
                    wrong.append(f'{no}: no check called {name}')
                    continue
                if name not in checks:
                    checks[name] = run_check(name)
                state, shown = 'now' if checks[name] else 'failed', f'`tools/{name}.py`'
            elif name == '*':
                state = 'here' if server is None else 'now' if all(v == 'passed' for v in server.values()) else 'failed'
                shown = f'All {len(server or {})} server tests'
            else:
                folder = 'app/test' if kind == 'a' else 'server/test'
                full = next(((f, n) for f, text in code.items() if f.startswith(folder) for n in (a or b or c for a, b, c in CASE.findall(text)) if n.startswith(name)), None)
                if not full:
                    wrong.append(f'{no}: no test called "{name}"')
                    continue
                shown = f'“{full[1]}” in `{full[0]}`'
                if kind == 's':
                    # Results have the real name, so a test that was named but did not run is seen.
                    state = 'here' if server is None else {'passed': 'now', 'failed': 'failed', 'skipped': 'skipped', None: 'none'}[server.get(re.sub(r"\\(.)", r'\1', full[1]))]
                else:
                    fits = re.compile(re.escape(full[0]) + r': (?:.* )?' + pattern(full[1]) + r'$')
                    got = {v for k, v in app['results'].items() if fits.match(k)}
                    state = 'none' if not got else 'failed' if 'failed' in got else 'unclear' if 'unclear' in got else 'skipped' if 'skipped' in got else 'now' if same else 'older'
            states.append(state)
            said.append(f'{shown}: ' + (SAYS[state] if state in SAYS and not (kind == 'a' and state == 'now') else f'passed on {when}' + ('' if same else '. OLDER: the app has changed since, so it has to run again')))
            if state in ('failed', 'here'):
                broken.append(f'{no}: {shown}: {SAYS[state]}')
        # What is marked OPEN is not solved, whatever its tests say.
        verdict = 'unsolved' if left.startswith('OPEN') else 'without' if not states else 'proven' if set(states) == {'now'} else 'older' if set(states) <= {'now', 'older'} else 'open'
        counts[verdict] += 1
        rows.append((no, see, 'Not known. ' + cause[1:].strip() if cause.startswith('?') else cause, files, said, left, verdict))
    n = len(rows)
    summary = f"""{n} failures:
- {counts['proven']} PROVEN for exactly these files: every test named passed now.
- {counts['older']} PROVEN FOR AN OLDER VERSION only: every test named passed, but the app was changed after that.
- {counts['open']} NOT PROVEN: at least one test named has not run, was skipped or failed.
- {counts['without']} WITHOUT an automatic test.
- {counts['unsolved']} OPEN: not solved yet, whatever their tests say."""
    if '--write' in sys.argv:
        title = {'proven': 'PROVEN', 'older': 'PROVEN FOR AN OLDER VERSION', 'open': 'NOT PROVEN', 'without': 'NO AUTOMATIC TEST', 'unsolved': 'OPEN, NOT SOLVED'}
        out = f"""# The proof for every failure
Written by tools/check_proof.py from records/failure_proof.txt and from real test results. Do not change it by hand.

{summary}

Server tests: {'could not be run' if server is None else f'{sum(v == "passed" for v in server.values())} of {len(server)} passed'}, run by this program on {datetime.date.today():%b %d, %Y}, server files {fingerprint(root, SERVER)}.
App tests: {app['total']['passed']} passed, {app['total']['skipped']} skipped, {app['total']['failed']} failed. {sum(v == 'passed' for v in app['results'].values())} of the passed ones are named in the log, and only those count here. {when}, app files {app['fingerprint']}. The app files here are {fingerprint(root, APP)}{', the same.' if same else ', so the app has changed since.'}
A proof shows what a test looks at. "Still needed" is what no test can show. What each failure is, and its status, stands in FAILURE_REGISTER.md.
"""
        for no, see, cause, files, said, left, verdict in rows:
            out += f'\n## {no}: {title[verdict]}\n- **How to see it:** {see}\n- **Cause:** {cause}\n- **Files:** {files or "None."}\n- **Test results:**' + (''.join(f'\n  - {s}' for s in said) or ' none.') + f'\n- **Still needed:** {left or {"proven": "Nothing that is known.", "without": "Nothing that is known."}.get(verdict, "A new run of the app’s tests.")}\n'
        (root / 'records/FAILURE_PROOF.md').write_text(out)
    print('\n'.join(wrong + broken) or f'All {n} failures have an entry. Every file and test named is there, and nothing that ran here failed.')
    print(summary)
    return 1 if wrong or broken or ('--all' in sys.argv and counts['older'] + counts['open'] + counts['without'] + counts['unsolved']) else 0


if __name__ == '__main__':
    sys.exit(main())
