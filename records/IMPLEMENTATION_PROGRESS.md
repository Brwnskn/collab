# Progress
## Next task
Languages, all with the same rules. Work through LANGUAGE_COMPLETION.csv until nothing is missing:
1. App phrases still in English for the languages listed there.
2. Help (`tools/help/XX.txt`) and tips (`tools/help/tips.XX.txt`).
3. Terms and privacy (`tools/terms/XX.txt`).
Use the button names from `tools/languages/XX.txt`, so Help matches the screen. Then F13, F17, F14.
Do not start a GitHub build until Carl answers Q03.

## Done in the last session
App phrases finished in Spanish, Italian, Portuguese, Dutch, Polish, Czech, Slovak, Swedish, Danish, Romanian, Croatian, Slovenian, Bulgarian and Finnish. Card removed from sign-up (D08). The app asks before replacing an AI (D09).
The 6 languages with missing app phrases (et hu ga lv lt mt) all miss the same 215: numbers 341-377, 392-470, 474-521 and 526-576 of `make_languages.py --list`.
New Help and terms must follow the current English files, which no longer mention a card at sign-up.
