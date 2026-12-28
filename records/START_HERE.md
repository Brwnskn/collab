# Start here
Read this first in every new session. These records are the source of truth, not anyone's memory of a conversation.

- `LANGUAGE_COMPLETION.csv` is made by `python3 tools/check_languages.py`. Never edit its counts by hand. Only `fluent_review` is set by hand, to DONE, after a fluent person has read that language.
- `FAILURE_REGISTER.md` lists every known problem and its proof.
- `MASTER_REQUIREMENTS.md` lists what was approved and how far it is.
- `DECISION_REGISTER.md` lists what Carl decided and what still needs him.
- `IMPLEMENTATION_PROGRESS.md` says what was done last and what comes next.

Branch: `next-build`. Starting point of this work: commit e3057c3 (Dec 27, 2026, 9:12 PM). The archive Carl sent back was compared with it and is identical.

## Build and test
Server: `cd server && npm test` (Node 22.13 or newer).
Languages: `python3 tools/make_words.py`, `make_languages.py`, `make_help.py`, `make_terms.py`, then `check_languages.py`. Add `--release` before a commercial release. It fails until all 33 are written and read by a fluent person.
App: GitHub Actions runs `flutter analyze`, `flutter test`, two pretend Android phones and Windows.
