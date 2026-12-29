# Progress
## Next task
ChatGPT checks F19, F20, F21 and F28 against records/HANDOVER.md. Claude fixes what it finds. No app is built until Carl says so.

## How to run the checks
Tests only, no app is made: push to `app-checks` (Flutter) or `device-checks` (Windows, iPhone and Mac parts). `cd server && npm test` for the server.
Words: `make_words.py`, `make_languages.py`, `make_help.py`, `make_web.py`, then `check_languages.py`.

## Tester guide (Dec 28, 2026)
The first Help section, "Tester guide", is Carl's one-page guide for testers, in all 33 languages. It took over the old topic about installing a test copy on Android. Take the whole section out of `tools/help/*.txt` before the store copy is built.
The tester code page now comes in all 33 languages too (words `tester…` in `tools/words.txt`, numbers 577 to 582). Not built yet.
Mexican Spanish: Carl raised it on Dec 28, 2026. Not needed for testing; add it before selling in Mexico or the US if he decides so.
