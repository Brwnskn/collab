# The proof for every failure
Written by tools/check_proof.py from records/failure_proof.txt and from real test results. Do not change it by hand.

194 failures:
- 160 PROVEN for exactly these files: every test named passed now.
- 0 PROVEN FOR AN OLDER VERSION only: every test named passed, but the app was changed after that.
- 6 NOT PROVEN: at least one test named has not run, was skipped or failed.
- 25 WITHOUT an automatic test.
- 3 OPEN: not solved yet, whatever their tests say.

Server tests: 84 of 84 passed, run by this program on Jan 01, 2027, server files 424be2ba6a664e60.
App tests: 382 passed, 7 skipped, 0 failed. 382 of the passed ones are named in the log, and only those count here. GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab, app files 0b2bbc89e87a57d6. The app files here are 0b2bbc89e87a57d6, the same.
A proof shows what a test looks at. "Still needed" is what no test can show. What each failure is, and its status, stands in FAILURE_REGISTER.md.

## F01: PROVEN
- **How to see it:** Run the server tests on Node 22.16.
- **Cause:** Numbered database values are not read the same way by every version of Node.
- **Files:** server/src/sqlite.js
- **Test results:**
  - All 84 server tests: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F02: PROVEN
- **How to see it:** Run the server tests.
- **Cause:** The same cause as F01.
- **Files:** server/src/sqlite.js
- **Test results:**
  - All 84 server tests: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F03: PROVEN
- **How to see it:** Set the language to Russian and ask for a sign-in code.
- **Cause:** Only two languages had emails at first.
- **Files:** server/src/mail-words.js, tools/languages/ru.txt
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - “the email about an unused account is written in every language, with a date” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** A fluent reader.

## F04: PROVEN
- **How to see it:** The same in any other language.
- **Cause:** As F03.
- **Files:** server/src/mail-words.js
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - “the email about an unused account is written in every language, with a date” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F05: PROVEN
- **How to see it:** Set the app to Russian and open every page.
- **Cause:** The words had not all been written yet.
- **Files:** tools/languages/ru.txt, tools/help/ru.txt, tools/terms/ru.txt
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - “sign-in screens on a small phone, in every language, light and dark” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A fluent reader.

## F06: PROVEN
- **How to see it:** The same in each European language.
- **Cause:** As F05.
- **Files:** tools/make_languages.py
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - “sign-in screens on a small phone, in every language, light and dark” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Fluent readers.

## F07: PROVEN
- **How to see it:** The same in Turkish.
- **Cause:** As F05.
- **Files:** tools/languages/tr.txt
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** A fluent reader.

## F08: PROVEN
- **How to see it:** The same in Ukrainian.
- **Cause:** As F05.
- **Files:** tools/languages/uk.txt
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** A fluent reader.

## F09: PROVEN
- **How to see it:** The same in each Asian language.
- **Cause:** As F05.
- **Files:** tools/languages/hi.txt, tools/languages/bn.txt, tools/languages/ja.txt, tools/languages/zh.txt, tools/languages/zh_Hant.txt
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - “every language can be picked, and Chinese in both kinds of writing” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Fluent readers.

## F10: PROVEN
- **How to see it:** Set another language and open the writing editor.
- **Cause:** The editor's own buttons came from a part that knows fewer languages.
- **Files:** app/lib/editor_words.dart
- **Test results:**
  - “the writing editor names its buttons in every language” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Fluent readers.

## F11: PROVEN
- **How to see it:** Open Help in any language.
- **Cause:** Help was written in English and German first.
- **Files:** app/lib/help_words.dart, tools/make_help.py
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - “has every topic once, 100 tips, and search finds what people type” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Fluent readers.

## F12: PROVEN
- **How to see it:** Install on a device set to German.
- **Cause:** No fault is written down. It was on the list because the test for it had not run yet (first list, Dec 28, 2026).
- **Files:** app/lib/app.dart, app/lib/languages.dart
- **Test results:**
  - “a new person sees the first page in the language of the device, before any email is asked for” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a device in a language the app does not have gets English” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F13: PROVEN
- **How to see it:** An AI company sends half an answer or nonsense.
- **Cause:** The app and the server believed that every answer is whole.
- **Files:** app/lib/ai.dart, server/src/relay.js
- **Test results:**
  - “a damaged answer is a message to the user, never a crash” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a broken answer from an AI company ends as a plain refusal, and the server carries on” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F14: PROVEN
- **How to see it:** Ask a question while an AI company is busy.
- **Cause:** The app asked only once.
- **Files:** app/lib/ai.dart
- **Test results:**
  - “a busy AI is asked again by itself, and then answers” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “it stops trying when the time is up, and says so” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a wrong key, an empty account and a used-up day are not asked again” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “Stop ends the waiting at once” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F15: PROVEN
- **How to see it:** Let an AI fail and look for another one.
- **Cause:** There was no button for it.
- **Files:** app/lib/bots.dart, app/lib/workspace.dart
- **Test results:**
  - “an AI that fails offers Replace, and asks if you are sure before anyone takes over” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “no AI takes over by itself, also on the paid plan” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F16: PROVEN
- **How to see it:** Open the keys, the plans, the bots and Replace.
- **Cause:** The notices were missing in some places.
- **Files:** app/lib/panels.dart, app/lib/bots.dart
- **Test results:**
  - “the plans page picks nothing for you, says nothing of ads, and paying opens the plan” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Somebody reads each notice.

## F17: PROVEN
- **How to see it:** Accept the terms, then look at what the server keeps.
- **Cause:** Only the device kept it.
- **Files:** server/src/app.js, app/lib/app.dart
- **Test results:**
  - “the server keeps which terms were accepted and when, and forgets it with the account” in `server/test/signin.test.js`: PASSED now, on exactly these files
  - “an adult signs up, reaches the chat, signs out and back in, and deletes the account” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “someone else on the same device is asked for the terms too” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F18: PROVEN
- **How to see it:** Tap the plus button and open every tool.
- **Cause:** Not every tool had been opened by a test.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “the plus button has every tool, at ${size.width.toInt()} wide” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Pictures with a real company.

## F19: PROVEN
- **How to see it:** Buy the plan in a store.
- **Cause:** The stores were not connected.
- **Files:** server/src/stores.js, app/lib/pay.dart, app/platform/windows/windows_help.cpp
- **Test results:**
  - “app stores: checked with the store, one purchase per account” in `server/test/billing.test.js`: PASSED now, on exactly these files
  - “a purchase counts only for the account that made it, and only once” in `server/test/stores.test.js`: PASSED now, on exactly these files
  - “Apple: buying, restoring, grace, payment trouble and money back” in `server/test/stores.test.js`: PASSED now, on exactly these files
  - “Microsoft: the ticket, the purchase, and renewals and refunds found by looking again” in `server/test/stores.test.js`: PASSED now, on exactly these files
  - “the plan opens only after the server has checked the purchase, and only then is the store told” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Store accounts and a real purchase.

## F20: PROVEN
- **How to see it:** Make a backup on one device, change something on both, and bring it back on the other.
- **Cause:** Things with a known number were skipped, parts were added before all was read, only the amount was compared, and scheduled items and finances were never read back.
- **Files:** app/lib/workspace.dart, app/lib/vault.dart
- **Test results:**
  - “a chat that went on elsewhere brings its new messages, and nothing comes twice” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a document changed on both devices is kept twice, once” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a damaged part brings back nothing at all, and a newer kind of backup is refused” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a backup brings back what is scheduled and the finances, and both count as something new” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “same-length attachment edits trigger automatic backups in every chat and project” in `app/test/backup_attachment_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “when everything was deleted, the last automatic backup stays” in `app/test/backup_attachment_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Two real devices.

## F21: PROVEN
- **How to see it:** Tap Talk on each kind of device and let a long answer be read.
- **Cause:** Two-way talk was written for Android only, Android refuses more than 4,000 letters at once, and signs were read out like words.
- **Files:** app/lib/speech.dart, app/platform/windows/windows_help.cpp, app/platform/apple/Ear.swift
- **Test results:**
  - “answers are read the way they should sound, in pieces a phone accepts” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a long answer is read to the end, Stop ends it, and a broken voice loses nothing” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “when the microphone is not allowed, Talk ends and says why” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real microphone and speaker.

