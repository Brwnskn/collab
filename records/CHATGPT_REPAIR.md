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

Left out:
- Builds that only start after Carl puts an approval code into GitHub. A build already starts only when someone sends code to its own branch.
- The Android copy as a GitHub download instead of the `android-download` branch.
- Other versions of GitHub's building parts. Not needed for the app, and the version numbers could not be confirmed here.
- `ci-triage.yml`: it can repair one single typing mistake.
- Removing the free check that asks each real AI company whether its address still works.
- Its additions to `FAILURE_REGISTER.md`, which described the package before these changes.
