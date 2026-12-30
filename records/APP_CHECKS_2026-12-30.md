# App checks, December 30, 2026: FAILED

Run once, not repeated. No copy was built and nothing was published.
Run: https://github.com/Brwnskn/collab/actions/runs/52719720193
Code: `bd10228`, the same files as `regions` at `0251024`. The extra commit is empty; the saved one was marked to start nothing.

## Result

| | Passed | Failed | Skipped | Time |
| --- | --- | --- | --- | --- |
| App tests, Linux | 192 | 2 | 7 | 3 min 32 s (whole Linux half) |
| App tests, Mac | 191 | 2 | 8 | 5 min 25 s (whole Mac half) |
| Voice tests with the real voice, Linux only | 4 | 1 | 0 | in the Linux time |

The app's code compiles for the tests on both systems. The code reader found no errors and no warnings, and 42 notices.
The checks of the languages, of Help, of the website words and ChatGPT's 7 checks passed on both.

## Failed

### 1. Menu folders on a phone-sized screen (Linux and Mac)
`widget_test.dart`, "one is open at a time, and the AIs come back, 360 wide", line 1809.
Expected the first AI in the menu after the quiet time. It was not there. The same test passes at 1400 wide.
Likely cause, not proven: the menu stays scrolled down when the folder closes, so the AIs are back but above the visible part. That would be a real fault in the app (`_touchFolder` in `app/lib/screen.dart`).

### 2. Copying a chat (Linux and Mac)
`widget_test.dart`, "a chat can be copied three ways, and its pictures show in the Gallery", line 2911.
"Chat options" was not found. Cause: the test was written for the old menu. Its helper now closes More by itself, and the test then taps More again, which opens it over the chats. A fault in the test. Copying itself was not reached, so it is not proven.

### 3. The real voice and ear (Linux; not run on the Mac)
`voice_test.dart`, line 86. Three sentences were spoken and heard again. Two were right.
Said: "How many miles is it from Nashville to Atlanta?" Heard: "How many miles is it from Nashville at Lanta?"
The test stops at the first wrong word. So the check of every language and of the five new voices (Bengali, Irish, Maltese, both kinds of Chinese) was NOT REACHED.
Speaking took 0.8 to 1.5 seconds, hearing about 0.1 second, on GitHub's computer.

## Skipped
- The real voice test inside the ordinary tests, on both. It has its own step on Linux.
- Six home page pictures, on both. They belong to the Pictures check.
- Linux key storage, on the Mac only.

## Notices, 42, none stops anything
- 37: Flutter is moving its Material and Cupertino parts to packages of their own. Must be done before a later Flutter version.
- 5 small ones: three needless string marks (`screen.dart` 1298 and 1607, `windows.dart` 180), one name used twice (`windows.dart` 28), one import not needed (`workspace.dart` 3).
- Three lines say the Helvetica font has no Unicode. They come from the PDF tests, which passed.
- 16 building packages have newer versions that do not fit yet.

## Passed for the first time
- Round Table with 4, 5 and 8 AIs at three screen sizes.
- Folders in the menu at 1400 wide.
- Cutting in while an AI speaks, with a pretend voice and microphone.
- The tests from both ChatGPT packages, among them that an update keeps earlier chats and keys.

## Not checked by this run
Android, Windows, iPhone or Linux copies, any real device, a real microphone, real AI keys, the real AI companies, and the app together with its server.
