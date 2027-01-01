COLLABRATER: WHAT CLAUDE HAS DONE, FOR CHATGPT
Written Dec 28, 2026, late evening. For Carl Boyd to pass on.

=====================================================================
1. READ THIS FIRST, SO NOTHING IS WRITTEN OVER
=====================================================================
1.1 The only true copy is on GitHub: Brwnskn/collab, branch "next-build". It is public.
1.2 The older package you were given ("CollabRater complete project.zip" from earlier today, 340 files, 52 server tests) is OUT OF DATE. Don't edit it and don't send files from it back. A new zip with the same name comes with this list.
1.3 Don't send whole files back. Send each correction as: file, line, what it says now, what it should say, why, and how we know it is fixed.
1.4 Carl's division of work: ChatGPT audits and confirms. Claude changes the code and runs all GitHub and Flutter tests. Carl decides.
1.5 One shared failure list: records/FAILURE_REGISTER.md. Use its numbers (F01 to F28). Give a new problem the next number, F29.
1.6 These files are MADE BY SCRIPTS. A change in them is lost at the next run. Change the source instead:
    - app/lib/l10n/app_XX.arb        from tools/words.txt (English, German) and tools/languages/XX.txt
    - app/lib/help_words.dart        from tools/help/XX.txt and tools/help/tips.XX.txt
    - app/lib/terms_words.dart       from tools/terms/XX.txt
    - server/src/mail-words.js       from tools/languages/XX.txt, numbers 1001 to 1008
    - server/public/words/XX.json    from all of the above and tools/web_words.txt
    - records/LANGUAGE_COMPLETION.csv from tools/check_languages.py
1.7 The Windows, iPhone, Mac, Linux and Android project folders are made fresh for every build. Change app/platform/ and tools/make_*, never the made folders.
1.8 No app has been built since the audit began, and none may be built until Carl says so. Tests are allowed.

=====================================================================
2. TEST RESULTS RIGHT NOW
=====================================================================
Server: 66 of 66 pass on Node 22.13.0, 22.16.0 and 22.24.0. (It was 52 in your package.)
App: 131 of 131 pass on GitHub (Flutter stable), no errors in the code reading.
Windows parts: compiled and run on a real Windows at GitHub. Every call answered and none crashed. That machine has no Store account and no microphone.
Apple parts: read by Apple's own compiler for iPhone and Mac without errors.
Website: every page opened in all 33 languages at phone width (360). Nothing empty, nothing cut off.
Languages: 33 of 33 written in full. 0 of 33 read by a fluent person.
WHAT THESE DO NOT PROVE: a real purchase, a real microphone or speaker, two real devices, real AI keys in a finished copy, a real server, real email.

=====================================================================
3. SECTION ONE: STORE PAYMENTS (F19). WRITTEN, STILL OPEN
=====================================================================
Your assignment, point by point:
3.1 Authenticated verification. NEW FILE server/src/stores.js.
    - Google: signs in with a service account, asks the Play Developer API (subscriptionsv2).
    - Apple: signs with the .p8 key, asks the App Store Server API.
    - Microsoft: signs in with Entra, asks the recurrences query.
    The app's word, and a store's message, are never believed by themselves. The store is always asked.
3.2 Product validation. The product and the app's own name must match. Another product or another app opens nothing.
3.3 Account ownership. The app gives the store a number made from the account's email address (ownerNumber). A purchase with somebody else's number is refused: purchase_in_use. An Apple purchase with no number is refused.
3.4 worker.js now supplies the stores (storesFrom). Each stays off until all of its settings are there.
3.5 Restoration: a Restore purchases button on the plans page. A purchase that was paid but never reached the server comes in by itself at the next start on Android and Windows.
3.6 Renewals, cancellations, refunds, expiration: through Google's and Apple's messages, and by asking again every hour for purchases about to run out and every day for the rest (recheck in app.js). Microsoft sends no messages, so asking again is its only way.
3.7 Duplicate payment protection: no second purchase while a plan is open, one purchase for one account, an old purchase ends when a new one replaces it.
3.8 Unpaid ("pending") purchases open nothing. Pretend purchases open nothing on the real server.
3.9 A store that is down takes nothing away from a buyer.
3.10 Google is told that a purchase arrived only after it is saved. (Google gives the money back after 3 days otherwise.)
3.11 Microsoft's key runs out, so it is renewed early.
3.12 Prices (since Dec 31, 2026: $5 a month in place of $2.50): $2.50 a month, India $1.50, South America $1.00. The app shows the store's own price when it has one.
Server files changed: stores.js (new), app.js, worker.js, config.js, schema.sql (columns proof and checked_at), wrangler.toml (the list of settings, a job every hour at :07).
New server addresses: POST /v1/billing/store-start, /v1/billing/google-news, /v1/billing/apple-news. Changed: /v1/billing/store.
App files: pay.dart (new), api.dart, main.dart, panels.dart, screen.dart, session.dart, device.dart.
Windows: app/platform/windows/ (new folder) opens Microsoft's own payment window. tools/make_windows.py (new) puts it into the build. A Windows copy that did not come from the Store, and Linux, use the website's payment page.
Tests: server/test/stores.test.js (new, 13 tests), group "paying" in app/test/widget_test.dart.
STILL OPEN: real purchases. Needs Carl's Google Play, Apple and Microsoft developer accounts, and the plan set up in each.
PLEASE CHECK: stores.js line by line; storePurchase, askStore, keepSale, storeStart, lookAgain, storeNews and recheck in app.js; the order in Pay._sale in pay.dart.
KNOWN LIMIT: someone whose payment failed in one store can buy in another. If the first payment then goes through, both run.