## F22: PROVEN
- **How to see it:** Replace an AI in the middle of a chat.
- **Cause:** No fault is written down. It was on the list as something that had to be tested (first list, Dec 28, 2026).
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “replacing an AI keeps its place, job and lead, and says when history was cut” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “LIST-81 the AI that takes a place knows the whole conversation, and the text stays with the AI and the table” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F23: PROVEN
- **How to see it:** Open the terms and the privacy statement in each language.
- **Cause:** They were in English and German only.
- **Files:** app/lib/terms_words.dart, tools/make_terms.py
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - “LIST-29 LIST-31 the website is indigo and links to the terms and the privacy statement” in `server/test/signin.test.js`: PASSED now, on exactly these files
- **Still needed:** Fluent readers and a lawyer.

## F24: PROVEN
- **How to see it:** Take one word out of a language file and run the check.
- **Cause:** There was no check.
- **Files:** tools/check_languages.py
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - `tools/test_preflight_repairs.py`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F25: PROVEN
- **How to see it:** Read how many free hours there are.
- **Cause:** The words still had an older number.
- **Files:** tools/words.txt
- **Test results:**
  - “free stops at 20 messages a day and 10 hours a week, and paid does not” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F26: PROVEN
- **How to see it:** Read a long chat, then start a new one.
- **Cause:** Not known. It was fixed before the first saved version of the code, and nobody wrote the cause down.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “F26 a new chat after a long one opens at its start, without an error” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F27: PROVEN
- **How to see it:** Sign up and look for a card.
- **Cause:** An earlier rule asked for one.
- **Files:** app/lib/session.dart
- **Test results:**
  - “an adult signs up, reaches the chat, signs out and back in, and deletes the account” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an adult signs up, signs out and signs back in” in `server/test/signin.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F28: PROVEN
- **How to see it:** Open the website in another language.
- **Cause:** The website had its own words, in English only.
- **Files:** tools/make_web.py, server/public/site.css
- **Test results:**
  - “LIST-29 LIST-31 the website is indigo and links to the terms and the privacy statement” in `server/test/signin.test.js`: PASSED now, on exactly these files
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F29: PROVEN
- **How to see it:** Run the app tests on a Mac.
- **Cause:** The fonts for PDF files are added after the tests run, and the test allowed for that on Linux only.
- **Files:** app/lib/export.dart
- **Test results:**
  - “Word and PDF files are real, and Word files read back” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F30: NO AUTOMATIC TEST
- **How to see it:** Make the files for Google's test phones.
- **Cause:** Two test helpers asked for different versions.
- **Files:** tools/make_android.sh, tools/phone_test_files.sh
- **Test results:** none.
- **Still needed:** The whole step runs in the next build.

## F31: PROVEN
- **How to see it:** Install the test copy anew and tap "I already have an account".
- **Cause:** A new copy knew no account, so it sent no code.
- **Files:** app/lib/api.dart
- **Test results:**
  - “after a new install, someone who already has an account still gets a practice code” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Carl on his tablet.

## F32: NO AUTOMATIC TEST
- **How to see it:** Compare the blue on the icon with the blue in the app.
- **Cause:** Not known. Carl has not said yet which blue he means.
- **Files:** None.
- **Test results:** none.
- **Still needed:** Carl shows where.

## F33: PROVEN
- **How to see it:** Hold a tablet upright and open a chat.
- **Cause:** The table only showed on screens at least 1080 wide.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “a tablet shows the Round Table with the user in the middle, ${size.width.toInt()} by ${size.height.toInt()}” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “on a big screen the user sits in the middle of the table, with a face for each AI” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Carl on his tablet.

## F34: NOT PROVEN
- **How to see it:** Compare the home page with the approved picture.
- **Cause:** The page was built from words and not from the picture.
- **Files:** app/lib/screen.dart, app/lib/windows.dart
- **Test results:**
  - “home ${size.width.toInt()} by ${size.height.toInt()}” in `app/test/widget_test.dart`: SKIPPED in the last run, so it proves nothing
- **Still needed:** Carl's eyes.

## F35: PROVEN
- **How to see it:** Look for the list of AIs to add.
- **Cause:** The list was not built.
- **Files:** app/lib/ai.dart, app/lib/panels.dart
- **Test results:**
  - “LIST-63 LIST-64 LIST-67 one free and one paid list by region, and no AI is on both” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an AI joins the table with its key, and one key opens the others of that company” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Real keys.

## F36: PROVEN
- **How to see it:** Tap the microphone on Android.
- **Cause:** The app used Android's own listener, which is Google's.
- **Files:** app/lib/voice.dart, app/platform/android/kotlin/MainActivity.kt
- **Test results:**
  - “the ear hears every word: $said” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “understands $tag without a key” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Carl talks to it.

## F37: PROVEN
- **How to see it:** Look for the Talk button.
- **Cause:** Talk was only behind the microphone button.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “Talk sends what is heard and listens again, at ${size.width.toInt()} wide” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a spoken conversation goes back and forth until the user is quiet or ends it” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Carl uses it.

## F38: PROVEN
- **How to see it:** Ask for tomorrow's weather.
- **Cause:** Google's free key has no web search, and the app did not say so.
- **Files:** app/lib/ai.dart, app/lib/workspace.dart
- **Test results:**
  - “live facts: the search tool goes with the question, and a key without search still gets an answer” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real key.

## F39: PROVEN
- **How to see it:** Ask several questions on a free key.
- **Cause:** Hidden requests used up the free limit.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “when one free key is used up, another AI does the safety check” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Real keys.

## F40: PROVEN
- **How to see it:** Let the first AI at the table fail.
- **Cause:** The others waited for the lead AI.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “when the lead can not answer, the next AI at the table does” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “stop works, and one AI failing does not stop the others” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F41: PROVEN
- **How to see it:** Talk and count the seconds until the answer.
- **Cause:** Quiet time, answer, safety check and voice came one after the other.
- **Files:** app/lib/workspace.dart, app/lib/speech.dart
- **Test results:**
  - “in a talk the first sentence is checked and handed over while the rest is still being checked” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the clock counts from the moment the user stopped speaking” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real talk with a clock.

## F42: PROVEN
- **How to see it:** Add a key of an account without credit.
- **Cause:** The key was only tried at the first question.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “an AI without credit says so when its key is added, not at the table” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real account without credit.

## F43: NOT PROVEN
- **How to see it:** Look at the home page of the free plan.
- **Cause:** A made-up ad stood where a real one was planned.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “home ${size.width.toInt()} by ${size.height.toInt()}” in `app/test/widget_test.dart`: SKIPPED in the last run, so it proves nothing
- **Still needed:** Carl decides about ads. Help still says that the free plan has them.

## F44: PROVEN
- **How to see it:** Give the app to somebody who has never seen it.
- **Cause:** Too many pages and too much to read before the first question.
- **Files:** app/lib/app.dart, app/lib/setup.dart
- **Test results:**
  - “a new user goes through the whole setup on a small phone, in every language” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A person who has never seen it.

## F45: PROVEN
- **How to see it:** Set another language and look for English words.
- **Cause:** New words were written in English and German first.
- **Files:** tools/make_languages.py
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F46: PROVEN
- **How to see it:** Count the pages before the first chat.
- **Cause:** Email, age, welcome and five setup steps each had a page. 12 in all.
- **Files:** app/lib/app.dart, app/lib/session.dart, app/lib/setup.dart
- **Test results:**
  - “an adult signs up, reaches the chat, signs out and back in, and deletes the account” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a new user goes through the whole setup on a small phone, in every language” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F47: PROVEN
- **How to see it:** Add a newer AI and look at its face.
- **Cause:** The faces were made for the first AIs only.
- **Files:** tools/make_faces.py, app/lib/windows.dart
- **Test results:**
  - “LIST-21 every AI has a face” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F48: NO AUTOMATIC TEST
- **How to see it:** Sign up in the test copy and wait for an email.
- **Cause:** There is no real server, email service or store account yet.
- **Files:** server/src/worker.js, server/src/email.js
- **Test results:** none.
- **Still needed:** The real server, an email service and store accounts.

## F49: PROVEN
- **How to see it:** Let an answer be read on Android.
- **Cause:** The app used the voice of the device.
- **Files:** app/lib/voice.dart, app/lib/speech.dart
- **Test results:**
  - “answers are spoken in CollabRater\'s own voice, and the device reads on only where that stops” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the voice goes to a key the user has, and never in a language that company does not know” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Carl listens to it.

## F50: PROVEN
- **How to see it:** Turn off the internet and all keys, then let the app speak.
- **Cause:** No voice was inside the app.
- **Files:** app/lib/voice.dart, tools/get_voice.sh
- **Test results:**
  - “speaks $language” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the ear hears every word: $said” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A device, and the reading of all voices by people.

## F51: PROVEN
- **How to see it:** Send three messages on your own key and look at the number left.
- **Cause:** Messages on own keys were not counted.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “the box says which one is running out” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Carl looks at the number.

## F52: PROVEN
- **How to see it:** Sign out and sign in as someone else.
- **Cause:** All chats on a device were in one file.
- **Files:** app/lib/workspace.dart, app/lib/main.dart
- **Test results:**
  - “LIST-27 another person on the same device never sees the chats” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F53: PROVEN
- **How to see it:** Put a ninth AI at the table on the paid plan.
- **Cause:** The number of seats was fixed at 8.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “LIST-28 the device decides how many AIs fit at the table, and the plan does not” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F54: PROVEN
- **How to see it:** Compare the icon on Apple devices and the website with the Android icon.
- **Cause:** They were made before the color was changed.
- **Files:** server/public/site.css, tools/make_apple.py
- **Test results:**
  - “LIST-29 LIST-31 the website is indigo and links to the terms and the privacy statement” in `server/test/signin.test.js`: PASSED now, on exactly these files
- **Still needed:** The Apple icon has to be seen on a device.

## F55: PROVEN
- **How to see it:** Scroll to the end of the website.
- **Cause:** The pages were made after the website.
- **Files:** server/public/index.html
- **Test results:**
  - “LIST-29 LIST-31 the website is indigo and links to the terms and the privacy statement” in `server/test/signin.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F56: PROVEN
