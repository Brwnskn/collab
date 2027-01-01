# Test results
A test that was not run is not a pass. Newest first.

| Date | What | Result | Where |
| --- | --- | --- | --- |
| Dec 29, 2026 | App tests on Linux | 142 passed, 4 skipped (the pictures, made in their own run) | GitHub, App checks, job 162375282307 |
| Dec 29, 2026 | App tests on a Mac | NOT RUN YET, waiting for a machine | GitHub, App checks |
| Dec 29, 2026 | Android code compiles | Passed | GitHub, Device checks, job 162375284952 |
| Dec 29, 2026 | Windows code compiles | Passed, for the version just before Google's listener was taken out | GitHub, Device checks, job 162362121376 |
| Dec 29, 2026 | iPhone and Mac code compiles | NOT RUN YET for this version | GitHub, Device checks |
| Dec 29, 2026 | Server tests | 66 of 66 | cd server && npm test |
| Dec 29, 2026 | Language check, structure only | 33 of 33 written in full | tools/check_languages.py |
| never | Fluent reader | 0 of 33 | - |
| never | Talk, talk to text, own voice with a real key and microphone | NOT TESTED | - |
| never | Web search with a real key in the finished app | NOT TESTED. Carl's try on Dec 29 with the older copy FAILED | - |
| never | Real purchase, real email, real server | BLOCKED, needs accounts | - |
| never | Backup moved between two real devices | NOT TESTED | - |

## Video calls, Dec 29, 2026

- Server: 72 of 72 pass, 6 of them new for calls, one over a real connection.
- Pieces: 12 of 12 pass.
- Real call on a GitHub test computer (Linux), with the real engine and our real server: three people, two of them sending. Everyone got moving picture and sound, first straight, then over a relay in the same call. One hung up and the others noticed. The picture was the computer's screen and the sound a test tone, all on one computer.
- Found by this test and gone around: on Windows and Linux the engine ignores a change of path and keeps only the last relay address of a list.
- NOT tested: phones, tablets, Windows, Apple, a real camera or microphone, two different networks, Cloudflare itself.

## Check of the fixes, Dec 29, 2026

- 21 fixes looked for in two versions with tools/check_fixes.py: in Carl's installed copy (e3b60d8) 0 of 21, in 6fea132 21 of 21.
- App tests 149 of 149 and voice tests 5 of 5 on 6fea132 (Linux).
- This shows the code is there. It does not show that it works on Carl's tablet.

## Video call window, Dec 29, 2026

- App tests 154 of 154 on Linux, 5 of them new. The window was opened in all 33 languages at two widths.
- Real call through the app's own window on a GitHub test computer (Linux): one tapped Start, the other pasted the invitation and tapped Join. Both saw and heard each other. The microphone button silenced it, and hanging up was noticed.
- Android and Windows code compiles with the video engine in it.
- NOT tested: a phone or tablet, a real camera, two homes. The test copy has no server, so its call window says that calls don't work yet.
- Before the server is switched on: the privacy text still says no call goes through B². It has to name the relay and the server's part, in 33 languages.

## No lead AI, sources, no tester code, free until selling, Dec 29, 2026

- Server 73 of 73. App tests and voice tests: see the App checks run of this version.
- Every AI answers the user. Nobody sums it up by itself. Each answer is safety-checked, so there are more calls per message than before.
- Under an answer are its links, or the sentence that it has no source.
- The test copy has no lock any more. Whoever has the file can open it. Carl decided that.
- SELLING = "no" on the server gives everyone everything. Taking it out starts the free limits and shows everyone the message once.
- NOT tested: real keys, a phone or tablet.

## The whole app used for real, Dec 29, 2026 (Linux, GitHub test computer)

- Started, signed up, asked, questioned one AI, accepted an answer, plan, settings, plans, Help, AI list, colors, a bot, a private talk, a team job, the mixer, the editor, a crisis message, saving a PDF. 5 of 5 parts pass. 29 pictures looked at in small size.
- The answers in this run are practice answers, because no real key is in the test.
- A made-up key went to every company behind the AIs. The seven main ones and the 35 in the list were reached. In the first run 32 of the 35 said the key is wrong, Grok and MiniMax said it in their own way, and Typhoon was at its limit. After the fix all 35 are understood.
- Found by this and fixed: the same suggestion came up once for each AI; Llama could start with a model that only watches; Grok's and MiniMax's refusals were not understood.
- NOT tested: a phone or tablet, a real key, a real microphone.

## The ear and the voice on Android, Dec 29, 2026

- On two pretend phones (Android 9 and 15) the app's own voice said two sentences and its own ear wrote down every word. Speaking took 1.2 to 2.9 seconds for a sentence, hearing 0.2 to 0.8 seconds. A pretend phone is slower than most real ones.
- NOT tested: a real microphone, a person speaking, the time with a real AI answering.

## Carl's list, first round, Dec 29, 2026, 14:16

