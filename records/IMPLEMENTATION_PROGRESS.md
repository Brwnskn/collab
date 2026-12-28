# Progress
## Next task
Languages, all with the same rules. Work through LANGUAGE_COMPLETION.csv until nothing is missing:
1. App phrases: done in all 33.
2. Help (`tools/help/XX.txt`) and tips (`tools/help/tips.XX.txt`).
3. Terms and privacy (`tools/terms/XX.txt`).
Use the button names from `tools/languages/XX.txt`, so Help matches the screen.
Do not start a GitHub build until Carl answers Q03.

## Done in the last session
App phrases are finished in all 33 languages. Card removed from sign-up (D08). The app asks before replacing an AI (D09).
New Help and terms must follow the current English files, which no longer mention a card at sign-up.

How to do one language: `python3 tools/names_for_help.py XX` prints its button names beside the English ones. Write `tools/help/XX.txt` (12+ sections, 130 topics, same order as en.txt), `tools/help/tips.XX.txt` (100 different lines) and `tools/terms/XX.txt`, then run make_help.py, make_terms.py and check_languages.py.

## Tester guide (Dec 28, 2026)
The first Help section, "Tester guide", is Carl's one-page guide for testers, in all 33 languages. It took over the old topic about installing a test copy on Android. Take the whole section out of `tools/help/*.txt` before the store copy is built.
The tester code page now comes in all 33 languages too (words `tester…` in `tools/words.txt`, numbers 577 to 582). Not built yet.
Mexican Spanish: Carl raised it on Dec 28, 2026. Not needed for testing; add it before selling in Mexico or the US if he decides so.