- **How to see it:** Read the safety notice.
- **Cause:** The notice was written before it was decided that no words are kept.
- **Files:** tools/words.txt
- **Test results:**
  - “LIST-32 the safety notice says that no words are kept” in `server/test/signin.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F57: PROVEN
- **How to see it:** Be on the waiting list and try to delete the account.
- **Cause:** Deleting needed a sign-in, which a waiting person does not have.
- **Files:** server/src/app.js, app/lib/app.dart
- **Test results:**
  - “someone who waits can delete the account, and a blocked one cannot” in `server/test/signin.test.js`: PASSED now, on exactly these files
- **Still needed:** A blocked person first confirms the email.

## F58: OPEN, NOT SOLVED
- **How to see it:** Change the app so that it leaves out the check, and use the built-in AIs.
- **Cause:** The server cannot see whether the checked words are the ones that are sent.
- **Files:** server/src/app.js
- **Test results:**
  - “no sign-in, no turn, someone else’s turn and a used-up turn are all refused” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** OPEN. The checked words are not compared yet.

## F59: OPEN, NOT SOLVED
- **How to see it:** Unblock an account on the real server.
- **Cause:** No card company is connected for it.
- **Files:** server/src/app.js
- **Test results:**
  - “someone who says they are under 18 is blocked, then unblocked by email and 2 dollars” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** OPEN on the real server. It works with a pretend card.

## F60: PROVEN
- **How to see it:** Send a file, chat a while, then ask about it.
- **Cause:** A file went along with its own message only.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “LIST-36 the AIs still know a file from earlier in the chat” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F61: PROVEN
- **How to see it:** Open a chat with 500 messages.
- **Cause:** Every message was drawn again each time.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “LIST-37 a very long chat draws only its newest messages” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Speed on an old phone.

## F62: NO AUTOMATIC TEST
- **How to see it:** Make two builds on different days.
- **Cause:** The builds took the newest parts of that day.
- **Files:** app/pubspec.lock, codemagic.yaml
- **Test results:** none.
- **Still needed:** Two builds have to be compared.

## F63: PROVEN
- **How to see it:** Look for scheduled items, finances and GIFs.
- **Cause:** They were not built.
- **Files:** app/lib/planner.dart, app/lib/gallery.dart
- **Test results:**
  - “LIST-23 a scheduled item is done at its time, also after the app was closed” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “LIST-24 personal finances add up, and no AI gets them” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “common board and public GIF search never include private attachments” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F64: NO AUTOMATIC TEST
- **How to see it:** Look for the four records.
- **Cause:** They were never made.
- **Files:** records/TEST_RESULTS.md, records/CHANGELOG.md, records/RELEASE_CHECKLIST.md, records/KNOWN_LIMITATIONS.md
- **Test results:** none.
- **Still needed:** Nothing that is known.

## F65: NO AUTOMATIC TEST
- **How to see it:** Pick a number on this list and look for cause and proof.
- **Cause:** Most entries had one short sentence.
- **Files:** records/failure_proof.txt, tools/check_proof.py, tools/record_app_run.py, tools/test_check_proof.py
- **Test results:** none.
- **Still needed:** tools/test_check_proof.py breaks things on purpose and looks whether the check notices. It is not run from here, because it runs this check itself.

## F66: NO AUTOMATIC TEST
- **How to see it:** Add an AI from the field and make a bot for it.
- **Cause:** The bots looked for AIs in the older list only.
- **Files:** app/lib/bots.dart, app/lib/team.dart
- **Test results:** none.
- **Still needed:** No test with its own name was found in this search.

## F67: PROVEN
- **How to see it:** Tap Replace and look for an AI from the field.
- **Cause:** As F66.
- **Files:** app/lib/bots.dart
- **Test results:**
  - “an AI that fails offers Replace, and asks if you are sure before anyone takes over” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A try with an AI from the field.

## F68: PROVEN
- **How to see it:** Let an AI from the field hand out the jobs.
- **Cause:** As F66.
- **Files:** app/lib/screen.dart, app/lib/team.dart
- **Test results:**
  - “the dispatcher asks twice, waits for a yes, and the filter checks the work” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F69: PROVEN
- **How to see it:** Tap the microphone, speak, and tap again.
- **Cause:** The second tap stopped the listener and threw its words away.
- **Files:** app/lib/screen.dart, app/platform/apple/Ear.swift
- **Test results:**
  - “a second tap on the microphone keeps what was said” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real microphone.

## F70: NOT PROVEN
- **How to see it:** Open a test copy.
- **Cause:** The test tools had a yellow bar on every page.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “home ${size.width.toInt()} by ${size.height.toInt()}” in `app/test/widget_test.dart`: SKIPPED in the last run, so it proves nothing
- **Still needed:** A new run of the app’s tests.

## F71: NOT PROVEN
- **How to see it:** Compare the home page with the approved picture, part by part.
- **Cause:** As F34.
- **Files:** app/lib/screen.dart, app/lib/windows.dart
- **Test results:**
  - “home ${size.width.toInt()} by ${size.height.toInt()}” in `app/test/widget_test.dart`: SKIPPED in the last run, so it proves nothing
- **Still needed:** Carl's yes.

## F72: NOT PROVEN
- **How to see it:** Hold a tablet sideways.
- **Cause:** The three parts started at 1240 wide.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “home ${size.width.toInt()} by ${size.height.toInt()}” in `app/test/widget_test.dart`: SKIPPED in the last run, so it proves nothing
- **Still needed:** A new run of the app’s tests.

## F73: PROVEN
- **How to see it:** Look for the AIs of one region.
- **Cause:** There was one long list.
- **Files:** app/lib/panels.dart
- **Test results:**
  - “South America has its own AI, and a region without one does not show” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F74: PROVEN
- **How to see it:** Follow Help step by step.
- **Cause:** Help was not changed when the app was.
- **Files:** tools/help/en.txt, tools/check_help_buttons.py
- **Test results:**
  - `tools/check_help_buttons.py`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F75: PROVEN
- **How to see it:** Turn off all keys and talk to the app on Android.
- **Cause:** As F50.
- **Files:** app/lib/voice.dart
- **Test results:**
  - “the ear hears every word: $said” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “speaks $language” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “understands $tag without a key” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A person on a tablet.

## F76: PROVEN
- **How to see it:** Look for the length of the wait.
- **Cause:** Nothing measured it.
- **Files:** app/lib/speech.dart, app/lib/panels.dart
- **Test results:**
  - “the first sound counts from when it is heard, not from when the player is asked” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real talk.

## F77: OPEN, NOT SOLVED
- **How to see it:** Read our terms for the limits that the voice's license asks for.
- **Cause:** The license was read after the terms were written.
- **Files:** tools/terms/en.txt
- **Test results:** none.
- **Still needed:** OPEN. Needed before the app is sold.

## F78: PROVEN
- **How to see it:** Compare what was said with what the installed copy does.
- **Cause:** "Done" was said about the code and not about the app. The copy was older than every fix.
- **Files:** app/lib/tester.dart, records/TEST_RESULTS.md
- **Test results:**
  - `tools/check_list.py`: PASSED now, on exactly these files
- **Still needed:** Carl decides with a new copy.

## F79: NO AUTOMATIC TEST
- **How to see it:** Look at the name of the file and the number in the app.
- **Cause:** Every copy had the same name and number.
- **Files:** app/lib/tester.dart, app/lib/screen.dart, codemagic.yaml
- **Test results:** none.
- **Still needed:** The next build shows it.

## F80: NO AUTOMATIC TEST
- **How to see it:** On Android 9, open a video's sound in the mixer.
- **Cause:** The system reports 45,158 samples of silence at the start where there are about 2,000.
- **Files:** app/platform/android/kotlin/MainActivity.kt
- **Test results:** none.
- **Still needed:** A sound was tried on a pretend phone with Android 9, Dec 29. No real phone.

## F81: NO AUTOMATIC TEST
- **How to see it:** Read the build files.
- **Cause:** They pointed to names that can change, not to exact versions.
- **Files:** .github/workflows/app-checks.yml
- **Test results:** none.
- **Still needed:** A run of each build.

## F82: PROVEN
- **How to see it:** Stop a server test in the middle.
- **Cause:** Nothing closed the server afterwards.
- **Files:** tools/check_live_server.sh
- **Test results:**
  - `tools/test_preflight_repairs.py`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F83: PROVEN
- **How to see it:** Start a practice copy with KEYS=false and close it.
- **Cause:** The switch chose the keys but not the place where things are kept.
- **Files:** app/lib/storage_policy.dart
- **Test results:**
  - “KEYS=false cannot persist keys or workspace” in `app/test/storage_policy_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F84: PROVEN
