# Failures and gaps
Cause, files and proof for each number: FAILURE_PROOF.md. Status words: FIXED (proof given), NOT REPRODUCED, OPEN, BLOCKED.

| ID | What | Status | Proof or next step |
| --- | --- | --- | --- |
| F01 | SQLite numbered parameters | FIXED | ChatGPT saw 47 of 52 fail on Node 22.16. Repeated here, fixed in server/src/sqlite.js. 52 of 52 pass on Node 22.13.0, 22.16.0 and 22.24.0, Dec 28, 2026. |
| F02 | Server tests failing | FIXED | Same cause as F01. |
| F03 | Russian emails missing | FIXED, NOT READ | Six emails written. Needs a fluent reader. |
| F04 | Emails missing in other languages | FIXED, NOT READ | All 33 have all six emails, checked Dec 28, 2026. |
| F05 | Russian incomplete | FIXED, NOT READ | 580 of 580 phrases, Help, tips, terms, emails. |
| F06 | European languages incomplete | FIXED, NOT READ | Same count for every European language. |
| F07 | Turkish missing | FIXED, NOT READ | Same count. |
| F08 | Ukrainian missing | FIXED, NOT READ | Same count. |
| F09 | Asian languages incomplete | FIXED, NOT READ | Same count for every Asian language. |
| F10 | English shown instead of the user's language | FIXED, NOT READ | The writing editor names its buttons in every language (app/lib/editor_words.dart). Test passes, run 52447746898 on GitHub, Dec 28, 2026 (131 of 131 app tests pass). |
| F11 | Help incomplete | FIXED, NOT READ | 130 topics and 100 tips in all 33. |
| F12 | Language before registration | TEST PASSED, AUTOMATED | The app follows the device before any email is asked for. Test passes, run 52447746898 on GitHub, Dec 28, 2026 (131 of 131 app tests pass). |
| F13 | Damaged AI answers | FIXED | Four kinds of broken answers on the server and six in the app. The app test had found a real crash in app/lib/ai.dart, now fixed. run 52447746898 on GitHub, Dec 28, 2026 (131 of 131 app tests pass). |
| F14 | 60-second connection rule | TEST PASSED, AUTOMATED | Tried again for up to 60 seconds in all (keepTrying in ai.dart), never for wrong keys, empty accounts or day limits. Stop ends it at once. run 52447746898 on GitHub, Dec 28, 2026 (131 of 131 app tests pass). |
| F15 | Suggest another AI, free first | TEST PASSED, AUTOMATED | A failed answer offers Replace, free AIs first, and asks for a yes. Nothing switches by itself. run 52447746898 on GitHub, Dec 28, 2026 (131 of 131 app tests pass). |
| F16 | Limits and cost notices | IMPLEMENTED, INDEPENDENT REVIEW REQUIRED | Shown at keys, plans, bots, and when replacing an AI. |
| F17 | Who accepted which terms, kept on the server | FIXED ON THE SERVER | Table agreements, POST /v1/agree, deleted with the account; server test passes. The app side is written and runs in the next build. |
| F18 | Plus menu | TEST PASSED, AUTOMATED | Every tool opened at three sizes. Pictures tested with a pretend company only. |
| F19 | Store payments | OPEN: CODE WRITTEN, REAL VERIFICATION NEEDS EXTERNAL ACCOUNTS | Google Play, Apple and Microsoft on the server (server/src/stores.js) and in the app (app/lib/pay.dart, app/platform/windows/windows_help.cpp). Covers buying, restoring, renewal, cancelling, refunds, expiry, one purchase for one account, waiting payments. Tested with pretend stores. The Windows part also compiles and answers on a real Windows without a Store account. A Windows copy that is not from the Store uses the website's payment page. Never tried with a real store. |
| F20 | Backup moved to another device | CORRECTED, INDEPENDENT REVIEW REQUIRED | Four faults fixed: a chat that went on elsewhere brought nothing new; a document changed on both devices was dropped; a damaged backup could come back by half; the automatic backup could miss a new chat. Automated tests pass between two pretend devices. Not tried on two real devices. Dec 31, 2026, found by ChatGPT: scheduled items and finances were saved in the backup but never came back, and a change in them was not noticed. Corrected Dec 31, 2026, tests written and not run. |
| F21 | Microphone and voices | CORRECTED, INDEPENDENT REVIEW REQUIRED | Two-way Talk now written for Windows, iPhone, iPad and Mac as well as Android. Linux has no speech recognition of its own, so it can't. Also fixed: Android stays silent on answers over 4,000 letters; stars, links and tables were read out; the microphone could hear the AIs; a voice that hung blocked everything; no voice was picked for some languages; an iPhone on silent. Tested with a pretend voice and microphone only. Real ones not tried. Apple's own permission questions are in all 33 languages. |
| F22 | Handing over a conversation | TEST PASSED, AUTOMATED | Sending earlier files on request is not tested. |
| F23 | Terms and privacy in every language | FIXED, NOT READ | Written in all 33. Also needs legal review. |
| F24 | Automatic language check | FIXED | tools/check_languages.py passes, and runs in the build checks. |
| F25 | Free plan said 6 hours in English and German | FIXED | Now 10 hours everywhere. |
| F26 | A new chat after a long one could show an error | FIXED | Automated test. |
| F27 | Card asked for at sign-up | FIXED | Removed everywhere, all 33 languages. The sign-up test passes, run 52447746898 on GitHub, Dec 28, 2026 (131 of 131 app tests pass). |
| F28 | The website was in English only | CORRECTED, NOT READ BY FLUENT READERS | All 33 languages, from the app's own words (tools/make_web.py, server/public/words). A choice of language on every page. The owner's private dashboard stays in English. |
| F29 | One test failed on Codemagic's Mac: Word and PDF files | FIXED | The PDF fonts are added after the tests run, and the test allowed for that only on Linux. The app itself was not affected. app/lib/export.dart. Passes on a Mac and on Linux, run 52472385948, Dec 29, 2026. |
| F30 | Codemagic: the files for Google's real phones were not made | FIXED, FULL STEP RUNS IN THE NEXT BUILD | Two test helpers asked for different versions. Not part of the app. tools/make_android.sh. The part that failed now passes, and the Android code compiles (device-checks). |
| F31 | Test copy: "I already have an account" leads nowhere after a new install | FIXED, IN THE NEXT BUILD | Found by Carl on his tablet, Dec 29, 2026. Every email now gets a practice code on the screen. app/lib/api.dart, with a test. |
| F32 | The blue looks different from before | OPEN, NEEDS CARL | Seen by Carl while installing, Dec 29, 2026. Icon or screens? |
| F33 | Tablets did not show the approved table | FIXED, IN THE NEXT BUILD | Found by Carl on his tablet, Dec 29, 2026. Only screens at least 1080 wide showed it, so never a tablet held upright. Now from 640 wide and 640 high. app/lib/screen.dart, tested at four tablet sizes in four languages. |

