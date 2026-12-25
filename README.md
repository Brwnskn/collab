# CollabRater

Private code for CollabRater, a B² product. The plan lives in the CollabRater staged build plan and developer specification.

## What is built

`server/` holds sign-in, billing and the website's account pages. `app/` holds the Flutter app, which has the sign-in screens so far.

| Step | What it does |
| --- | --- |
| Country check | Uses where the person is, never their language. The US is the only open country. Unclear signals go to review |
| Age check | Asks birth month and year, keeps only "18 or over". Someone turning 18 waits until that month is over |
| Safety notice | Must be accepted. The wording is a draft until the lawyer approves it |
| Email code | Six digits, works once, lasts 10 minutes, five tries |
| Waiting list | 200 new accounts a day, then people wait their turn |
| Account | Signed-in devices, sign out, sign out everywhere, delete account |

There are no passwords.

### Billing

| Where people pay | State |
| --- | --- |
| Website and Linux | Built for Stripe and tested with a pretend Stripe. **Switched off** until the owner's Stripe account is ready |
| Google Play, Apple, Microsoft, Amazon, Samsung | The shared part is built: one purchase per account, no paying twice. Each store's own check is not built, because it needs that store's developer account and product |

Stripe turns on only when `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `STRIPE_PRICE_ID` and `SITE_URL` are all set. Use Stripe's test keys first. Until then, the website says payment isn't open yet.

## Try it on your own computer

1. Install Node.js 22.13 or newer from nodejs.org.
2. Open a terminal in the `server` folder.
3. Run `npm test`. Every line should say `ok`.
4. Run `npm start`, then open http://localhost:8787 to try the website.

On your own computer, codes are printed in the terminal instead of emailed.

## Try the Windows test copy

GitHub builds a test copy each time the app changes.

1. On github.com, open this repository and choose Actions.
2. Open the newest green run of "Windows test copy".
3. Under Artifacts, download `CollabRater-Windows-test-copy`.
4. Right-click the downloaded file and choose Extract All.
5. Open the new folder and run `collabrater.exe`. Windows may warn that the publisher is unknown, because test copies are not signed.

The test copy is for practice. It shows the sign-in code on the screen, sends nothing, and forgets everything when it closes.

## Before real people can use it

- A Cloudflare account on the free plan, with no card on file.
- A domain name, so code emails can be sent from it.
- An email-sending account. The code is written for Resend's free plan. To use another company, change `server/src/email.js`.
- `CODE_SECRET` (32 or more random characters), `RESEND_API_KEY` and `EMAIL_FROM`, set as Cloudflare secrets. Never put them in this repository or in a chat.
- The database set up from `server/schema.sql`, and its ID in `server/wrangler.toml`.
- The lawyer's final safety notice and blocked-country list. The list in the code is a draft.
- A review by an experienced developer, as the build plan asks.

## Not built yet

- The rest of the app: AI lists, group chat, shared plan, work tools, safety system and plans
- Menus in the other languages. English and German are written, and Arabic is a test of right-to-left layout. A fluent speaker must check them
- The 6-hour and 20-message limits, and ads
- Card purchases on the website in countries other than the US
- A way to approve people held for review (comes with the private dashboard)
- Blocking a suspected underage account, and the 50-cent unblock (needs Stripe)
- Daily backups