- **How to see it:** Run tests on a device that also has a practice copy.
- **Cause:** Both used the same names.
- **Files:** app/lib/storage_policy.dart
- **Test results:**
  - “independent internal fixture runs cannot see one another or normal practice” in `app/test/storage_policy_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an update keeps the chats and keys an earlier copy saved” in `app/test/storage_policy_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Carl decides about old practice work, see F94.

## F85: PROVEN
- **How to see it:** Run the Windows check twice.
- **Cause:** It removed a whole folder that others use too.
- **Files:** app/lib/storage_policy.dart, .github/workflows/device-checks.yml
- **Test results:**
  - “independent internal fixture runs cannot see one another or normal practice” in `app/test/storage_policy_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A run on Windows.

## F86: PROVEN
- **How to see it:** Put a broken bracket into a language file.
- **Cause:** The check read brackets too loosely.
- **Files:** tools/check_languages.py
- **Test results:**
  - `tools/test_preflight_repairs.py`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F87: PROVEN
- **How to see it:** Run the language check from another folder.
- **Cause:** It looked for its files where it was started.
- **Files:** tools/check_languages.py
- **Test results:**
  - `tools/test_preflight_repairs.py`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F88: NO AUTOMATIC TEST
- **How to see it:** Look at the name inside a finished Android file.
- **Cause:** Nobody compared it.
- **Files:** .github/workflows/android-test-copy.yml
- **Test results:** none.
- **Still needed:** An Android build.

## F89: NO AUTOMATIC TEST
- **How to see it:** Follow how a finished copy is handed over.
- **Cause:** It was put on a branch without being looked at first.
- **Files:** .github/workflows/android-test-copy.yml, .github/workflows/windows-test-copy.yml
- **Test results:** none.
- **Still needed:** A build on each.

## F90: NO AUTOMATIC TEST
- **How to see it:** Look for the pictures after a failed check.
- **Cause:** They were not kept.
- **Files:** .github/workflows/device-checks.yml
- **Test results:** none.
- **Still needed:** A run.

## F91: NO AUTOMATIC TEST
- **How to see it:** Let a build fail and look at what repairs itself.
- **Cause:** A job could change the code by itself, and it waited for names that do not exist.
- **Files:** .github/workflows/ci-triage.yml
- **Test results:** none.
- **Still needed:** It is off until Carl turns it on.

## F92: NO AUTOMATIC TEST
- **How to see it:** Push to a branch that builds.
- **Cause:** A push alone started a build.
- **Files:** .github/workflows/app-checks.yml
- **Test results:** none.
- **Still needed:** Carl's settings on GitHub.

## F93: NO AUTOMATIC TEST
- **How to see it:** Run the system test without internet.
- **Cause:** It asked the real companies.
- **Files:** app/integration_test/system_test.dart, app/test_live/companies_test.dart
- **Test results:** none.
- **Still needed:** A run on GitHub.

## F94: PROVEN
- **How to see it:** Update a practice copy that has chats in it.
- **Cause:** See F84.
- **Files:** app/lib/storage_policy.dart
- **Test results:**
  - “an update keeps the chats and keys an earlier copy saved” in `app/test/storage_policy_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Carl decides.

## F95: PROVEN
- **How to see it:** On a screen 360 wide, open a folder in the menu and wait.
- **Cause:** The test's own finger moved ten pixels, which counts as a tap.
- **Files:** app/test/widget_test.dart
- **Test results:**
  - “one is open at a time, and the AIs come back, ${size.width.toInt()} wide” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F96: PROVEN
- **How to see it:** Scroll far down in a folder and wait.
- **Cause:** The menu kept its place.
- **Files:** app/lib/screen.dart
- **Test results:**
  - “one is open at a time, and the AIs come back, ${size.width.toInt()} wide” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A phone.

## F97: PROVEN
- **How to see it:** Copy a chat in each of the three ways.
- **Cause:** The test tapped More twice.
- **Files:** app/test/widget_test.dart, app/lib/ui.dart
- **Test results:**
  - “a chat can be copied three ways, and its pictures show in the Gallery” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Saving on a device.

## F98: PROVEN
- **How to see it:** Let the voice say "to Atlanta" and let the ear hear it.
- **Cause:** The voice is a little different each time, and the small ear gets little words wrong.
- **Files:** app/lib/voice.dart, tools/get_voice.sh
- **Test results:**
  - “the ear hears every word: $said” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F99: PROVEN
- **How to see it:** Let one language fail and look for the others.
- **Cause:** All languages were in one test.
- **Files:** app/test/voice_test.dart
- **Test results:**
  - “speaks $language” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F100: PROVEN
- **How to see it:** Run the voice tests.
- **Cause:** Claude gave a time limit to a part that takes none, so the file could not be read.
- **Files:** app/test/voice_test.dart
- **Test results:**
  - “silence is no word” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F101: PROVEN
- **How to see it:** Let the safety check fail and look at the answer.
- **Cause:** One check came after all the AIs had finished, and every failure counted as good.
- **Files:** app/lib/workspace.dart, app/lib/team.dart, app/lib/relay.dart
- **Test results:**
  - “nobody sees or hears an answer before it is checked” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an answer nobody can check stays hidden, and can be checked again” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an answer that breaks the rules never reaches the next AI” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F102: NO AUTOMATIC TEST
- **How to see it:** Let a check fail while a Codemagic copy is made.
- **Cause:** Carl wants to look at the copy, so this stays.
- **Files:** codemagic.yaml
- **Test results:** none.
- **Still needed:** Nothing. Carl decided it.

## F103: PROVEN
- **How to see it:** Start the real server without its address.
- **Cause:** Nothing looked at these settings.
- **Files:** server/src/config.js
- **Test results:**
  - “the real server does not sell without its own address and an owner” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F104: NO AUTOMATIC TEST
