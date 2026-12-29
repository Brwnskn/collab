# Failures and gaps
Status words: FIXED (proof given), NOT REPRODUCED, OPEN, BLOCKED.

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
| F10 | English shown instead of the user's language | WRITTEN, NOT RUN | Dec 28, 2026: the writing editor showed English button names, in part or in full, in da et ga hi lt lv mt nl pl pt sl tr, and Simplified words for Traditional Chinese. Now in app/lib/editor_words.dart, with a test. The "Default" font label now uses a translated word. Runs in the next build. |
| F11 | Help incomplete | FIXED, NOT READ | 130 topics and 100 tips in all 33. |
| F12 | Language before registration | IMPLEMENTED, NOT TESTED | The app follows the device. A test for all 33 is written but has not run: GitHub is blocked (Q03). |
| F13 | Damaged AI answers | SERVER PASSED, APP NOT RUN | A server test with four kinds of broken answers passes. The app side is written, with tests that run in the next build. |
| F14 | 60-second connection rule | WRITTEN, NOT RUN | Busy AIs and failed connections are tried again for up to 60 seconds in all (keepTrying in ai.dart). Wrong keys, empty accounts and day limits are not. Stop ends it at once. Tests run in the next build. |
| F15 | Suggest another AI, free first | IMPLEMENTED, NOT TESTED | A failed answer now offers Replace, free AIs first, and asks for a yes. Nothing switches by itself. Test written, not run (Q03). |
| F16 | Limits and cost notices | IMPLEMENTED, NOT TESTED | Shown at keys, plans, bots, and now when replacing an AI. |
| F17 | Who accepted which terms, kept on the server | FIXED ON THE SERVER | Table agreements, POST /v1/agree, deleted with the account; server test passes. The app side is written and runs in the next build. |
| F18 | Plus menu | TEST PASSED, AUTOMATED | Every tool opened at three sizes. Pictures tested with a pretend company only. |
| F19 | Store payments | OPEN: CODE WRITTEN, REAL VERIFICATION NEEDS EXTERNAL ACCOUNTS | Google Play, Apple and Microsoft on the server (server/src/stores.js) and in the app (app/lib/pay.dart, app/platform/windows/windows_help.cpp). Covers buying, restoring, renewal, cancelling, refunds, expiry, one purchase for one account, waiting payments. Tested with pretend stores. The Windows part also compiles and answers on a real Windows without a Store account. A Windows copy that is not from the Store uses the website's payment page. Never tried with a real store. |
| F20 | Backup moved to another device | CORRECTED, INDEPENDENT REVIEW REQUIRED | Four faults fixed: a chat that went on elsewhere brought nothing new; a document changed on both devices was dropped; a damaged backup could come back by half; the automatic backup could miss a new chat. Automated tests pass between two pretend devices. Not tried on two real devices. |
| F21 | Microphone and voices | CORRECTED, INDEPENDENT REVIEW REQUIRED | Two-way Talk now written for Windows, iPhone, iPad and Mac as well as Android. Linux has no speech recognition of its own, so it can't. Also fixed: Android stays silent on answers over 4,000 letters; stars, links and tables were read out; the microphone could hear the AIs; a voice that hung blocked everything; no voice was picked for some languages; an iPhone on silent. Tested with a pretend voice and microphone only. Real ones not tried. Apple's own permission questions are in all 33 languages. |
| F22 | Handing over a conversation | TEST PASSED, AUTOMATED | Sending earlier files on request is not tested. |
| F23 | Terms and privacy in every language | FIXED, NOT READ | Written in all 33. Also needs legal review. |
| F24 | Automatic language check | FIXED | tools/check_languages.py passes, and runs in the build checks. |
| F25 | Free plan said 6 hours in English and German | FIXED | Now 10 hours everywhere. |
| F26 | A new chat after a long one could show an error | FIXED | Automated test. |
| F27 | Card asked for at sign-up | WRITTEN, NOT RUN | Removed everywhere, all 33 languages. Test runs in the next build. |
| F28 | The website was in English only | CORRECTED, NOT READ BY FLUENT READERS | All 33 languages, from the app's own words (tools/make_web.py, server/public/words). A choice of language on every page. The owner's private dashboard stays in English. |
