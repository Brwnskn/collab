#!/usr/bin/env python3
"""Breaks things on purpose, in a copy, and looks whether tools/check_proof.py notices. The first case is the one ChatGPT found on Dec 31, 2026:
a server test that fails must never count as a proof, however well it is named."""
import json, pathlib, re, shutil, subprocess, sys, tempfile, unittest
root = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(root / 'tools'))
from check_proof import APP, SERVER, fingerprint
from record_app_run import read, together


def check(folder, *more):
    r = subprocess.run([sys.executable, 'tools/check_proof.py', *more], cwd=folder, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


class ProofTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.home = tempfile.TemporaryDirectory()
        cls.copy = pathlib.Path(cls.home.name) / 'collab'
        shutil.copytree(root, cls.copy, ignore=shutil.ignore_patterns('.git', 'node_modules', '__pycache__'))
        if (root / 'server/node_modules').exists():
            (cls.copy / 'server/node_modules').symlink_to(root / 'server/node_modules')

    @classmethod
    def tearDownClass(cls):
        cls.home.cleanup()

    def change(self, name, old, new):
        p = self.copy / name
        before = p.read_text()
        self.assertIn(old, before)
        self.addCleanup(p.write_text, before)
        p.write_text(before.replace(old, new, 1))

    def test_nothing_broken_passes(self):
        code, said = check(self.copy)
        self.assertEqual(code, 0, said)

    def test_a_server_test_that_fails_is_no_proof(self):
        name = "test('LIST-32 the safety notice says that no words are kept', async () => {"
        self.change('server/test/signin.test.js', name, name + " assert.fail('broken on purpose');")
        code, said = check(self.copy)
        self.assertEqual(code, 1, said)
        self.assertRegex(said, r'F56: .*LIST-32.*: FAILED')

    def test_broken_server_code_is_no_proof(self):
        self.change('server/src/calls.js', 'if (this.#people.size >= MOST) return null;', '')
        code, said = check(self.copy)
        self.assertEqual(code, 1, said)
        self.assertRegex(said, r'F01: All \d+ server tests: FAILED')

    def test_a_skipped_server_test_is_no_proof(self):
        self.change('server/test/signin.test.js', "test('LIST-32 the safety notice", "test.skip('LIST-32 the safety notice")
        code, said = check(self.copy)
        self.assertEqual(code, 1, said)

    def test_a_check_that_fails_is_no_proof(self):
        self.change('tools/check_help_buttons.py', 'bad = []', "bad = ['broken on purpose']")
        code, said = check(self.copy)
        self.assertEqual(code, 1, said)
        self.assertIn('check_help_buttons.py`: FAILED', said)

    def test_app_results_count_only_for_the_code_that_was_tested(self):
        code, said = check(self.copy, '--write')
        text = (self.copy / 'records/FAILURE_PROOF.md').read_text()
        self.assertFalse(re.search(r'app/test/[^\n]*: PASSED now', text), 'an old app result counts as today')
        run = json.loads((self.copy / 'records/test_runs/app.json').read_text())
        self.assertTrue(f'version {run["revision"]}' in text, 'the tested version is not named')

    def test_a_failed_app_test_is_no_proof(self):
        self.change('records/test_runs/app.json', 'LIST-21 every AI has a face": "passed"', 'LIST-21 every AI has a face": "failed"')
        code, said = check(self.copy)
        self.assertEqual(code, 1, said)
        self.assertRegex(said, r'F47: .*: FAILED')

    def test_skipped_pictures_are_no_proof(self):
        check(self.copy, '--write')
        part = re.search(r'## F70: ([^\n]*)', (self.copy / 'records/FAILURE_PROOF.md').read_text())[1]
        self.assertEqual(part, 'NOT PROVEN')

    def test_missing_entries_files_and_tests_are_seen(self):
        self.change('records/failure_proof.txt', 'F47|', 'F999|')
        code, said = check(self.copy)
        self.assertEqual(code, 1)
        self.assertIn('F47 has no entry', said)

    def test_all_is_stricter(self):
        self.assertEqual(check(self.copy, '--all')[0], 1)


class LogTests(unittest.TestCase):
    A, B = 'app/test/a_test.dart: one', 'app/test/a_test.dart: two'

    def log(self, *lines):
        return read('\n'.join(f'2026-12-30T10:00:00Z 00:0{i} {x}' for i, x in enumerate(lines)))[0]

    def test_two_names_and_one_success_are_not_two_passes(self):
        # ChatGPT's case of Dec 31, 2026.
        self.assertEqual(self.log(f'+0: {self.A}', f'+0: {self.B}', '+1: All tests passed!'), {self.A: 'unclear', self.B: 'passed'})

    def test_a_usual_log(self):
        self.assertEqual(self.log(f'+0: {self.A}', f'+1: {self.B}', '+1 ~1: All tests passed!'), {self.A: 'passed', self.B: 'skipped'})

    def test_another_test_ends_while_this_one_runs(self):
        self.assertEqual(self.log(f'+0: {self.A}', f'+1: {self.A}', f'+1: {self.B}', '+2: All tests passed!'), {self.A: 'unclear', self.B: 'passed'})

    def test_two_ends_at_once_are_unclear(self):
        self.assertEqual(self.log(f'+0: {self.A}', f'+2: {self.B}', '+3: All tests passed!')[self.A], 'unclear')

    def test_a_failed_test_and_the_worst_of_the_same_name(self):
        got = self.log(f'+0: {self.A}', f'+1: {self.B}', f'+1 -1: {self.B} [E]', f'+1 -1: {self.B}', '+2 -1: Some tests failed.')
        self.assertEqual(got, {self.A: 'passed', self.B: 'failed'})

    def test_a_log_that_was_cut_off_is_refused(self):
        for lines in ([f'+0: {self.A}', f'+1: {self.B}'], [f'+0: {self.A}', '+0 -1: Some tests failed.'], []):
            with self.assertRaises(SystemExit):
                self.log(*lines)

    def test_the_list_of_the_machine(self):
        def run(*events):
            return read('\n'.join(json.dumps(e) for e in ({'type': 'start'}, {'type': 'suite', 'suite': {'id': 0, 'path': '/home/x/collab/app/test/a_test.dart'}}, *events)))[0]
        start = lambda n, name: {'type': 'testStart', 'test': {'id': n, 'name': name, 'suiteID': 0}}
        end = lambda n, result, **more: {'type': 'testDone', 'testID': n, 'result': result, 'hidden': False, 'skipped': False, **more}
        got = run(start(1, 'one'), start(2, 'two'), start(3, 'three'), start(4, 'four'), end(2, 'success'), end(1, 'failure'), end(3, 'success', skipped=True), {'type': 'done', 'success': False})
        self.assertEqual(got, {self.A: 'failed', self.B: 'passed', 'app/test/a_test.dart: three': 'skipped', 'app/test/a_test.dart: four': 'unclear'})
        with self.assertRaises(SystemExit):
            run(start(1, 'one'), end(1, 'success'))


class FingerprintTests(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.base = pathlib.Path(home.name)
        for place in {*APP, *SERVER}:
            p = root / place
            if p.is_dir():
                shutil.copytree(p, self.base / place, ignore=shutil.ignore_patterns('node_modules', '__pycache__', '*.png', '*.ttf', '*.ico'))
            else:
                (self.base / place).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(p, self.base / place)

    def test_every_file_of_the_code_counts(self):
        for places, names in ((APP, ('app/pubspec.yaml', 'app/pubspec.lock', 'app/l10n.yaml', 'app/platform/android/kotlin/MainActivity.kt', 'app/platform/android/AndroidManifest.xml',
                                     'app/platform/apple/Ear.swift', 'app/platform/windows/windows_help.cpp', 'app/integration_test/helpers.dart', 'calls/pubspec.yaml', 'calls/lib/src/links.dart',
                                     'app/lib/main.dart', 'app/test/widget_test.dart', 'tools/get_voice.sh', '.github/workflows/app-checks.yml')),
                              (SERVER, ('server/package-lock.json', 'server/package.json', 'server/schema.sql', 'server/wrangler.toml', 'server/src/app.js', 'server/test/signin.test.js'))):
            whole = fingerprint(self.base, places)
            for name in names:
                p = self.base / name
                before = p.read_bytes()
                p.write_bytes(before + b' ')
                self.assertNotEqual(fingerprint(self.base, places), whole, f'{name} does not count')
                p.write_bytes(before)
                p.rename(p.with_name('moved'))
                if name in places:
                    with self.assertRaises(SystemExit):
                        fingerprint(self.base, places)
                else:
                    self.assertNotEqual(fingerprint(self.base, places), whole, f'{name} may go away')
                p.with_name('moved').rename(p)
            self.assertEqual(fingerprint(self.base, places), whole)

    def test_a_new_file_counts_and_what_a_build_makes_does_not(self):
        whole = fingerprint(self.base, APP)
        for name in ('app/build/x', 'app/.dart_tool/x', 'app/windows/x', 'app/assets/voice/en.onnx', 'app/lib/l10n/app_localizations_de.dart', 'calls/.dart_tool/x'):
            (self.base / name).parent.mkdir(parents=True, exist_ok=True)
            (self.base / name).write_text('made fresh')
        self.assertEqual(fingerprint(self.base, APP), whole)
        (self.base / 'app/platform/new.kt').write_text('new')
        self.assertNotEqual(fingerprint(self.base, APP), whole)

    def test_every_file_that_git_keeps_is_in_it(self):
        r = subprocess.run(['git', 'ls-files', 'app', 'calls', 'server'], cwd=root, capture_output=True, text=True)
        if r.returncode or not r.stdout:
            self.skipTest('no git here')
        from check_proof import FRESH_FILES, FRESH_FOLDERS
        self.assertEqual([f for f in r.stdout.splitlines() if FRESH_FOLDERS & set(f.split('/')[:-1]) or FRESH_FILES.search(f)], [])

    def test_the_results_of_several_computers_go_together(self):
        linux = {'a': 'passed', 'b': 'skipped', 'c': 'failed', 'd': 'unclear'}
        mac = {'a': 'failed', 'b': 'passed', 'c': 'passed', 'd': 'passed', 'e': 'skipped'}
        self.assertEqual(together([linux, mac]), {'a': 'failed', 'b': 'passed', 'c': 'failed', 'd': 'passed', 'e': 'skipped'})
        self.assertEqual(together([mac, linux]), together([linux, mac]))
        alone = read('00:00 +0: speaks\n00:01 +1: hears\n00:02 +2: All tests passed!\n', 'app/test/voice_test.dart')[0]
        self.assertEqual(alone, {'app/test/voice_test.dart: speaks': 'passed', 'app/test/voice_test.dart: hears': 'passed'})


if __name__ == '__main__':
    unittest.main(verbosity=2)