- **How to see it:** Make a store version and look at its signature.
- **Cause:** Flutter signs with the test key unless told otherwise.
- **Files:** tools/make_android.sh
- **Test results:** none.
- **Still needed:** Tried Dec 30 with a stand-in for Android's parts. No real store version was made.

## F105: PROVEN
- **How to see it:** Give the list check an empty list.
- **Cause:** It divided by the number of lines.
- **Files:** tools/check_list.py
- **Test results:**
  - `tools/check_list.py`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F106: PROVEN
- **How to see it:** Tap Stop while an answer is being written.
- **Cause:** A stopped check counted as a failed one. Claude's mistake in F101.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “an answer the user stops leaves no false message about the safety check” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F107: PROVEN
- **How to see it:** Let the safety check hang.
- **Cause:** The last AI kept trying as long as for an answer.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “the user waits for a check that does not work once, and not again for every answer” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F108: PROVEN
- **How to see it:** Talk while no AI can answer.
- **Cause:** The talk ended when there was nothing to read.
- **Files:** app/lib/workspace.dart, app/lib/screen.dart
- **Test results:**
  - “in a talk nobody ends without a word: an AI says why there is no answer” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F109: PROVEN
- **How to see it:** Have one AI at the table and let it fail.
- **Cause:** One sentence was used for every case.
- **Files:** tools/words.txt
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F110: PROVEN
- **How to see it:** On Windows, let an answer be read faster.
- **Cause:** The player was made faster, and with it the voice got higher.
- **Files:** app/lib/desktop_voice.dart
- **Test results:**
  - “faster and slower change how long it speaks” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Somebody listens on a computer.

## F111: PROVEN
- **How to see it:** Ask for the most rounds, then use four tools.
- **Cause:** Each answer now takes a check as well.
- **Files:** server/src/relay.js, server/src/app.js
- **Test results:**
  - “no sign-in, no turn, someone else’s turn and a used-up turn are all refused” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F112: PROVEN
- **How to see it:** Read Help about AIs with a free key.
- **Cause:** Only the list was changed when Groq shut Compound down.
- **Files:** app/lib/ai.dart, tools/help/en.txt
- **Test results:**
  - “LIST-63 LIST-64 LIST-67 one free and one paid list by region, and no AI is on both” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F113: PROVEN
- **How to see it:** Look at the time of the first sound.
- **Cause:** The time was taken one step too early.
- **Files:** app/lib/voice.dart, app/lib/speech.dart
- **Test results:**
  - “the first sound counts from when it is heard, not from when the player is asked” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F114: PROVEN
- **How to see it:** Talk and count to three.
- **Cause:** As F41.
- **Files:** app/lib/workspace.dart, app/lib/speech.dart
- **Test results:**
  - “the first sentence is spoken on its own, so it comes sooner, and no word is lost” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an answer begun early is thrown away when the user\'s own words may not go out” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real talk with a clock.

## F115: PROVEN
- **How to see it:** Without a key, speak German to the app on Android.
- **Cause:** The second ear was left out because of its size.
- **Files:** app/lib/voice.dart, tools/get_voice.sh
- **Test results:**
  - “understands $tag without a key” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a language is only promised when its ear is there” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A person on a device. Windows, Apple and Linux.

## F116: PROVEN
- **How to see it:** Sign up from Germany.
- **Cause:** A setting named the United States as the only country.
- **Files:** server/wrangler.toml, server/src/country.js
- **Test results:**
  - “every other country is open, without a list” in `server/test/signin.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F117: PROVEN
- **How to see it:** Read Help about listening, in any language but English.
- **Cause:** English Help was changed alone.
- **Files:** tools/help/de.txt
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F118: NO AUTOMATIC TEST
- **How to see it:** Update a device that has the older ear.
- **Cause:** The parts were copied once, into a folder that kept its name.
- **Files:** app/lib/voice.dart
- **Test results:** none.
- **Still needed:** An update on a device.

## F119: PROVEN
- **How to see it:** Ask an AI that its company has shut down.
- **Cause:** Every refusal had the same words.
- **Files:** app/lib/ai.dart, app/lib/workspace.dart
- **Test results:**
  - “an AI that no longer exists says so, and one with a newer version simply answers” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F120: PROVEN
- **How to see it:** Put the finished app on Google Play.
- **Cause:** All voices and ears were inside, about 1.1 GB.
- **Files:** tools/make_packs.sh, app/lib/packs.dart, app/lib/voice.dart
- **Test results:**
  - “a pack from Google Play: where it is, how far it is, and that it can not be had” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A build and Google's own check.

## F121: PROVEN
- **How to see it:** Sign up from Russia or Belarus.
- **Cause:** Claude had said that US law asks for it. That was wrong.
- **Files:** server/src/country.js, server/wrangler.toml
- **Test results:**
  - “every other country is open, without a list” in `server/test/signin.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F122: PROVEN
- **How to see it:** Read Help about the safety check in a talk.
- **Cause:** The words were not changed together with the faster talk.
- **Files:** tools/help/en.txt
- **Test results:**
  - `tools/check_help_buttons.py`: PASSED now, on exactly these files
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F123: PROVEN
- **How to see it:** Download the app from another store.
- **Cause:** Only Google Play has its own packs.
- **Files:** app/lib/packs.dart, tools/make_packs.sh
- **Test results:**
  - “the pieces are put together in order, from the right address” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “after a broken download it goes on from there, and a half piece is taken off” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a file that somebody swapped is refused” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** The address for the packs, and a real download.

## F124: NO AUTOMATIC TEST
- **How to see it:** Look at the size of the Windows, Apple and Linux copies.
- **Cause:** The second ear became the usual one for every copy, and only Android uses it.
- **Files:** tools/get_voice.sh
- **Test results:** none.
- **Still needed:** A build of each.

## F125: PROVEN
- **How to see it:** Install on a device whose language is not the one you want.
- **Cause:** The app took the language of the device without asking.
- **Files:** app/lib/app.dart, app/lib/session.dart
- **Test results:**
  - “a new person picks the language first, and is asked only once” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F126: NOT PROVEN
- **How to see it:** Open the app on Linux and look for Talk and the microphone button.
- **Cause:** Linux has no speech recognition of its own, and the app used its own ear on Android only.
- **Files:** app/lib/linux.dart, app/lib/device.dart, app/lib/voice.dart, app/lib/speech.dart, app/lib/screen.dart, .github/workflows/linux-test-copy.yml
- **Test results:**
  - “one sentence is found in the sound, with the moment before it and without the quiet after it” in `app/test/linux_ear_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the microphone on Linux hands over what was said, and stops the program” in `app/test/linux_ear_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a tap ends the listening and keeps what was said, and Stop throws it away” in `app/test/linux_ear_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a Linux computer without a microphone says so” in `app/test/linux_ear_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “on Linux Talk is only there when the app's own ear is” in `app/test/linux_ear_test.dart`: SKIPPED in the last run, so it proves nothing
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** A real microphone on a real Linux computer. Fluent readers.

## F127: PROVEN
- **How to see it:** Open Help, the Plans page, the website and the terms, and look for ads.
- **Cause:** The words were written before there was an ad company, and there still is none.
- **Files:** tools/help/en.txt, tools/terms/en.txt, tools/words.txt, app/lib/panels.dart, server/public/index.html
- **Test results:**
  - `tools/check_languages.py`: PASSED now, on exactly these files
  - `tools/check_help_buttons.py`: PASSED now, on exactly these files
  - “the plans page picks nothing for you, says nothing of ads, and paying opens the plan” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Fluent readers.

## F128: PROVEN
- **How to see it:** Let the owner block an account, then sign in with it.
- **Cause:** The server told the app only that the account is blocked, not by whom.
- **Files:** server/src/app.js, app/lib/session.dart, app/lib/app.dart, server/public/site.js
- **Test results:**
  - “reports: one per person, the same answer for unknown emails, and a person decides” in `server/test/complete.test.js`: PASSED now, on exactly these files
  - “a blocked email stays blocked: signing up again, on another device, or deleting changes nothing” in `server/test/complete.test.js`: PASSED now, on exactly these files
  - “an account that a person blocked says so, asks for no money, and opens when a person has opened it” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** A look at the website page.