=====================================================================
4. SECTION TWO: MOVING BACKUPS (F20). CORRECTED, NEEDS YOUR CHECK
=====================================================================
Faults found and fixed:
4.1 A chat that went on elsewhere brought nothing new, because its number was already known. Now the messages of both are joined, each once, in order. Private talks too.
4.2 A document changed on both devices was dropped. Now both are kept, the second with "(2)". Bringing the same backup back twice adds nothing.
4.3 A damaged backup could come back by half. Now everything is read first, or nothing is brought back.
4.4 The automatic backup only looked at how much there was, so one chat deleted and another begun could be missed. Now it looks at what is there.
4.5 A backup made by a newer kind of app is refused instead of guessed at.
4.6 Android: a leftover file from an interrupted backup is cleaned up.
Files: app/lib/workspace.dart (restoreBackup, _together, _amount), app/lib/vault.dart, app/platform/android/kotlin/MainActivity.kt.
Tests: group "moving between two devices".
Already there before, don't build it again: backup locked with a password, no AI keys in it, daily reminder, automatic backup after every conversation into Downloads/CollabRater/Backups, copy to the user's own cloud.
STILL OPEN: a try on two real devices. The Android part of 4.6 has not been compiled since the change. The next build does that.

=====================================================================
5. SECTION THREE: MICROPHONE AND SPEAKER (F21). CORRECTED, NEEDS YOUR CHECK
=====================================================================
5.1 Two-way Talk was on Android only. Now also written for Windows, iPhone, iPad and Mac.
    - Windows: Listen in app/platform/windows/windows_help.cpp, with Windows' own speech recognition.
    - Apple: app/platform/apple/Ear.swift (new), with Apple's own. On the device alone where it can.
    - Linux has no speech recognition of its own, so Talk is not offered there. Help says so.
5.2 Long answers: Android refuses more than 4,000 letters at once and stayed silent. Answers are now read in pieces.
5.3 Stars, links, tables and code are no longer read out.
5.4 The microphone no longer listens while an AI is speaking.
5.5 A voice that hangs no longer blocks everything.
5.6 Languages with no listed voice: the device is asked for that language.
5.7 An iPhone on silent still reads aloud.
5.8 If the microphone is not allowed, the app says what to turn on, in 33 languages.
5.9 Outside Android, listening stops when the app goes out of sight.
Files: app/lib/speech.dart, screen.dart (_talk, _mic, _endTalk), device.dart, tools/make_apple.py, tools/apple_languages.rb (new).
Tests: group "the speaker", and the Talk tests in "the board".
STILL OPEN: real microphones and speakers on every kind of device.

=====================================================================
6. LANGUAGES
=====================================================================
6.1 33: Arabic, Bengali, Bulgarian, Chinese Simplified, Chinese Traditional, Croatian, Czech, Danish, Dutch, English, Estonian, Finnish, French, German, Greek, Hindi, Hungarian, Irish, Italian, Japanese, Latvian, Lithuanian, Maltese, Polish, Portuguese, Romanian, Russian, Slovak, Slovenian, Spanish, Swedish, Turkish, Ukrainian.
6.2 In all 33: the app, Help (130 topics), 100 tips, terms, privacy, the emails, the tester guide.
6.3 New tonight in all 33: the payment messages, the microphone message, Apple's two permission questions, and the whole website (F28), with a choice of language on every page.
6.4 In English only on purpose: Carl's private owner dashboard (owner.html).
6.5 Commercial release is not allowed until fluent readers have checked all 33. Only Carl can make an exception.

=====================================================================
7. OTHER FAULTS FIXED TODAY. DON'T REPORT OR FIX THESE AGAIN
=====================================================================
Server
7.1 F01, F02: numbered database values failed on some Node versions (your 47 failures). server/src/sqlite.js.
7.2 One email address that can't be reached no longer holds up everyone behind it on the waiting list, and gives its place back.
7.3 A failed deletion warning no longer stops the others.
7.4 A too large request is refused before it is read.
7.5 Turning somebody away also removes them from what a backup would bring back.
7.6 Email and card company calls stop after 15 seconds.
7.7 The website table had wrong facts (messages and number of AIs).
App
7.8 Locked storage that doesn't answer no longer leads to empty work being saved over the real work. store.dart, vault.dart, workspace.dart.
7.9 A failed save is told to the user. Locking and unlocking no longer freeze the screen.
7.10 The app opens without internet for up to 7 days.
7.11 A damaged answer from an AI could crash the reply. ai.dart.
7.12 A model that refuses the creativity setting is asked again without it. Thinking models get enough room to answer.
7.13 If one AI's safety answer can't be read, the next one checks.
7.14 Voices follow the app's language, one for every AI at the table.
7.15 PDFs in Chinese, Japanese, Hindi, Bengali and others come out right.
7.16 The private screen fits the narrowest phone in every language.
7.17 The Play button goes back when a sound ends.
Building
7.18 The phone-test copy without the tester lock would have gone on a public branch. It no longer does. android-test-copy.yml.
7.19 New checks that make no app: app-checks.yml and device-checks.yml.

