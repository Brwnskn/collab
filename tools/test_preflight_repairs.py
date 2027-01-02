"""Deterministic engineering regressions. No GitHub, Flutter, provider or payment calls."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent


class LanguageCheckerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for rel in ('app/lib/l10n', 'tools/languages', 'tools/help', 'tools/terms'):
            shutil.copytree(ROOT / rel, self.root / rel)
        for rel in ('app/lib/languages.dart', 'tools/check_languages.py',
                    'tools/same_as_english.json', 'records/LANGUAGE_COMPLETION.csv'):
            target = self.root / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / rel, target)
        self.greek = self.root / 'app/lib/l10n/app_el.arb'

    def check(self, expected):
        result = subprocess.run(
            [sys.executable, str(self.root / 'tools/check_languages.py')],
            cwd=self.temp.name, text=True, capture_output=True)
        self.assertEqual(result.returncode, expected, result.stdout + result.stderr)

    def change(self, mutate):
        words = json.loads(self.greek.read_text())
        mutate(words)
        self.greek.write_text(json.dumps(words, ensure_ascii=False))

    def test_original_catalog(self):
        self.check(0)

    def test_missing_key(self):
        self.change(lambda words: words.pop('testCopy'))
        self.check(1)

    def test_malformed_brace(self):
        self.change(lambda words: words.update(testCopy=words['testCopy'] + ' {'))
        self.check(1)

    def test_wrong_placeholder(self):
        self.change(lambda words: words.update(
            practiceCode=re.sub(r'\{\w+\}', '{wrongPlaceholder}', words['practiceCode'], count=1)))
        self.check(1)

    def test_duplicated_placeholder(self):
        def duplicate(words):
            match = re.search(r'\{\w+\}', words['practiceCode'])
            words['practiceCode'] += ' ' + match.group(0)
        self.change(duplicate)
        self.check(1)


@unittest.skipUnless(os.name == 'posix', 'POSIX process-control tests')
class ServerCleanupTests(unittest.TestCase):
    def simulate(self, flutter_status, expected):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bin_dir = root / 'bin'
            bin_dir.mkdir()
            pid_file = root / 'pid'
            stubs = {
                'node': '#!/bin/bash\necho $$ > "$PID_FILE"\necho "CollabRater test site: http://localhost:8787"\nexec sleep 300\n',
                'curl': '#!/bin/bash\ntest -s "$PID_FILE" && kill -0 "$(cat "$PID_FILE")" 2>/dev/null\n',
                'flutter': '#!/bin/bash\nexit "$TEST_EXIT"\n',
            }
            for name, source in stubs.items():
                p = bin_dir / name
                p.write_text(source)
                p.chmod(0o755)
            env = dict(os.environ, PATH=str(bin_dir) + os.pathsep + os.environ['PATH'],
                       PID_FILE=str(pid_file), RUNNER_TEMP=str(root), TEST_EXIT=str(flutter_status))
            proc = subprocess.run(['bash', str(ROOT / 'tools/check_live_server.sh')],
                                  env=env, text=True, capture_output=True, timeout=15)
            self.assertEqual(proc.returncode, expected, proc.stdout + proc.stderr)
            pid = int(pid_file.read_text())
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                return
            os.kill(pid, 9)
            self.fail('server process survived cleanup')

    def test_success_cleans_up_server(self):
        self.simulate(0, 0)

    def test_failure_cleans_up_server(self):
        self.simulate(7, 7)



class PubspecTests(unittest.TestCase):
    def test_the_list_of_fonts_is_last(self):
        """make_android.sh and open_fonts.py add fonts to the end of the file, so nothing else may stand after that list."""
        lines = [l for l in (ROOT / 'app/pubspec.yaml').read_text().splitlines() if l.strip() and not l.lstrip().startswith('#')]
        top = [l for l in lines if not l.startswith(' ')]
        second = [l for l in lines if re.match(r'  \S', l)]
        self.assertEqual(top[-1], 'flutter:')
        self.assertEqual(second[-1], '  fonts:')


if __name__ == '__main__':
    unittest.main(verbosity=2)