## F129: PROVEN
- **How to see it:** Start the server on your own computer and let a fifth person into a call.
- **Cause:** The number 4 stood a second time, in the part that is only for a developer's own computer.
- **Files:** server/src/local-calls.js, server/test/calls.test.js
- **Test results:**
  - “local WebSocket admission agrees with the eight-person room limit” in `server/test/calls.test.js`: PASSED now, on exactly these files
- **Still needed:** Nothing that is known.

## F130: PROVEN
- **How to see it:** Open Settings and read the line about your plan.
- **Cause:** The words were looked for in two lists, and the English and German lines stand in a third place.
- **Files:** app/lib/l10n/app_en.arb, app/lib/l10n/app_de.arb, tools/test_no_ads.py
- **Test results:**
  - `tools/test_no_ads.py`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F131: PROVEN
- **How to see it:** On Linux, pull the microphone out before you say anything.
- **Cause:** The program's own end was not told apart from a user who says nothing.
- **Files:** app/lib/linux.dart
- **Test results:**
  - “a Linux computer without a microphone says so” in `app/test/linux_ear_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a microphone that stalls after audio has started times out and releases the helper” in `app/test/linux_ear_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real microphone.

## F132: PROVEN
- **How to see it:** Put the app together from version 910ba5b.
- **Cause:** A new function got a name that a list in the same class already had.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “an adult signs up, reaches the chat, signs out and back in, and deletes the account” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F133: NO AUTOMATIC TEST
- **How to see it:** Run the call package's tests on version 910ba5b.
- **Cause:** A list in the pretend connection had a name that the real connection uses for something else.
- **Files:** calls/test/calls_test.dart
- **Test results:** none.
- **Still needed:** The call check.

## F134: PROVEN
- **How to see it:** Run the test of the blocked account.
- **Cause:** The price was changed without the test.
- **Files:** app/test/widget_test.dart
- **Test results:**
  - “an account that seems to be under 18 is blocked and can be unblocked” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F135: PROVEN
- **How to see it:** Add a key when the company answers with an empty list.
- **Cause:** No matching AI meant "gone", also when the list had nothing in it at all.
- **Files:** app/lib/ai.dart
- **Test results:**
  - “a damaged list of models does not break the key page” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F136: PROVEN
- **How to see it:** Run the test of the setup on version 1407004.
- **Cause:** The page behind the window says the same words since the shorter sign-up.
- **Files:** app/test/widget_test.dart
- **Test results:**
  - “a new user goes through the whole setup on a small phone, in every language” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F137: PROVEN
- **How to see it:** Run the test of the language page on version 1407004.
- **Cause:** The voice's waiting was left over from an earlier test, whose clock had stopped.
- **Files:** app/lib/voice.dart, app/test/widget_test.dart
- **Test results:**
  - “a new person picks the language first, and is asked only once” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F138: PROVEN
- **How to see it:** Run the tests of the voice packs on version 1407004.
- **Cause:** Dart does not look inside a list or a set when it compares them in round brackets.
- **Files:** app/test/repairs_test.dart
- **Test results:**
  - “a pack from Google Play: where it is, how far it is, and that it can not be had” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the pieces are put together in order, from the right address” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F139: NO AUTOMATIC TEST
- **How to see it:** Run the check of the whole app on version 1407004.
- **Cause:** The test used the company's name in place of the AI's.
- **Files:** app/integration_test/system_test.dart
- **Test results:** none.
- **Still needed:** The call check.

## F140: PROVEN
- **How to see it:** Look for Jamba in the list of AIs, or use an AI that its company has closed.
- **Cause:** The list was made by hand, and the app only wrote a note beside the name.
- **Files:** app/lib/ai.dart, app/lib/workspace.dart, app/test_live/companies_test.dart
- **Test results:**
  - “an AI that is gone leaves the list by itself, and no new chat begins with it” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “every company is understood when it refuses a key, and no watching model is taken for a chat” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** The call check.

## F141: PROVEN
- **How to see it:** Let an AI send an answer that nobody can read.
- **Cause:** One message for every unknown trouble.
- **Files:** app/lib/ai.dart, app/lib/ui.dart, tools/words.txt
- **Test results:**
  - “a damaged answer is a message to the user, never a crash” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F142: PROVEN
- **How to see it:** Look for Bielik in the list of AIs.
- **Cause:** The company's answer was never understood.
- **Files:** app/lib/ai.dart
- **Test results:**
  - “an AI that is gone leaves the list by itself, and no new chat begins with it” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F143: PROVEN
- **How to see it:** Keep only the key of an AI that is gone and begin a new chat.
- **Cause:** Three other ways to a seat were not looked at.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “an AI that is gone leaves the list by itself, and no new chat begins with it” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F144: PROVEN
- **How to see it:** Say yes to Hindi, close the app in the middle, and change to French.
- **Cause:** Several languages share one ear, and the note had the ear's name.
- **Files:** app/lib/packs.dart, app/lib/voice.dart
- **Test results:**
  - “a yes to one language is no yes to another that shares its ear, and it ends when that language is complete” in `app/test/repairs_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A store copy on a real phone.

## F145: PROVEN
- **How to see it:** Bring a chat with 7 AIs back on an Android phone.
- **Cause:** The limit was checked at one door only.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “a chat from a larger device keeps to the places on this one, when it is opened and when it comes from a backup” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F146: PROVEN
- **How to see it:** Keep the test copy open past midnight on its last day.
- **Cause:** The questions themselves did not look at the time.
- **Files:** app/lib/tester.dart, app/lib/main.dart
- **Test results:**
  - “a test copy that has ended lets nothing out to an AI, to the second, and hears the time from the internet” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real phone past the last day.

## F147: PROVEN
- **How to see it:** Remove the copy, turn the clock back, install it again and ask something.
- **Cause:** The device's clock was the only clock.
- **Files:** app/lib/tester.dart
- **Test results:**
  - “a test copy that has ended lets nothing out to an AI, to the second, and hears the time from the internet” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real phone with its clock turned back.

## F148: PROVEN
- **How to see it:** Sign out, wait for the last day, and open the test copy.
- **Cause:** Nobody had thought of a signed-out tester.
- **Files:** app/lib/app.dart, app/lib/tester.dart
- **Test results:**
  - “somebody who is signed out signs in after the end and can still save the work” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F149: PROVEN
- **How to see it:** Read the first lines of the tester guide, and the answer about ChatGPT Pro.
- **Cause:** Help was not read again in full after the decision.
- **Files:** tools/help, app/lib/ai.dart
- **Test results:**
  - “every company is understood when it refuses a key, and no watching model is taken for a chat” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - `tools/check_languages.py`: PASSED now, on exactly these files
- **Still needed:** Fluent readers.

## F150: NO AUTOMATIC TEST
- **How to see it:** Build the Android copy with every voice inside.
- **Cause:** No Android build had been run since the larger voices went in.
- **Files:** tools/android_check.sh, .github/workflows/android-test-copy.yml
- **Test results:** none.
- **Still needed:** The next Android build.

## F151: PROVEN
- **How to see it:** Open the app on a device with one processor core.
- **Cause:** The rule was only tried with 4 and more cores.
- **Files:** app/lib/table_size.dart
- **Test results:**
  - “LIST-28 the device decides how many AIs fit at the table, and the plan does not” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F152: PROVEN
- **How to see it:** Open old work with a key for Bielik in it.
- **Cause:** Nobody thought of keys that were already saved.
- **Files:** app/lib/workspace.dart, app/lib/ai.dart
- **Test results:**
  - “a key and a seat of an AI that was taken out do not come back with old work” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F153: PROVEN
- **How to see it:** Open Plans and look at the line about AIs at the table.
- **Cause:** No test looked at that line.
- **Files:** app/lib/panels.dart, server/public/index.html
- **Test results:**
  - “the plans page picks nothing for you, says nothing of ads, and paying opens the plan” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F154: PROVEN
- **How to see it:** Open Help and read the part about the free limits.
- **Cause:** Nobody read Help again after F51.
- **Files:** tools/help, app/test/widget_test.dart
- **Test results:**
  - “Help says about the 20 messages what the count does” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F155: PROVEN
- **How to see it:** Use up the 20 messages and look for a button about keys.
- **Cause:** No test looked at the buttons there.
- **Files:** app/lib/screen.dart, tools/words.txt
- **Test results:**
  - “no key is offered when the messages or the hours are used up” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F156: PROVEN
- **How to see it:** Send messages with your own key while the real server is on, and watch the number left.
- **Cause:** There was no real server to try it with.
- **Files:** app/lib/models.dart, app/lib/workspace.dart, app/lib/relay.dart, server/src/app.js
- **Test results:**
  - “messages with a person\'s own keys count toward the 20, and no number from the app wins anything” in `server/test/complete.test.js`: PASSED now, on exactly these files
  - “the server\'s count never wipes out the messages with own keys” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Nothing that is known.

## F157: PROVEN
- **How to see it:** Remove a test copy, turn the clock back, block the time check, put it on again and ask an AI.
- **Cause:** The code let the question out when the time could not be had, and the test even expected it.
- **Files:** app/lib/tester.dart, app/lib/main.dart
- **Test results:**
  - “a test copy sends nothing as long as nobody has said what day it is” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a test copy that has ended lets nothing out to an AI, to the second, and hears the time from the internet” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “tester expiry advances despite wall clock rollback” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “tester refresh fails closed and rejects stale dates” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the time counts from an address that points elsewhere, and a company whose clock is a little fast locks nobody out” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “after the device has slept, the internet is asked for the time before anything goes out” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “one wrong clock on the internet never ends a copy, and two that agree do” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “when the app comes back to the front, the time is asked for again” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a clock that is a few minutes fast does not end a copy before midnight” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** A real Android device that has slept.

## F158: NO AUTOMATIC TEST
- **How to see it:** Compile the app.
- **Cause:** The list of own AIs is not part of the workspace.
- **Files:** app/lib/main.dart
- **Test results:** none.
- **Still needed:** The next run on GitHub, which compiles the app.

## F159: PROVEN
- **How to see it:** Run the test of the ear in Hindi several times.
- **Cause:** The voice that speaks the sentence is never quite the same.
- **Files:** app/lib/voice.dart, app/test/voice_test.dart
- **Test results:**
  - “understands $tag without a key” in `app/test/voice_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Several runs, and people who speak Hindi.

