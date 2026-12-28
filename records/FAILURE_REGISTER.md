# Failures and gaps
Status words: FIXED (proof given), NOT REPRODUCED, OPEN, BLOCKED.

| ID | What | Status | Proof or next step |
| --- | --- | --- | --- |
| F01 | SQLite numbered parameters | NOT REPRODUCED | Unchanged code passes on Node 22.24.0. The patch from the handoff was not needed. |
| F02 | Server tests failing | NOT REPRODUCED | 44 of 44 passed locally on Dec 27, 2026. |
| F03 | Russian emails missing | FIXED, NOT READ | Six emails written. Needs a fluent reader. |
| F04 | Emails missing in other languages | FIXED, NOT READ | See `emails_missing` in LANGUAGE_COMPLETION.csv. |
| F05 | Russian incomplete | FIXED, NOT READ | App, Help, tips, terms and privacy written. |
| F06 | European languages incomplete | OPEN | See LANGUAGE_COMPLETION.csv. |
| F07 | Turkish missing | OPEN | App and emails written. Help and terms are not. |
| F08 | Ukrainian missing | OPEN | App and emails written. Help and terms are not. |
| F09 | Asian languages incomplete | OPEN | App and emails written. Help and terms are not. |
| F10 | English shown instead of the user's language | OPEN | Happens for every missing phrase, Help and terms. Copy, Paste and the like now have Maltese and Irish words (app/lib/builtin_words.dart). The document editor's button hints may still be English in some languages: check in the next build. |
| F11 | Help incomplete | OPEN | See `help_missing`. |
| F12 | Language before registration | IMPLEMENTED, NOT TESTED | The app follows the device. A test for all 33 is written but has not run: GitHub is blocked (Q03). |
| F13 | Damaged AI answers | WRITTEN, NOT RUN | Broken, wrong-shaped, empty and web-page answers become a message to the user. A damaged list of models no longer escapes from the key page. Tests written; they run in the next build. |
| F14 | 60-second connection rule | WRITTEN, NOT RUN | Busy AIs and failed connections are tried again for up to 60 seconds in all (keepTrying in ai.dart). Wrong keys, empty accounts and day limits are not. Stop ends it at once. Tests run in the next build. |
| F15 | Suggest another AI, free first | IMPLEMENTED, NOT TESTED | A failed answer now offers Replace, free AIs first, and asks for a yes. Nothing switches by itself. Test written, not run (Q03). |
| F16 | Limits and cost notices | IMPLEMENTED, NOT TESTED | Shown at keys, plans, bots, and now when replacing an AI. |
| F17 | Who accepted which terms, kept on the server | FIXED ON THE SERVER | Table agreements, POST /v1/agree, deleted with the account; server test passes. The app side is written and runs in the next build. |
| F18 | Plus menu | TEST PASSED, AUTOMATED | Every tool opened at three sizes. Pictures tested with a pretend company only. |
| F19 | Store payments | BLOCKED | Needs the store accounts. |
| F20 | Backup moved to another device | INDEPENDENT REVIEW REQUIRED | Automated test passes. Not tried on two real devices. |
| F21 | Microphone and voices | INDEPENDENT REVIEW REQUIRED | Tested with pretend speech only. |
| F22 | Handing over a conversation | TEST PASSED, AUTOMATED | Sending earlier files on request is not tested. |
| F23 | Terms and privacy in every language | OPEN | See `terms_missing`. Also needs legal review. |
| F24 | Automatic language check | IMPLEMENTED | `tools/check_languages.py`, in the build checks. |
| F25 | Free plan said 6 hours in English and German | FIXED | Now 10 hours everywhere. |
| F26 | A new chat after a long one could show an error | FIXED | Automated test. |
| F27 | Card asked for at sign-up | IMPLEMENTED, NOT TESTED | Removed from the app, Help and terms in English, German, French and Russian. Test changed, not run (Q03). |