- App tests 166 of 166 on Linux, voice tests 5 of 5, server 76 of 76.
- 16 lines are now in: 21, 27, 28, 29, 31, 32, 36, 37, 38, 48, 51, 63, 64, 66, 67, 69. Each has an automatic test with its number, or a check in tools/check_fixes.py.
- The AI list was compared with OpenRouter's live list on a GitHub machine. The addresses of Inception, Arcee, Poolside, Public AI and AI21 answered. None was tried with a real key.
- NOT tested: a tablet, a phone, a real key, a real microphone.

## Second round, Dec 29, 2026, 14:29

- App tests 168 of 168 on Linux, voice tests 5 of 5, on a80b660. Lines 23, 24 and 26 are in.
- The first try did not compile and was not counted.
- The picture of the AI list shows both lists by region.
- NOT tested: a tablet, a phone, a real key.

## Speech models tried, Dec 29, 2026, 20:36

- The app's own voice said two sentences in each of its 28 languages. Four models wrote down what they heard, on a computer with 2 cores. Numbers are the share of letters that were right.
- Omnilingual 300M (Meta, Apache-2.0, 348 MB, one model for all): 90% or better in 26 of 28, Estonian 80%. Hindi was heard but written in Urdu letters, which counts as 0. About 0.7 seconds. It writes no capitals or punctuation.
- Parakeet v3 (NVIDIA, CC-BY-4.0, about 640 MB): 90% or better in all 24 European Union, Russian and Ukrainian ones tried. It does not know Turkish, Arabic, Hindi or Japanese. About 0.4 seconds.
- Whisper base (OpenAI, MIT, 151 MB): weak in Lithuanian, Latvian, Estonian, Greek, Slovak and Croatian. Hindi fails.
- Whisper small (OpenAI, MIT, 357 MB): 90% or better in 27, Hindi fails. 1 to 2.4 seconds, so too slow.
- NOT tested: Bengali, Irish, Maltese and Chinese, because the app has no voice for them. Also not: a person speaking, noise, a phone or tablet. No model is in the app yet.

## Internal repairs — 2026-12-30

Source: supplied ZIP, separate local repair copy; no current GitHub revision verified.

- Python regression suite: 7/7 passed (baseline catalog, missing key, malformed brace, wrong placeholder, duplicated placeholder, simulated app success/failure server cleanup).
- Actual Node v24.24.0 server, simulated Flutter command: 2/2 local smoke cases; root HTTP response received, port 8787 closed on both exits, statuses 0 and 7 preserved. WebSocket dependency not installed; no call or Flutter test claimed.
- 12 YAML workflows parsed; all action references are full 40-character pins; changed POSIX shell blocks passed syntax parsing. PowerShell execution, GitHub expression execution, SDK/Flutter compilation and actual artifact generation not verified.
- Dart unit, compiled-key-mode integration, Windows/Android UI suites: WRITTEN/updated, NOT RUN. Flutter and Dart unavailable locally.
- Original locale checker reported 33/33 written; fluent review 0/33, strict production-language gate remains red. Written coverage is not translation-quality proof.
- Real user testing, live provider usage, real payments and account tests were not performed.
- Keep this report within engineering. Do not provide internal outcomes or expected behavior to independent beta testers.

## Dec 30, 2026: the package above joined with the `regions` branch
Run here: `tools/test_preflight_repairs.py` (7 checks), the server's own 79 tests, the real server started and stopped twice by `tools/check_live_server.sh` with a stand-in for the app.
NOT RUN: every Dart test, new and old, the check of the real AI companies, any build, any device. Flutter can't be installed here.

## Dec 30, 2026, 03:18: App checks on GitHub, FAILED
Linux 192 passed, 2 failed, 7 skipped. Mac 191 passed, 2 failed, 8 skipped. Real voice 4 passed, 1 failed. All of it in `records/APP_CHECKS_2026-12-30.md`.

## Dec 30, 2026, 04:23: App checks on GitHub, second run, FAILED on Linux
190 passed, 6 skipped, and two test files did not load, one because of a mistake in the voice test. The menu and copying pass now. Details in `records/APP_CHECKS_2026-12-30_2.md`.

## Speech without a key in all 33 languages, Dec 31, 2026
Run outside the app with the exact files that tools/get_voice.sh fetches, the same steps as voice.dart, and sound at 16,000 numbers a second like the microphone's. A computer voice spoke, not a person. The number is how many of 100 letters were right.
One sentence each unless a number of sentences is given:
- fr es it nl pl cs sk sl hr ru ro hu da tr 100; uk 98; lv lt 97; bg fi 96; sv 95
- de 96 (3), ar 97 (3), bn 96 (3), ja 93 (3), el 93 (3), pt 92 (2), hi 91 (14), et 90 (3), zh 89 (3), zh-TW 88 (3), mt 82 (3), ga 64 (3)
- Time: 0.2 to 0.8 seconds for a sentence on this computer. A phone is slower and was not measured.
- Hindi, 28 tries with two voices: 92 letters of 100, but 23 of 100 words had a mistake. Common Voice or real people were not tried.
- Irish: the same ear three times as large reached 75, so size alone does not solve it. Published tests (BlasBench, 2026) also find Irish weak in every open model.
- Tried and not taken: Omnilingual 1B (1 GB; hi 36, bn 0, ga 75, mt 95), Parakeet v3 for Maltese (91, 640 MB).
- NOT tested: the Dart code, a device, a person speaking, noise, dialects.