## F160: PROVEN
- **How to see it:** Open the menu and look at an AI under the Round Table, or in the free and paid lists.
- **Cause:** Its name was only text.
- **Files:** app/lib/screen.dart, app/lib/panels.dart, app/lib/setup.dart, app/lib/bots.dart
- **Test results:**
  - “the key page stops the clock while it is open, and every AI at the table links to its page” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “every AI in the lists has the address of its key page” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an AI joins the table with its key, and one key opens the others of that company” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Tap each arrow on a real device.

## F161: PROVEN
- **How to see it:** Ask something, then open the page for keys and wait.
- **Cause:** The clock looked only at the last question.
- **Files:** app/lib/workspace.dart, app/lib/panels.dart
- **Test results:**
  - “getting a key and putting it in uses up no free time, and work that goes on meanwhile does” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “free time starts when the first key is in, and pauses after 10 quiet minutes” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the key page stops the clock while it is open, and every AI at the table links to its page” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Get a key on a real device and look at the time that is left.

## F162: PROVEN
- **How to see it:** Open the key page of an AI.
- **Cause:** There was no link to the company's guide.
- **Files:** app/lib/ai.dart, app/lib/panels.dart
- **Test results:**
  - “every AI in the lists has the address of its key page” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Tap each guide on a real device.

## F163: PROVEN
- **How to see it:** Send a question to /v1/turn with a changed app and no key.
- **Cause:** The server had Cloudflare's AIs connected.
- **Files:** server/src/relay.js, server/wrangler.toml
- **Test results:**
  - “real AI formats are read, including split lines, limits and refusals” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** Try it once on the real server.

## F164: PROVEN
- **How to see it:** Come to the key step as a new person, or open Settings.
- **Cause:** Nothing said what a key is good for.
- **Files:** app/lib/help.dart, app/lib/setup.dart, app/lib/panels.dart
- **Test results:**
  - “the page about pass keys finds its topics” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “Settings says in one short paragraph what a pass key is, and Add leads to one link for every AI” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a new user goes through the whole setup on a small phone, in every language” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Let somebody who never made a key read it.

## F165: PROVEN
- **How to see it:** Tap the same AI in each list, with and without its key.
- **Cause:** The link went to the company's site even when the key was there.
- **Files:** app/lib/panels.dart, app/lib/setup.dart, app/lib/bots.dart
- **Test results:**
  - “the link of an AI leads to its key, and with the key straight to the table” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an AI joins the table with its key, and one key opens the others of that company” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an AI that fails offers Replace, and asks if you are sure before anyone takes over” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Add a real free key on a phone and see the AI at the table.

## F166: PROVEN
- **How to see it:** Put many photos in the chats, then write one message.
- **Cause:** The whole file with every photo was written again.
- **Files:** app/lib/vault.dart, app/lib/models.dart, app/lib/workspace.dart, app/lib/picture.dart
- **Test results:**
  - “photos and files are kept apart from the chats, locked, and written only once” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “photos from an older copy move out of the chats, and nothing is lost” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a photo that an AI needs is in the memory just as long as it takes” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Put 300 photos on a small phone and see that the app stays quick.

## F167: PROVEN
- **How to see it:** Schedule something, close the app and wait.
- **Cause:** Nothing happened until the app was opened again.
- **Files:** app/platform/android/kotlin/Away.kt, app/platform/android/kotlin/MainActivity.kt, app/lib/main.dart, app/lib/workspace.dart, app/lib/planner.dart
- **Test results:**
  - “a scheduled item repeats on the right days, is done by the chosen AI, and is never started again and again” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the form for a scheduled item has what, when, how often and who” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Schedule something for ten minutes from now on a real phone, close the app, lock the phone and wait for the notice.

## F168: PROVEN
- **How to see it:** Try to remove one picture, or ten old chats.
- **Cause:** Only a whole chat could be deleted, one at a time.
- **Files:** app/lib/gallery.dart, app/lib/screen.dart, app/lib/workspace.dart
- **Test results:**
  - “several things can be picked in the Library and deleted, and the app asks first” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the menu shows the newest chats, and the user can put one under a heading of his own” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Delete three pictures on a phone and see that their chats are still there.

## F169: PROVEN
- **How to see it:** Change something and sign in as somebody else in the same second.
- **Cause:** The waiting save took the file of whoever was there by then.
- **Files:** app/lib/vault.dart, app/lib/workspace.dart
- **Test results:**
  - “a save that waits goes to the person it belongs to, also when somebody else signs in meanwhile” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a key that one person is adding never ends up with the next person on this device” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Switch between two accounts on a real phone right after adding a photo.

## F170: PROVEN
- **How to see it:** Delete one kept photo and make a backup.
- **Cause:** The app said saved, and the photo was not in it.
- **Files:** app/lib/models.dart, app/lib/vault.dart, app/lib/workspace.dart, app/lib/panels.dart
- **Test results:**
  - “a backup that misses a photo is never taken for a whole one” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the app names a photo that is missing before it makes a backup, and an AI that was not ready” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “photos and files are kept apart from the chats, locked, and written only once” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Look at a backup made on a real phone with 300 photos.

## F171: PROVEN
- **How to see it:** Let two calls start the same item at once.
- **Cause:** Both found it due, and both started it.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “a scheduled item starts once, also when it is called several times at once” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Open the app on a phone at the exact minute something is due.

## F172: PROVEN
- **How to see it:** Choose an AI for a scheduled item, take its key away and wait.
- **Cause:** The other AIs answered.
- **Files:** app/lib/workspace.dart, app/lib/planner.dart
- **Test results:**
  - “no other AI does what the chosen one was asked to do, and a prepared chat stays as it is” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the app names a photo that is missing before it makes a backup, and an AI that was not ready” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Take a key away on a phone and read the notice.

## F173: PROVEN
- **How to see it:** Tap Test and save, and close the page before the answer.
- **Cause:** The AI sat down at the table anyway.
- **Files:** app/lib/panels.dart, app/lib/workspace.dart
- **Test results:**
  - “a key that comes in after its page was closed, or for a bot, is saved and changes nothing at the table” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Add a key for a bot on a phone and look at the table.