## Found by Carl on his tablet, Dec 29, 2026 (copy e3b60d8)
"Written" means the code is there. It is not fixed until the tests pass and Carl has seen it work.

| ID | What | Status |
| --- | --- | --- |
| F34 | The home page did not look like the approved picture | WRITTEN. Real pictures taken from the app (Pictures check). |
| F35 | No list of AIs to add, no way to add any AI | WRITTEN. Pull-out field, 42 AIs, 13 with a free key, and "Add any AI". Keys not tried for real. |
| F36 | Google listens when the user talks (Android) | FAILED until Carl has talked to it. Google's listener is out of the Android code. Only the user's GPT-OSS, Mistral or ChatGPT key can hear. |
| F37 | Talk hidden behind the microphone | FAILED until Carl has used it. Own button. |
| F38 | Web search brings back nothing | WRITTEN. Google's free key has no search and the app never said so. GPT-OSS and Compound search on a free key. Not tried with a real key. |
| F39 | Free limits used up at once, so no answers | WRITTEN. Fewer hidden requests, and they go to the key with the most room. |
| F40 | When the lead AI fails, nobody answers | WRITTEN. The next AI at the table answers. |
| F41 | Too much waiting in a talk | WRITTEN, NOT MEASURED. |
| F42 | An AI without credit only shows it at the table | WRITTEN. |
| F43 | A pretend ad on the home page | WRITTEN. Taken out until there is an ad company. |
| F44 | Hard to understand at first | PARTLY WRITTEN. |
| F45 | New words are only in English and German | FIXED, NOT READ BY FLUENT READERS. 33 of 33 in full. |
| F49 | Answers are spoken by Google's voice on most Android devices | WRITTEN. The user's Mistral key speaks, in 9 languages. The device's voice does the other 24, and speaks without a Mistral key. Not tried for real. |
| F50 | CollabRater has no voice engine that needs no other company | OPEN. |
| F46 | Sign-up feels long | CODE WRITTEN, NOT RUN IN THE APP, Dec 31, 2026. 12 pages before the first chat became 7. Tests written, not run in the app yet. |
| F47 | New AIs have no faces | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F48 | Account, emails and payment in the test copy are practice | OPEN. Needs the real server, an email service and store accounts. |

Tests, Dec 29, 2026, 02:40: 142 of 142 app tests pass on Linux, 66 of 66 server tests, the Android and Windows code compile. The Mac run is waiting for a machine. F35 to F42 and F49 still need a try with real keys, a real microphone and Carl's eyes.