=====================================================================
8. ALREADY BUILT BEFORE TODAY'S AUDIT. DON'T BUILD AGAIN
=====================================================================
- The Round Table: user in the center, AIs around, a lead AI, up to 3 AIs free and 8 paid (since Dec 31, 2026 the device decides, the same on both plans), a color and face for each.
- One screen at a time on small screens. Open and close on windows.
- Group chat, asking one AI, private talk with one AI, extra rounds, shared plan with a yes for every change.
- Bots, teams, dispatcher and false-information filter.
- Watchdog, check claims, combine answers, review.
- The user's own keys: ChatGPT, Claude, Gemini, Perplexity, GPT-OSS (Groq), Mistral, SEA-LION, and Ollama on their own computer.
- Trying again for up to 60 seconds, and offering another AI, which always asks first.
- Plus button: camera, photos, video, files, sources, connections, project, picture, web search, research, think, study, editor, style.
- Writing editor, mixer, sound editor, video editor, Gallery. Mixer, sound and video editors work on Android only.
- Finished work, Word and PDF downloads into folders by kind, email, copying a whole chat three ways.
- Google Drive, Docs, Calendar, OneDrive, GitHub by link. Zoom, Meet and other calls by link.
- Sign-up with an email code, 18 and over, no card. Waiting list. Safety checks, crisis help, reports, owner alerts.
- 10 free hours a week and 20 messages a day. Unused accounts deleted after 6 months, with a warning.
- Tester lock with codes, Help with search, fonts, light and dark, text size.

=====================================================================
9. CARL'S DECISIONS. DON'T CHANGE THESE
=====================================================================
- The approved home screen is locked. Nothing is added to it.
- Not wanted: answer again, thumbs up and down, chat archive, search inside a chat, CollabRater's own voice, showing chats inside the AI companies' own apps.
- B² keeps no user files, chats or backups.
- No card at sign-up. The app always asks before it replaces an AI.
- Free: 10 hours a week, 20 messages a day. Paid: $5 since Dec 31, 2026, before that $2.50 (India $1.50, South America $1.00).
- Android 9 and newer. iPhones from 2018. Ubuntu 22.04 and newer. Fire tablets later.
- The name is CollabRater, with a capital C and a capital R. The address in the Legal notice stays.
- The page that makes tester codes stays private with Carl. The store signing key never goes into the project or a chat.
The full list is in records/DECISION_REGISTER.md.

=====================================================================
10. STILL OPEN
=====================================================================
Needs a decision from Carl
10.1 Messages answered with a user's own key are not counted, but the app shows "20 messages left". Count them or change the words?
10.2 Someone else who signs in on the same device can see the chats kept on it.
10.3 A paid table holds 8 AIs. Carl once said "as many as they wish".
10.4 The iPhone, iPad and Mac icon, and the website, are still in the old green. The app's icon is indigo.
Faults and risks
10.5 The app shows a sample ad. There is no ad company yet.
10.6 The website has no links to the terms and privacy pages yet.
10.7 The safety notice says a person may review the messages. The server never keeps the words, so there is nothing to review.
10.8 Someone blocked or waiting can't delete their own account.
10.9 A changed copy of the app could skip the safety check, because the checked words are not compared with the words sent to the AI.
10.10 The $2 card charge that unblocks an account is not connected on the real server.
10.11 Files from earlier messages are not sent again to the AIs in later ones.
10.12 Very long chats redraw completely and may get slow. All work is kept in one file.
10.13 The exact versions of the building parts are not pinned, so two builds can differ.
Not built
10.14 Missing: scheduled items, personal finances, GIFs.
10.15 Partly done from the 95-item list: numbers 15, 22, 38, 50, 67, 69, 70, 73, 74 and 90.
Needs people, accounts or devices
10.16 Fluent readers for 33 languages. Store accounts. The real server and email. Real devices of every kind.

=====================================================================
11. WHAT WE NEED FROM YOU NOW, IN THIS ORDER
=====================================================================
11.1 F19: read section 3 against the code. Say confirmed, or give file, line and correction.
11.2 F20: the same with section 4.
11.3 F21: the same with section 5.
11.4 F28: the website in 33 languages.
11.5 Then section 10, and anything new as F29 and up.