## F174: PROVEN
- **How to see it:** Have more than ten chats, and an old one with only a private conversation.
- **Cause:** It was neither in the menu nor under Show all.
- **Files:** app/lib/gallery.dart, app/lib/screen.dart
- **Test results:**
  - “the menu shows the newest chats, and the user can put one under a heading of his own” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Count the chats on a phone.

## F175: PROVEN
- **How to see it:** Set BUILT_IN_AIS to on and connect an AI.
- **Cause:** The server answered with it.
- **Files:** server/src/relay.js, server/src/worker.js, server/src/app.js, server/src/config.js
- **Test results:**
  - “the real server has no AI that B² would pay for, whatever is in its settings” in `server/test/complete.test.js`: PASSED now, on exactly these files
- **Still needed:** Try it once on the real server.

## F176: PROVEN
- **How to see it:** Open the app on Android while something scheduled is being done.
- **Cause:** The other copy was ended in the middle of its work.
- **Files:** app/platform/android/kotlin/Away.kt, app/platform/android/kotlin/MainActivity.kt, app/lib/main.dart, app/lib/workspace.dart
- **Test results:**
  - “the copy without a screen stops when the app opens, writes everything, and the work is done again” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Open the app on a real phone in the same minute in which something is being done, ten times.

## F177: PROVEN
- **How to see it:** Start a backup and sign in as somebody else before it is done.
- **Cause:** The chats of the second person could be in it.
- **Files:** app/lib/workspace.dart, app/lib/panels.dart
- **Test results:**
  - “a backup belongs to one person from beginning to end, also when that person goes and comes back” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a key that one person is adding never ends up with the next person on this device” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Switch accounts on a real phone during a backup with 300 photos.

## F178: PROVEN
- **How to see it:** Damage a kept photo and restore a good backup into the same chats.
- **Cause:** The damaged one stayed.
- **Files:** app/lib/vault.dart, app/lib/models.dart, app/lib/workspace.dart
- **Test results:**
  - “a damaged or missing photo comes back from the backup, in the same chat, and is checked before it counts” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Restore a backup on a real phone.

## F179: PROVEN
- **How to see it:** Fill the device and let something scheduled come due.
- **Cause:** The AI was asked all the same.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “no AI is asked before the start is really written down, and an answer that was not saved is never called ready” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Try it on a phone that is full.

## F180: PROVEN
- **How to see it:** Fill the device while the phone does scheduled work.
- **Cause:** The notice said that the answer is ready.
- **Files:** app/lib/main.dart, app/lib/planner.dart, app/lib/workspace.dart, app/platform/android/kotlin/Away.kt
- **Test results:**
  - “no AI is asked before the start is really written down, and an answer that was not saved is never called ready” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the copy without a screen stops when the app opens, writes everything, and the work is done again” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Read the notice on a phone that is full.

## F181: PROVEN
- **How to see it:** Put another photo of the same size in the place of a kept one.
- **Cause:** It was shown as the first one.
- **Files:** app/lib/vault.dart, app/lib/models.dart
- **Test results:**
  - “a damaged or missing photo comes back from the backup, in the same chat, and is checked before it counts” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** None needed beyond the test.

## F182: PROVEN
- **How to see it:** Use one picture in two chats and delete it in the Library.
- **Cause:** It went from both.
- **Files:** app/lib/workspace.dart, app/lib/gallery.dart
- **Test results:**
  - “a picture that is used in two chats goes from one of them, or from both when the user says so” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Delete one on a phone and look at the other chat.

## F183: PROVEN
- **How to see it:** Open a month with 300 photos.
- **Cause:** All 300 were opened at once.
- **Files:** app/lib/picture.dart, app/lib/gallery.dart
- **Test results:**
  - “a month with many photos opens only those near the screen” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Scroll through 300 photos on a small phone.

## F184: PROVEN
- **How to see it:** Save a month with a Word form in it.
- **Cause:** The form came down as text.
- **Files:** app/lib/export.dart, app/lib/gallery.dart
- **Test results:**
  - “a Word form is a PDF in the file of a month too” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Open the PDF on a phone.

## F185: PROVEN
- **How to see it:** Switch off the internet and tap More about pass keys.
- **Cause:** The browser showed an error.
- **Files:** app/lib/help.dart
- **Test results:**
  - “More about pass keys opens the built-in Help when the website does not answer” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Try it on a phone without internet.

## F186: PROVEN
- **How to see it:** Let two accounts on one device make their first backup in the same minute.
- **Cause:** Both had the same file.
- **Files:** app/lib/workspace.dart
- **Test results:**
  - “two people who make their first backup in the same minute never share a file” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Look at the files of two accounts on a phone.

## F187: PROVEN
- **How to see it:** Restore a backup on a device that is full.
- **Cause:** The app said that it is back.
- **Files:** app/lib/workspace.dart, app/lib/panels.dart
- **Test results:**
  - “nobody hears that a backup came back before it is really saved” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Try it on a phone that is full.

## F188: PROVEN
- **How to see it:** Let scheduled work end and sign in as somebody else.
- **Cause:** The notice had the words of the first person.
- **Files:** app/lib/workspace.dart, app/platform/android/kotlin/MainActivity.kt
- **Test results:**
  - “the notice names exactly what was saved, waits for what is still going on, and never crosses over to another person” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Switch accounts on a phone right after scheduled work.

## F189: PROVEN
- **How to see it:** Let something scheduled end while the app is saving.
- **Cause:** It was called done and was not in the file.
- **Files:** app/lib/workspace.dart, app/lib/main.dart
- **Test results:**
  - “the notice names exactly what was saved, waits for what is still going on, and never crosses over to another person” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Compare the notice and the chat on a phone.

## F190: PROVEN
- **How to see it:** Scroll through hundreds of photos.
- **Cause:** Flutter kept them up to 100 MB.
- **Files:** app/lib/picture.dart, app/lib/main.dart
- **Test results:**
  - “scrolling through many photos again and again does not fill the store of opened pictures” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a month with many photos opens only those near the screen” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Scroll through 300 photos on a small phone and look at the memory.

## F191: PROVEN
- **How to see it:** Compile the app.
- **Cause:** Three places stopped it.
- **Files:** app/lib/workspace.dart, app/lib/main.dart, app/lib/screen.dart
- **Test results:**
  - “a scheduled item starts once, also when it is called several times at once” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the copy without a screen stops when the app opens, writes everything, and the work is done again” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** None needed beyond the test.

## F192: PROVEN
- **How to see it:** Change a file of the same length and make a backup.
- **Cause:** The automatic backup saw no change.
- **Files:** app/lib/models.dart, app/lib/panels.dart
- **Test results:**
  - “same-length attachment edits trigger automatic backups in every chat and project” in `app/test/backup_attachment_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “a same-size edit triggers the next daily reminder and old size markers migrate safely” in `app/test/backup_attachment_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “an AI that fails offers Replace, and asks if you are sure before anyone takes over” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “the link of an AI leads to its key, and with the key straight to the table” in `app/test/widget_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** None needed beyond the tests.

## F193: PROVEN
- **How to see it:** Change or delete a scheduled item while the AI is at work on it.
- **Cause:** The end of the old run wrote over the change.
- **Files:** app/lib/workspace.dart, app/lib/planner.dart
- **Test results:**
  - “F189 an edit during the first save cancels the old run without changing the new schedule” in `app/test/scheduled_f189_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “F189 an edit during the AI request preserves original notice and saves revised task for next time” in `app/test/scheduled_f189_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
  - “F189 deleting an in-flight job does not revive it or change the completed notice” in `app/test/scheduled_f189_test.dart`: passed on GitHub, Linux and Mac, 2027-01-01, run 53213318018, version f2b284efe43558530953614ecda29e7c920d27ab
- **Still needed:** Change one on a phone while it is being done.

## F194: NO AUTOMATIC TEST
- **How to see it:** Look for F189 in the proof record after the run that passed.
- **Cause:** The record came from the Linux log alone.
- **Files:** tools/record_app_run.py, tools/test_check_proof.py
- **Test results:** none.
- **Still needed:** tools/test_check_proof.py puts the results of two computers together and looks at the outcome. It is not run from here, because it runs this check itself.