## Left over from the Dec 28 audit, which were only in the handover list until now
| ID | What | Status |
| --- | --- | --- |
| F51 | The app says "20 messages left", but messages on the user's own key are not counted | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F52 | Someone else who signs in on the same device can see the chats kept on it | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F53 | A paid table stops at 8 AIs. Carl said as many as they wish | OPEN. |
| F54 | The iPhone, iPad and Mac icon and the website are still in the old green | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F55 | The website has no links to the terms and privacy pages | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F56 | The safety notice says a person may review messages. Nobody can, because they are not kept | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F57 | Someone blocked or waiting can't delete their own account | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F58 | A changed copy of the app could skip the safety check | OPEN. |
| F59 | The $2 charge that unblocks an account is not connected | OPEN. Carl made it $2 on Dec 31 (it was 50 cents). During the tests a blocked tester stays blocked. |
| F60 | Files from earlier messages are not sent again to the AIs later | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F61 | Very long chats redraw completely and may get slow | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F62 | The versions of the building parts are not pinned, so two builds can differ | OPEN. |
| F63 | Scheduled items, personal finances and GIFs are missing | WRITTEN, and a test passed. The line still said OPEN until Dec 31, 2026. Which version the test ran on: FAILURE_PROOF.md. |
| F64 | Four of the records ChatGPT's plan asked for were never made: test results, changelog, release checklist, known limitations | FIXED Dec 29, 2026. They are in records/. |
| F65 | The plan asked for steps to repeat, cause, files and test output for every failure. Most entries here have only a short proof | WRITTEN Dec 31, 2026 for all 125: records/FAILURE_PROOF.md. The first checker (Claude's mistake) wrote "run" beside a server test without looking at its result; ChatGPT showed it with a broken test. Now tools/check_proof.py runs the server tests and checks itself, and takes the app's results from the log of the last run, tied to the code that was tested. tools/test_check_proof.py breaks things on purpose: 20 of 20 noticed. ChatGPT's second check found two more: the reader of the log could count a test that never ended as passed, and native files, `pubspec.yaml` and `package-lock.json` were not in the fingerprint. Both corrected. |

## Found while reading line by line, Dec 29, 2026
| ID | What | Status |
| --- | --- | --- |
| F66 | Bots could not run on an AI added from the field (`bots.dart`) | WRITTEN, test added. |
| F67 | An AI from the field was missing under Replace (`bots.dart`) | WRITTEN. |
| F68 | An AI from the field could not be chosen to hand out the jobs (`screen.dart`), and a free one was called paid (`team.dart`) | WRITTEN, test added. |
| F69 | A second tap on the microphone threw away what was said (`Ear.kt`, `Ear.swift`, `screen.dart`) | WRITTEN, test added. Needs a real microphone. |
| F70 | The yellow test bar made the app look unfinished | Removed. Test tools are under More. Pictures made. |
| F71 | The home page differed from the approved picture: order of the AIs, buttons under messages, boxes on the right, badge, search box | WRITTEN, compared picture beside picture. Needs Carl's yes. |
| F72 | Tablets held sideways did not get the three sections. They started at 1240 wide, now at 900 | WRITTEN, tested at 960 and 1024 wide. |
| F73 | The AI list had no way to see one region alone | WRITTEN, tested. No AI from the Middle East, Africa or South America. |

| F74 | Help was out of date in all 33 languages, English too: the AI list, the microphone, web search, finding a chat, where buttons are, ads | Rewritten in 33 languages, about 23 passages each, one new topic. A check now fails if Help names a button differently from the app. No fluent person has read it. |
| F75 | No voice of CollabRater's own (F36, F37, F49, F50) | WRITTEN for Android: `voice.dart`. The ear works in English, the voice in 28 languages, both on the device. A test on GitHub speaks three sentences and hears every word again. Not tried on a tablet with a person. Bengali, Irish, Maltese and Chinese have no voice inside. Windows, Apple and Linux still use the device's. |
| F76 | The wait in a talk was never measured (F41) | Test tools now show the last talk: words, first answer, first sound, in seconds. Needs a real talk. |
| F77 | The license of the voice (Open RAIL-M) says its limits must be in our terms | NOT DONE. Needed before the app is sold. |

App tests, Dec 29, 2026, 03:28: 145 of 145 pass on Linux.

| ID | What | Status |
| --- | --- | --- |
| F78 | Carl was told things were done, and his app did not have them | CAUSE FOUND: his copy was made from e3b60d8 (Dec 29, 00:59). Every fix came after that, and no app was made since. "Done" was said about the code, not about his app. |
| F79 | Nobody could see which code a copy was made from. The file always had the same name and the same version number | WRITTEN: day, time and code are in the file's name and in the app under More. Runs in the next build. |
| F80 | On Android 9 the first second of a video's sound was missing in the mixer and the sound editor | FIXED Dec 29, 2026. The system reports 45,158 samples of silence where there are about 2,000. Found on a pretend phone with Android 9. |

## 2026-12-30 — internal pre-push repair candidate (ChatGPT)

IDs continue the supplied archive (last ID F80); reconcile against any newer repository before merging. WRITTEN is not the same as verified on Windows or Android.

| ID | Defect | Candidate status |
| --- | --- | --- |
| F81 | Floating and obsolete action references | WRITTEN: all 12 workflows use full verified release SHAs; YAML parsed; actual runner compatibility pending. |
| F82 | Background server had no cleanup or readiness check | LOCALLY VERIFIED: seven regression checks include success/failure process cleanup; actual Node readiness/port-close tested with simulated app success and failure. Live Flutter test pending. |
| F83 | KEYS=false used persistent storage | WRITTEN: debug practice only, memory store and null-file vault; Dart unit and device integration tests added, not run. |
| F84 | Practice and production vault keys and paths shared a namespace | PARTLY: automatic tests have a place of their own. A test copy's own data was not moved, because an update would have hidden every chat and key in it. Carl decides (F94). |
| F85 | Reset could touch production path or erase persistence evidence | WRITTEN: per-run fixture namespace, Windows persistence pair shares one ID; removed broad APPDATA deletion; device tests pending. |
| F86 | ICU malformed brace false pass | LOCALLY VERIFIED: simple-placeholder grammar rejects malformed or unsupported braces and detects duplicate occurrences. |
| F87 | Language checker not strict, depended on current working directory | LOCALLY VERIFIED: absolute repo-root resolution and missing/incomplete/invalid data blocks normal gate; release fluency gate remains intact. |
| F88 | Generated Android package ID not validated | WRITTEN: verify exact APK package ID via aapt after both builds, verify emulator installed ID; Android build pending. |
| F89 | Android artifacts delivered via force-push; incomplete artifact validation | WRITTEN: checked APK and checksum, required artifact upload, Windows executable/runtime DLL checks; owner approval required for distribution route change and build verification. |
| F90 | Screenshot evidence not separate artifacts | WRITTEN: diagnostic uploads on both platforms, warn if absent; real runner capture pending. |
| F91 | Triage trigger mismatch and privileged auto-fix push | WRITTEN: actual workflow names, read-only permissions, exact failed SHA, separated log/manifest/parity, local patch artifact; disabled until owner enables. |
| F92 | Push-only branches did not enforce Carl's approval | WRITTEN: exact approved SHA variables, unset means skipped check and downstream build. Repository configuration and GitHub execution not verified. |
| F93 | Existing controlled system test called real AI providers | WRITTEN: mocked answers in the system test. The real companies are asked in a check of their own, app/test_live/companies_test.dart, run by Call checks. Not run. |
| F94 | Old practice work used unscoped storage | OPEN, CARL'S DECISION: the data stays where it is and still opens. Moving it needs a step that brings it along. |

No production readiness, remote commit, push, build, paid service or user test is claimed.

## Found by the app check of Dec 30, 2026, 03:18 (run 52719720193)
WRITTEN means the code is there. The next check decides.

| ID | What | Cause | Status |
| --- | --- | --- | --- |
| F95 | Menu folders, 360 wide: the AIs were not there after the quiet time | The test moved ten pixels, which counts as a tap. It opened Settings and closed the menu. The first report guessed at the app; that was wrong. | PASSED on Linux, run 52730152724. |
| F96 | After scrolling far down in a folder, the AIs could come back out of view | The menu kept its place. Found while looking into F95, by reading the code. | PASSED on Linux, run 52730152724: `_touchFolder` in `screen.dart` goes back up. The design is unchanged. Not seen on a phone. |
| F97 | Copying a chat: "Chat options" not found | The test tapped More again after its helper had closed it | PASSED on Linux, run 52730152724: the extra tap is gone, all three choices are pressed, and the test looks inside the copied words and both files (`saveForTests` in `ui.dart`). Saving on a real device was not tried. |
| F98 | "to Atlanta" was heard as "at Lanta" | The voice sounds a little different each time, and the small ear (Moonshine tiny) sometimes gets a little word wrong. Measured below. | WRITTEN, Dec 31: the ear is Moonshine base now (MIT, about 97 MB more). In noise it made about half the mistakes of the tiny one or fewer. In quiet both were equal, because the voice itself sometimes swallows a word. So the test, which wants every word, can still fail by chance. NOT run in the app. |
| F99 | One wrong word hid the tests of all languages | One long test | WRITTEN: every sentence, all 28 languages and the five extra voices each have a test of their own. Never ran, see F100. |
| F100 | No voice test ran in run 52730152724 | Claude's mistake: a time limit given to `group`, which takes none. The file did not compile, and the compiler stopped while `repairs_test.dart` was loading; its four tests ran afterwards and passed. | WRITTEN: every test has its own limit. Not run. |
| F101 | A005: answers showed, were spoken and went to the next AI before they were checked. When the check failed or could not be read, the answer stayed | One check after all the AIs had finished, by one AI only, and every failure counted as good | WRITTEN, not run in the app: `_whyHidden`, `_show`, `checkAgain` in `workspace.dart`, `_workHidden` in `team.dart`, `shouldRemove` in `relay.dart`. Seven new tests, two changed. Help and words in 33 languages. Not covered: pictures an AI draws, the team's list of jobs, and writing suggestions. |
| F102 | A001: a failed check does not stop a Codemagic copy | As Carl asked: he wants to look at the copy, and the logs say what failed | UNCHANGED. The code sent for A001 was the same as ours. |
| F103 | A002: the real server could sell without its address or an owner to warn | Nothing looked at these settings | PASSED here: `config.js`, only on the real server and only while selling. Left-over template words are refused. The version that was sent failed 44 of the server's tests. |
| F104 | A003: a store version would have been signed with the public test key | Flutter signs with the test key unless told otherwise | PASSED in Gradle with a stand-in for Android's own parts, five situations. No real store version was built. |
| F105 | A004: the list check could divide by zero | An empty list | PASSED here. The rule for what counts is unchanged. |
| F106 | Stop, or cutting in, showed "The safety check could not be done" | Claude's mistake in F101: a stopped check counted as a failed one | WRITTEN with a test, not run in the app. |
| F107 | A check that did not work could hold up every answer for a minute | The last AI kept trying as long as for an answer | WRITTEN with a test, not run: it tries for 15 seconds, 30 at most, and only for the first answer. |
| F108 | A talk ended without a word when nobody could answer | `converse` ends when there is nothing to read | WRITTEN with a test of the words, not run: an AI says why, and the talk goes on. |
| F109 | "The others carry on" also showed where there were no others | One sentence for every case | WRITTEN: the sentence is gone, in 33 languages. |
| F110 | On Windows, Linux and Mac another reading speed could make the voice higher or lower | The Windows and Linux player played the sound itself faster | WRITTEN: the voice itself speaks faster or slower. Measured here: 180 to 195 Hz at every speed. Not heard on a computer. |
| F111 | After one message with the most rounds only three tools fit | Each answer now takes a check as well | PASSED here: 40 instead of 32. |
| F112 | A010: Compound was off the list, but the app and Help still named it, and an AI told people to add it | Only the list was changed when Groq shut it down | WRITTEN: gone from the instructions, the words and Help in 33 languages. Language checks passed. Old records and the test that keeps it off the list stay. |
| F113 | A009: the first sound was timed when the player was asked, not when it began | The time was taken one step too early | WRITTEN with a test, not run in the app. |
| F114 | A009: a spoken answer should start within 3 seconds | 0.9 seconds of quiet, then the answer, its safety check (new since F101) and the voice, one after the other | WRITTEN, Dec 31, NOT RUN in the app: half a second of quiet instead of 0.9; the first AI begins while the user's words are checked; the first sentence is checked and spoken first; the voice is made during the check; a short "Hmm". How much time it saves is not measured. |
| F115 | A008: without a key the app only understands spoken English. Talk is off on Linux | The second ear covered 26 of 33 languages and was left out because of its size | WRITTEN for Android in all 33, Dec 31: the second ear is in by default, Hindi writes its own letters, Bengali has its own ear, Traditional Chinese is converted. Measured with the real files outside the app; NOT run in the app or on a device. Irish is weak (64 of 100 letters), Maltese 82. OPEN: Windows, Mac and iPhone still use the listener of Microsoft or Apple, and Linux has none. |
| F117 | Help in 32 languages said that listening on Android always needs a key, although English did not | The English Help was changed alone when the first ear went in | WRITTEN: all 33 say the same now. |
| F116 | A007: only the United States could use the server | `ALLOWED_COUNTRIES` in `wrangler.toml` | PASSED here: Carl had the list taken out on Dec 31, so every country is open. The closed places (BLOCKED_COUNTRIES, BLOCKED_REGIONS) were left as they were; Russia and Belarus came later, F121. |
| F118 | A device that already had the app would have kept the old ear after an update | The parts are copied out once, into a folder that kept its name | WRITTEN: a new folder name, and the old folder is removed. Not run on a device. |
| F119 | A010: an AI that its company no longer offers only said that it could not answer | Every unknown refusal was one message | WRITTEN, NOT RUN in the app: it says that the AI cannot be found, on the list too, and first looks for a newer version. |
| F120 | Number 10: all voices and ears together are about 1.1 GB, too much for one app on Google Play | Everything was inside | WRITTEN, NOT RUN in the app: tools/make_packs.sh makes six packs in one loop, and one piece of code fetches what a language needs. The packing was tried with the real files. Google's part was not: its servers can't be reached from Claude's workspace. |
| F123 | In every store but Google Play the app would have been a download of more than 1 GB | Only Google Play has packs that come when they are needed. Amazon has none | WRITTEN, NOT RUN in the app: the app fetches the packs itself from CollabRater's own address, in pieces with a fingerprint each. The packing was tried with the real files. The address does not exist yet. |
| F124 | The Windows, Apple and Linux copies carried about 580 MB of ears that no part of them uses | The second ear became the default for every copy (F115), and the app's own ear is used on Android only | WRITTEN, NOT BUILT: these copies are made without any ear (EARS=0). Since F126 the Linux copy has the ears again, because it uses them now. |
| F125 | A person whose device is set to another language than the one they want had to find the switch themselves | The app took the device's language without asking | WRITTEN with a test, NOT RUN: the first page asks for the language, starting with the device's own, before any voice is downloaded. |
| F121 | Russia and Belarus were closed | Claude had said that US law asks for it. The US sanctions there are about certain people, banks and goods | PASSED here: open, as Carl decided on Dec 31. Server tests passed. |
| F122 | With the faster talk, Help and two messages were no longer true: the first AI gets the user's words while they are still being checked | The draft was written without looking at what the app says about the check | WRITTEN in 33 languages: Help says so, and the two messages say that there is no answer instead of that nothing was sent. No fluent reader has checked it. |
| F126 | Talk and voice typing were missing on Linux | Linux has no speech recognition of its own, and the app used its own ear on Android only | WRITTEN, NOT RUN in the app: `LinuxMicrophone` and `SpeechFinder` in `app/lib/linux.dart`. The app's own ear listens there in all 33 languages, and no sound leaves the computer. Tried in Claude's workspace with a copy of the finder's rules and the real English ear. Not tried with a real microphone. |
| F127 | Help, the Plans page, the opening line, the website and the terms said that the free plan has ads | The words were written for the plan with an ad company. None is connected, and the app shows no ad | WRITTEN: Carl decided on Dec 31 to take them all out. Gone in 33 languages, everywhere a user can read. |
| F128 | Someone whose account a person had blocked was first asked to pay, and only heard after the tap that paying does not open it | The server told the app only that the account is blocked, not by whom | WRITTEN, NOT RUN in the app: the app, the website and Help say so at once, and no payment is offered. Server test passed. |
| F129 | The server on a developer's own computer let only 4 people into a call, while the app and Cloudflare allow 8 | The number 4 stood a second time in `server/src/local-calls.js` | PASSED here: found and repaired by ChatGPT, with a test over 9 real connections. Without the repair the test fails. |
| F130 | Settings still said "with ads" and "no ads" after Claude had reported that the ads were out | Claude had looked for the words in two lists, and the English and German lines stand in a third place | PASSED here: gone in 33 languages. `tools/test_no_ads.py` now looks at everything a user can read, in each language. |
| F131 | On Linux, a microphone that was pulled out counted as a user who says nothing, so a talk ended without a word | The program's own end was not told apart from silence | PASSED on Linux, run 53062475167: it says that the device can't listen. What was said before still counts. ChatGPT found the second half: a program that stays open but gives no more sound would have kept the app listening until the user tapped. Now 5 seconds without any sound end it. |
| F132 | The app could not be put together, so most of its tests did not start (run 53062475167) | In `app/lib/workspace.dart` Claude gave a new function the name `_open`, which a list there already had. The reader used in the workspace sees grammar, not names used twice | PASSED, run 53063842321: the app goes together. the function is now `_openVault`. A search over all 81 Dart files finds no other name used twice in one class. |
| F133 | The call package's tests could not start (run 53062475593) | In `calls/test/calls_test.dart` a list in the pretend connection had the name `senders`, which the real connection already uses for something else | PASSED, run 53063842293: all 13 call tests, and real calls between three people. it is now `sent`. The calls themselves were not the cause. |
| F134 | A test still looked for "50-cent" on the page of a blocked account | The price became $2 and the test was not changed with it. Found by comparing what the tests look for with the app's words, before it could fail | PASSED, run 53063842321: it looks for the $2. |
| F135 | A company that answers with an empty list: the app said that this AI no longer exists | Since F119 no matching AI in the list meant "gone", also when the list had nothing in it at all | PASSED, runs 53068214290 and 53068214575: `app/lib/ai.dart` calls an empty list a broken answer. Found by the test "a damaged list of models". |
| F136 | Test of the whole setup: it found the words about keys twice | Since the shorter sign-up the page behind the window says them too. The app is right | PASSED, runs 53068214290 and 53068214575: the test looks inside the window. |
| F137 | Test of the language page: the next page did not come | The button waits for the voice, and in the tests that waiting was left over from an earlier test, whose clock had stopped. On a device there is only one clock | PASSED, runs 53068214290 and 53068214575: the test begins with a fresh voice, and also asks that the button is ready. |
| F138 | Two tests of the voice packs failed although both sides were the same | Dart does not look inside a list or a set when it compares them in round brackets | PASSED, runs 53068214290 and 53068214575: compared piece by piece. |
| F139 | The check of the whole app asked for an AI called "groq" | Groq is the company. The AI is called "gpt-oss" in the code | PASSED, runs 53068214290 and 53068214575: the right name. |
| F140 | Jamba stood in the list although its company had closed it in August 2026, and an AI found to be gone stayed in the list with a note | The list was made by hand, and the app only wrote a note beside the name | WRITTEN, NOT RUN: Jamba is out. An AI that its company no longer offers leaves the list on that device by itself, and no new chat begins with it. After 30 days it may be tried again. The call check now fails when a company says that an AI on the list is gone. |
| F141 | When an AI's answer could not be read, the user only saw that it could not answer | One message for every unknown trouble | WRITTEN, NOT RUN: in that AI's own box it says that the AI gave no clear answer, and asks for the question in other words, as Carl decided. 33 languages. |
| F142 | Bielik's company gives an answer that the app does not understand when a key is tried | Never found out. The check only kept the word "failed" | WRITTEN, NOT RUN: Carl took Bielik out of the list on Dec 31, 2026, so nobody can pick it. |
| F143 | An AI that is gone could still come back to the table: as the only AI with a key, in an empty chat made before it went, and when the keys were put at the table. Found by ChatGPT | The list left it out, but the way for when nobody else can sit did not | WRITTEN, NOT RUN: No way to a new table takes a gone AI now. ChatGPT's second check: the last fallback could still be one that is gone, and an AI that is gone kept its seat when the keys were put at the table. Both corrected. In an old chat it is asked again on purpose, because its company may have brought out a newer version. |
| F144 | A yes to one language's voice could count for another language. Found by ChatGPT | The yes was kept for the shared ear, not for the language | WRITTEN, NOT RUN: The yes is kept for one language, until it is complete. |
| F145 | A chat from a computer kept more AIs than fit on a phone. Found by ChatGPT | The limit was only checked when an AI joined | WRITTEN, NOT RUN: Checked when the app opens, when a backup comes back and when a message goes out. The leading AI stays, and the chat says who left. |
| F146 | A test copy could go on for up to ten minutes after its last day. Found by ChatGPT | It looked at the time every ten minutes | WRITTEN, NOT RUN: Everything that goes to an AI company looks at the time first, and the page closes when the day is over. |
| F147 | Removing a test copy, turning the clock back and putting it on again opened it. Found by ChatGPT | It only knew the device's own clock | WRITTEN, NOT RUN: Every answer from the internet carries the real time. When that is past the last day, the copy ends and the answer is not shown. Without internet no AI answers anyway. ChatGPT's second check: that time was forgotten when the app was closed, so it opened again. Now it is written down, and so is the moment the copy ended. Somebody who changes the program itself can still get around it, as with any program. ChatGPT's third check: one question still went out before the time was known. Now the company's own address is asked for the time first, without key or question. |
| F148 | Somebody who was signed out could not save the work after the last day. Found by ChatGPT | The button is only for the person who is signed in, and there was no way to sign in any more | WRITTEN, NOT RUN: The page offers Sign in. After that the button is there, and the app stays closed. |
| F149 | The tester guide still said one week, and Help did not say who gets ChatGPT's credits. Found by ChatGPT | The guide was older than the 60 days, and Help left out the company's conditions | WRITTEN, NOT RUN: Both corrected in 33 languages, after OpenAI's own page. When those credits are used up, the app says so and does not call it a busy moment. |
| F150 | The Android build of 324a57e was stopped by GitHub after 60 minutes, without a copy | The first pretend phone, Android 9, never finished putting the first test app on: 1.1 GB, 48 minutes without a word. Why Android stood still is not known | WRITTEN, NOT RUN: the three tests on the phone use only the ear and voice they need, as on Dec 29 when it passed. The finished copy, with everything in it, is pushed to the phone first and put on from there. A step that stands still ends by itself and shows what the phone said. Sending the copy to the phone ends by itself too, and so does every other word to the phone. Each of five steps was made to hang here on purpose, with a stand-in for the phone: each time the script ended by itself and put the voices back. |
| F151 | A device with one processor core was given three places, and the app opened there. Found by ChatGPT | The number was raised to three in place of being refused, and only the memory decided whether the app can run | WRITTEN, NOT RUN: memory and processor both decide. What can't seat three can't run the app, as Carl decided. The message and Help name both, in 33 languages. |
| F152 | A saved key for Bielik or Jamba would have kept them at the table after they were taken out. Found by ChatGPT | They were only taken out of the list | WRITTEN, NOT RUN: their keys are dropped when the work is opened or the keys are unlocked, and they leave old chats and chats from a backup. What they said stays. |
| F153 | The plans page in the app and on the website still said 3 AIs free and no end when paid, after Carl had ended that. Found by Claude, reading the whole draft line by line. ChatGPT had passed over it too | The numbers were written in the page itself, and nobody looked there when the limit changed | WRITTEN, NOT RUN: the app shows this device's own number for both plans, and the website no longer compares it. |
| F154 | Help said that the 20 messages a day count only for the limited free AIs. The app counts every message, with the user's own key too | F51 changed the count and nobody changed this line of Help. Claude told Carl the same wrong thing | WRITTEN, NOT RUN: the line is right in all 33 languages. The limits and the count did not change. A test looks at the line. |
| F155 | When the 20 messages or the 10 hours were used up, the app offered "Add your own key". Those messages count too, so it led nowhere. Found by Claude, reading the whole main screen | The button was from before F51 | WRITTEN, NOT RUN: the button is gone there, and the words in all 33 languages say when it starts again or to see the plans. |
| F156 | With the real server, its count would have replaced the app's count every minute. It never sees messages with the user's own key, so those would have been forgotten, and the 20 would not have held. Found by Claude, reading the server | The app took over the server's number as it was | WRITTEN. Server test passed here, app test NOT RUN: the app keeps the number of messages with own keys apart, adds it to the server's count, and tells the server the number, never the words. On a second device the app does not know about the first one's own-key messages. |
| F157 | In a test copy, when the question about the time failed, the question to the AI went out all the same. An AI on the user's own computer was never asked about the time. So a copy that was put on again with the clock turned back could still be used after its 60 days. Carl said that it was not fixed, and he was right | F147 was only a part: no answer about the time counted as good | WRITTEN, NOT RUN: nothing goes to any AI before the internet has said what day it is. If the company does not say it, a second address is asked, and without an answer nothing goes out. ChatGPT's next check: the time stood still while the app was running, so somebody who turned the clock back then won more days. ChatGPT wrote the correction: the time goes on by itself, and after ten minutes the internet is asked again. Claude changed three things in it. It threw away the time of an address that points elsewhere, and the second address does just that, so an AI on the user's own computer would never have answered. A company whose clock is 30 seconds fast would have locked out all others. And on Android the running time stands still while the device sleeps, so now the internet is asked again after that. ChatGPT's check after that: one company whose clock is far ahead would have ended a copy too early, and normal answers could set the time. Now only two fixed addresses of two companies and, where one can't be reached, the AI company's own say the time, and a time far from the expected one counts only when two agree. Normal answers never set it. That the app is told when it comes back has a test of its own. That Android tells it so after real sleep needs a real device; without that, the time is asked for again after ten minutes of use at the latest. ChatGPT's last check: near midnight of the last day a clock only four minutes fast still ended a copy, and normal answers could put off the check for ever. Now a time near the end needs two addresses, the earlier one counts, and normal answers count for nothing. Found by Claude on the way: a fast clock from hours before could still have done the same, so the time of a single address ends nothing by itself. |

F98 measured with the app's own voice and ear, on this computer, not a tablet. "How many miles is it from Nashville to Atlanta?":

| Steps | Speed | Wrong |
| --- | --- | --- |
| 5 (the app's) | 1.05 (the app's) | 5 of 145 |
| 6 | 1.05 | 4 of 145 |
| 7 | 1.05 | 5 of 145 |
| 8 | 1.05 | 2 of 295 |
| 5 | 1.0 | 4 of 200 |
| 5 | 0.95 | 1 of 150 |

20 other sentences, each in ten voices: 5 steps 10 of 200 wrong, 8 steps 10 of 200 wrong, 5 steps at normal speed 8 of 200 wrong. So the voice's setting was not changed. "in Tennessee" was the hardest. Real people into a real microphone were not tested.