## A better English ear (F98), Dec 31, 2026
Outside the app, with the app's own voice speaking. A sentence counts as wrong when one word is.
| Sentences | Tiny, until now | Base, now in |
| --- | --- | --- |
| 95 in quiet | 1 | 0 |
| 150 times "Atlanta", quiet | 2 | 2, the same swallowed word "is" |
| 95 with noise, 10 dB | 5 | 2 |
| 150 times "Atlanta", noise 10 dB | 6 | 2 |
| 95 with loud noise, 5 dB | 16 | 10 |
| 150 times "Atlanta", loud noise 5 dB | 24, "to Atlanta" itself 4 | 9, "to Atlanta" itself 2 |
Time for a sentence: 0.04 s before, 0.08 s now, on this computer. A phone was not measured.
Also tried on 76 sentences, quiet and 10 dB: Parakeet 110M (2 and 2 or 3), Canary 180M (5 and 4), Whisper base (0 and 2, but 0.3 s), Parakeet 0.6B v2 (1 and 2, 0.3 s, 660 MB). NOT tested: a person, a real microphone, accents.

## Listening on Linux, tried in Claude's workspace, Dec 31, 2026
The rules of `SpeechFinder` were copied into Python, because Dart can't run there. The app's own voice spoke 8 sentences (5 English, 1 German, 1 Spanish, 1 French), in a quiet room and with a fan, for typing and for a talk: 32 tries.
The app's real ears then turned what was found into words. 30 of 32 were right, word for word. Two in a talk had one wrong letter each: "weter" for "Wetter", "ará" for "hará".
8 seconds of silence ended the listening, with nothing said. NOT tried: the Dart code itself, a person's voice, a real microphone, arecord, a Linux computer.

## GitHub, Dec 31, 2026, version 910ba5b: FAILED
Runs 53062475167 (app, Linux and Mac) and 53062475593 (calls), each once, as Carl approved.
- The app could not be put together because of one name used twice (F132). So 5 of the 9 test files did not start: widget, mail, repairs, own_call and backup_attachment.
- What did run on Linux passed: 21 tests, among them all 8 for listening on Linux, and all 76 with the real voice and ear.
- On the Mac 20 passed. The rest did not start for the same reason.
- The call tests and the real video calls did not start, because of one name in the test itself (F133).

## GitHub, Dec 31, 2026, version 1407004: 5 tests fail
Runs 53063842321 (app, Linux and Mac) and 53063842293 (calls), each once, as Carl approved.
- App, Linux: 249 passed, 5 failed, 77 skipped. Mac: 247 passed, the same 5 failed, 79 skipped.
- Skipped on Linux: 71 tests with the real voice, which have a step of their own: 76 of 76 passed there. The 6 others make pictures of the home page and only run in the picture check.
- Calls: all 13 tests passed, real calls between three people passed, and the real call in the app's own window passed.
- The whole app, used like a person would: 4 passed, 1 failed (F139).
- Real AI companies, asked with a made-up key: all in the app's main list say that the key is wrong, as they should. Two others answer differently: Jamba's company says that the AI no longer exists, and Bielik's gives an answer the app does not understand.
- One of the five was a mistake in the app (F135). The four others, and F139, were mistakes in the tests.

## GitHub, Dec 31, 2026, version 02e9caa: PASSED
Runs 53068214290 (app, Linux and Mac) and 53068214575 (calls), each once, as Carl approved.
- App, Linux: 254 passed, 0 failed, 77 skipped. Mac: 252 passed, 0 failed, 79 skipped. Real voice and ear: 76 of 76.
- Calls: 13 of 13, and both real calls. The whole app, used like a person would: 5 of 5.
- Jamba and Bielik answered a made-up key with something the app could not read.
- The Android build of this version (53075562944) was stopped after about 3 minutes, as Carl asked. Nothing came out of it.

## Two names missing from the list of passed tests, found by ChatGPT, Dec 31, 2026
"a new tip comes every six seconds, only while the app is loading" and "a microphone that stalls after audio has started times out and releases the helper" are named in the older list and not in the newer one.
- Both tests are still in the app. No test was taken out: 408 before (325 passed, 77 skipped, 5 failed, 1 unclear) and 408 after (330, 77, 0, 1).
- Run 53068214290 ran both on the Mac, and no test failed there or on Linux. GitHub's text for Linux leaves out some names, because it writes one line for several tests that run at the same time. So these two are counted there, but not named.

## The Android build of 324a57e, run 53075562944, second try, Dec 31, 2026: STOPPED, no copy
- The check passed again, and both copies were built: 1158.6 MB and 1187.9 MB.
- The pretend phone with Android 9 started in 19 seconds. From 8:57 PM it put the first test app on, and 48 minutes later GitHub stopped the job. No test on a phone ran.
