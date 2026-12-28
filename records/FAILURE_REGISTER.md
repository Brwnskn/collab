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
| F10 | English shown instead of the user's language | OPEN | Happens for every missing phrase, Help and terms. Flutter's own buttons also fall back to English where Flutter lacks a language, such as Maltese. |
| F11 | Help incomplete | OPEN | See `help_missing`. |
| F12 | Language before registration | IMPLEMENTED, NOT TESTED | The app follows the device. A test for all 33 is written but has not run: GitHub is blocked (Q03). |
| F13 | Damaged AI answers | OPEN | Read in the code: the user is told the AI could not answer. A test that sends damaged answers is still to be written. |
| F14 | 60-second connection rule | OPEN | Today: 60 seconds to connect, then the error shows. No automatic retry. |
| F15 | Suggest another AI, free first | OPEN | Waits for Q01. |
| F16 | Limits and cost notices | IMPLEMENTED | Shown at keys, plans and bots. The notice for a replacement AI waits for Q01. |
| F17 | Who accepted which terms, kept on the server | OPEN | Confirmed: kept only on the device. |
| F18 | Plus menu | TEST PASSED, AUTOMATED | Every tool opened at three sizes. Pictures tested with a pretend company only. |
| F19 | Store payments | BLOCKED | Needs the store accounts. |
| F20 | Backup moved to another device | INDEPENDENT REVIEW REQUIRED | Automated test passes. Not tried on two real devices. |
| F21 | Microphone and voices | INDEPENDENT REVIEW REQUIRED | Tested with pretend speech only. |
| F22 | Handing over a conversation | TEST PASSED, AUTOMATED | Sending earlier files on request is not tested. |
| F23 | Terms and privacy in every language | OPEN | See `terms_missing`. Also needs legal review. |
| F24 | Automatic language check | IMPLEMENTED | `tools/check_languages.py`, in the build checks. |
| F25 | Free plan said 6 hours in English and German | FIXED | Now 10 hours everywhere. |
| F26 | A new chat after a long one could show an error | FIXED | Automated test. |
