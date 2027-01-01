# CollabRater

Code for CollabRater, a B² product. Read `records/HANDOVER.md` first: what is done, what is open, and which files are made by scripts. The plan lives in the CollabRater staged build plan and developer specification.

## What is built

`server/` holds sign-in, billing and the website's account pages. `app/` holds the Flutter app: sign-in, group chat, lead AI and supporting AIs, shared plan, both AI lists, users' own keys, writing editor, voice, files, web search, combined answer, watchdog, code review, projects, Word and PDF export, teams of bots, private conversations, finished work, attachments, limits, plans, ads space, safety checks, backup and settings.

`app/lib/team.dart` runs the teams: the dispatcher asks two questions, the user approves the list of jobs, bots work, managers check and report, and the last AI at the table filters false information. Bots run only on the user's own keys. The app never tracks what AI companies charge.

`app/lib/media.dart`, `app/lib/sound.dart` and the Android part in `MainActivity.kt` are the mixer and the sound and video editors. They work on Android only.

`app/lib/agreements.dart` holds the terms and the privacy statement. Change `agreementVersion` whenever the words change, and everyone is asked again.

`tools/words.txt` holds most of the app's words in English and German. `tools/languages/` holds the 31 other languages, one file each, and the server's emails. After a change, run `python3 tools/make_words.py`, then `python3 tools/make_languages.py`. It names every word that is missing or damaged. Then run `python3 tools/make_web.py`, which gives the website the same words.

`app/lib/colors.dart` holds the 160 colors and the one each AI starts with. The user can change an AI's color by tapping the palette in its box under the Round Table. Every message keeps the color it was written in.

`app/assets/faces/` holds a made-up face for each AI, drawn by `tools/make_faces.py`. To use other pictures, replace the files and keep their names. Their background must be clear, because the app puts the AI's color there.

On a small screen, one screen shows at a time: the chat, the Round Table or one AI's conversation. On a big screen, the AI windows sit around the user like people at a table. `app/lib/windows.dart` holds both.

The help menu, the questions and answers and the 100 loading tips are in `tools/help/`, in all 33 languages. Lines starting with `! ` describe pictures still to be drawn. After a change, run `python3 tools/make_help.py`.

| Step | What it does |
| --- | --- |
| Country check | Uses where the person is, never their language. The US is the only open country. Unclear signals go to review |
| Age check | Asks birth month and year, keeps only "18 or over". Someone turning 18 waits until that month is over |
| Safety notice | Must be accepted. The wording is a draft until the lawyer approves it |
| Email code | Six digits, works once, lasts 10 minutes, five tries |
| Waiting list | 200 new accounts a day, then people wait their turn |
| Account | Signed-in devices, sign out, sign out everywhere, delete account |

There are no passwords.

### Built-in AIs, limits and safety

| Part | What it does |
| --- | --- |
| Built-in AIs | Messages go through the server to the AI and back. The words are never stored or logged |
| Safety check | Runs on the server before a message goes out, and on each answer. If it can't finish, nothing is sent |
| Counting | 20 messages a day and 10 active hours a week on the free plan. The server's count decides. Someone in crisis is never cut off |
| Red alerts | Save the kind of danger and the account, never the words, and email the owner. At most 5 alert emails a day |
| Reports | One per person per account. A report alone blocks nobody |
| Blocking | Under 18: undone by email code plus a $2 card charge. Blocked by the owner: only the owner can undo it |
| Country prices | India $1.50, South America $1, everywhere else $2.50. Change with `COUNTRY_PRICES`. Each app store must be set to the same prices |
| Daily backup | Account records only, locked with `BACKUP_KEY`, kept 14 days. `server/tools/restore.js` brings one back, without anyone who deleted their account |

### Private dashboard

Open `/owner` on the website and sign in with an email listed in `OWNER_EMAILS`. It shows red alerts, reports, sign-ups to check, today's numbers, blocked accounts and the last backup. Everyone else is told the page does not exist. The sign-in lasts 12 hours.

### Billing

| Where people pay | State |
| --- | --- |
| Website and Linux | Built for Stripe and tested with a pretend Stripe. **Switched off** until the owner's Stripe account is ready |
| Google Play, Apple, Microsoft | Written and tested with pretend stores: buying, restoring, renewal, cancelling, refunds. **Switched off** until each store's settings are in `server/wrangler.toml`. Never tried with a real purchase |
| Amazon, Samsung | Not built |

