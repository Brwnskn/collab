# ChatGPT's repair of Dec 29, 2026, compared line by line
It started from 58048f1 (4:59 PM), so nothing of that evening was in it. Its server tests were run here with the missing part: 77 of 77.

Taken: the app's own voice on Apple, Windows and Linux; the board's four buttons (sources, chats, pictures, shared plan); search among the user's own GIFs; the true number of AIs in the list; a stopped answer can't start again late; no recording goes to a company when the app's own ear fails; private files stay out of the shared sources; the test for four people in a call; a build that can use a real server.

Changed: the board keeps its list of sources on large screens. The file is still called CollabRater.

Left out:
- Colors. It kept a borrowed shade for good. Carl's rule is that colors go back to the originals after the session. Answers already stand on their AI's color.
- Cutting in. It ended the talk, and also stopped teams in the background. Ours goes on with the talk and also hears the user's voice on Android.
- The Whisper ear. Its installer refuses the real model files, because their names start with base- or small-. In its place is Omnilingual, which did better in our try. It is off until a build is made with WORLD_EAR=1.
- The connection for five more voices. There is no model for it yet.

NOT run: the app's own tests, and any device.

# Second package, Dec 30, 2026 (CollabRater_PrePush_Repairs.patch)
Made from the 9 PM ZIP of Dec 29, so without the five new voices, the larger Round Table, the folders and the later Help. Joined, not swapped in.

Taken:
- `tools/check_languages.py`: broken { } marks, doubled marks and unfinished languages now stop the check.
- `tools/check_live_server.sh`: waits until the server answers, and always stops it.
- `tools/test_preflight_repairs.py`: 7 checks of the two above.
- `app/lib/storage_policy.dart`, `NamespacedStore`, and tests: automatic tests keep their data apart from a person's.
- The Android copy must carry the right package name. The Windows copy must hold every file it needs to start.

Corrected:
- The package moved the test copy's storage to a new place. Every chat and key in a tester's app would have seemed gone after an update. A person's data now stays where it is, with a test.
- `tools/phone_test_files.sh` was missed. The test on Google's real phones would have asked for real keys and stopped.

Also in. Claude had left these out without asking Carl, and Carl wanted them in:
- Android and Windows builds only start for the exact commit written in `APPROVED_ANDROID_SHA` or `APPROVED_WINDOWS_SHA`, which Carl sets in GitHub under Settings, Secrets and variables, Actions, Variables. Without it they are skipped, and a skipped run is not a passed test.
- The Android copy is a GitHub download, `CollabRater-Android-test-copy`, with its checksum, instead of the `android-download` branch.
- GitHub's building parts at fixed versions, all six compared with their release pages.
- `ci-triage.yml`, off until `ENABLE_CI_TRIAGE` is `true` and the file is on the main branch.
- Pretend answers instead of real companies in the system test. The real companies are asked on their own: `app/test_live/companies_test.dart`.
- Its entries in `FAILURE_REGISTER.md` and `TEST_RESULTS.md`, and its own report. F84, F93 and F94 say what is true after joining.

Not the way the package had it: only the storage of a test copy, above. Carl decides.