Stripe turns on only when `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `STRIPE_PRICE_ID` and `SITE_URL` are all set. Use Stripe's test keys first. Until then, the website says payment isn't open yet.

## Try it on your own computer

1. Install Node.js 22.13 or newer from nodejs.org.
2. Open a terminal in the `server` folder.
3. Run `npm test`. Every line should say `ok`.
4. Run `npm start`, then open http://localhost:8787 to try the website.

On your own computer, codes are printed in the terminal instead of emailed.

## Try the Windows test copy

GitHub time costs money, so nothing builds by itself. A copy is built only when the code is pushed to the branch `build-android`, `build-windows` or `build-linux`, after Carl says so.

1. On github.com, open this repository and choose Actions.
2. Open the newest green run of "Windows test copy".
3. Under Artifacts, download `CollabRater-Windows-test-copy`.
4. Right-click the downloaded file and choose Extract All.
5. Open the new folder and run `collabrater.exe`. Windows may warn that the publisher is unknown, because test copies are not signed.

The download only appears after every test passes, including a walk through the real app on Windows.

In the test copy, the built-in AIs give practice answers, and no emails or payments happen. ChatGPT, Claude, Gemini and Perplexity are real once you add a key, and that company can charge you. Your work stays saved on the computer. Tap the yellow bar for test tools.

The Windows copy has the same tester lock as the Android copy, described below. Its number belongs to that one computer, and changes only if Windows is installed again.

## Try the Android test copy

1. On github.com, open this repository and choose Actions.
2. Open the newest green run of "Android test copy".
3. Under Artifacts, download `CollabRater-Android-test-copy`, open the zip and send the `.apk` file inside to the phone.
4. Open it on the phone. Android asks to allow installing from this source, and Play Protect may warn, because the copy is not from a store.

It needs Android 9 or newer. The download only appears after the app has been used, saved a file and been installed on two pretend phones, one old and small and one new.

**The tester lock.** The test copy shows a number that belongs to that one phone, and stays shut until it gets a code for that number. Carl makes codes on his private "Tester codes" page, and each one ends on a set day. The copy can still be passed on, but it won't open anywhere else. A factory reset gives a phone a new number, so it needs a new code. The app holds only `TESTER_KEY`, which checks codes and can't make them. A build without `TESTER_KEY` has no lock, which is how the store copy must be built.

**How it is made.** The Android project is created fresh each time by `tools/make_android.sh`, from the parts in `app/platform/android/`. The app's permanent name is `com.bsquared.collabrater` and can never change once it is in a store; test copies add `.test`. The signing key in this repository is for test copies only. The store key must never be put in this repository or in a chat, and a copy must be kept safe. PDFs use open fonts that look like Arial, Times New Roman and the others; their licences are in the app.

## Try the Mac test copy, and the iPhone and iPad app

GitHub builds these from "Apple test copy" under Actions. A Mac minute uses ten of the free GitHub minutes, so it runs only for work on the `apple-app` branch, or when started by hand with Run workflow.

- **Mac:** download `CollabRater-Mac-test-copy`, open the zip, and open CollabRater. It is not signed by a paid Apple account, so the Mac blocks it the first time. Go to System Settings, Privacy & Security, and choose Open Anyway. It has the same tester lock. Opening a newer test copy may bring up the Mac's own question about the keychain.
- **iPhone and iPad:** the app builds and is tested on a pretend iPhone, but nobody can install it until there is a paid Apple Developer account to sign it. Deleting the app there gives the device a new tester number.

`tools/make_apple.py` makes both projects fresh each time from `app/platform/apple/`. Speaking to the AIs uses Apple's own speech recognition. Apple's payment is written and not yet tried with a real purchase.

## Try the Linux test copy

GitHub builds it from "Linux test copy" under Actions. Download `CollabRater-Linux-test-copy`, open the zip, then open the `.deb` file inside and choose Install. It works on Ubuntu 22.04 or newer and systems built on it, such as Linux Mint 21, and on Debian 12, with an ordinary 64-bit Intel or AMD processor. It has the same tester lock.

- **Passwords and keys** go in the system's own password storage. If there is none, they go in a file only that user's account can open, which is weaker.
- **Reading aloud** uses Speech Dispatcher, which most Linux desktops come with.
- **Talk and voice typing** use the app's own ear. The sound never leaves the computer. The microphone needs `arecord` from the package alsa-utils, which the installer brings along, or `parecord`. A copy made without the ears hides both buttons.
- **Payment** is the Stripe one described above, and is switched off.

`tools/make_linux.py` makes the project fresh each time and packs the installer.

## Before real people can use it

- A Cloudflare account on the free plan, with no card on file. It runs the server, the built-in AIs, the database and the backups.
- A domain name, so code emails can be sent from it.
- An email-sending account. The code is written for Resend's free plan. To use another company, change `server/src/email.js`.
- Cloudflare secrets: `CODE_SECRET` (32 or more random characters), `BACKUP_KEY` (64 characters, 0-9 and a-f), `RESEND_API_KEY`, `EMAIL_FROM` and `GEMINI_API_KEY`. Never put them in this repository or in a chat. Keep a copy of `BACKUP_KEY` somewhere safe: without it no backup can be opened.
- `OWNER_EMAILS` and `SITE_URL` in `server/wrangler.toml`.
- The database set up from `server/schema.sql`, the backup storage created, and both IDs in `server/wrangler.toml`.
- The lawyer's final safety notice and blocked-country list. The list in the code is a draft.
- A review by an experienced developer, as the build plan asks.
- A fluent speaker for each language. The translations were made by an AI and nobody has checked them yet.

The free Cloudflare plan gives 10,000 "neurons" a day for all users together. By our estimate that is roughly 40 to 60 messages a day to the built-in AIs. After that they stop until the next day, and nothing is billed.

## Not built yet

- Taking the $2 unblock charge. The rest of unblocking is built and tested with a pretend card
- Real purchases in Google Play, Apple and Microsoft. The code is written, the developer accounts are missing
- Stripe for the website and Linux: built, switched off, and left for last
- A real ad service. Until there is one, nothing in the app speaks of ads. `tools/test_no_ads.py` checks that
- EuroLLM and Apertus, which need a company that hosts them. They are only for Europe, which isn't open yet
- The owner's private dashboard is in English only, on purpose. The website is in all 33 languages
