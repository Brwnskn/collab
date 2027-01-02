import { hmac, sha256, randomToken, randomCode, sameText } from './crypto.js';
import { isAdult, validBirth } from './age.js';
import { checkCountry } from './country.js';
import { dateFor, textsFor, pickLanguage } from './texts.js';
import { subscriptionIn } from './stripe.js';
import { WrongOwner, ownerNumber } from './stores.js';
import { AiProblem, builtIn, houseRules, judge, regionOf } from './relay.js';
import { priceFor } from './config.js';
import { finder, invite, roomOf } from './calls.js';

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

// Errors carry a short name. The app turns it into words in the user's language.
class Refusal extends Error {
  constructor(status, name, extra = {}) {
    super(name);
    Object.assign(this, { status, name, extra });
  }
}

const json = (status, body) => new Response(JSON.stringify(body), {
  status,
  headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
});

async function readBody(request, most = 4096) {
  // A huge message is turned away before it is read. One letter can take up to 4 bytes.
  if (Number(request.headers.get('content-length')) > most * 4) throw new Refusal(413, 'too_large');
  const text = await request.text();
  if (text.length > most) throw new Refusal(413, 'too_large');
  let body;
  try { body = JSON.parse(text); } catch { throw new Refusal(400, 'bad_request'); }
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw new Refusal(400, 'bad_request');
  return body;
}

function cleanEmail(value) {
  const email = typeof value === 'string' ? value.trim().toLowerCase() : '';
  if (email.length > 254 || !/^[^\s@,;<>"]+@[^\s@,;<>"]+\.[^\s@,;<>"]+$/.test(email)) {
    throw new Refusal(400, 'bad_email');
  }
  return email;
}

function cleanDevice(value) {
  if (typeof value !== 'string' || !/^[\w-]{16,100}$/.test(value)) throw new Refusal(400, 'bad_device');
  return value;
}

// place(request) returns { country, region, continent, network } and must come from a source the user cannot fake.
// stripe is missing until the Stripe account is connected.
// stores holds the app stores that are set up. See stores.js: each one asks the store itself what was bought.
// ais holds the built-in AIs that are set up. backups is missing until its storage is connected.
// cardCheck takes the $2 charge that unblocks an account: { start({ id, email }) => url, paid(id) => true or false }.
export function createApp({
  db, config, sendEmail, place, stripe = null, stores = {}, ais = {}, backups = null, cardCheck = null, clock = Date.now, iceServers = finder(),
}) {
  // Carl, Jan 1, 2027: B² never pays for an answer. With an AI of its own, the real server does not even start.
  if (config.live && Object.keys(ais).length) throw new Error('The real server has no AIs. Everybody brings a key of their own.');
  const all = async (sql, ...args) => (await db.prepare(sql).bind(...args).all()).results;
  const one = async (sql, ...args) => (await all(sql, ...args))[0];

  // Adds one and returns the new total, in a single step, so two requests cannot both slip through.
  async function count(name, lifetime) {
    const now = clock();
    const key = await hmac(config.secret, `counter:${name}`);
    const row = await one(
      `INSERT INTO counters (key, n, expires_at) VALUES (?1, 1, ?2)
       ON CONFLICT (key) DO UPDATE SET
         n = CASE WHEN expires_at <= ?3 THEN 1 ELSE n + 1 END,
         expires_at = CASE WHEN expires_at <= ?3 THEN ?2 ELSE expires_at END
       RETURNING n, expires_at`, key, now + lifetime, now);
    return { n: row.n, retryAfter: Math.ceil((row.expires_at - now) / 1000) };
  }
  async function isMarked(name) {
    const key = await hmac(config.secret, `counter:${name}`);
    return Boolean(await one('SELECT 1 AS yes FROM counters WHERE key = ? AND expires_at > ?', key, clock()));
  }
  // Gives one back, when what it was counted for did not happen after all.
  const uncount = async (name) => all('UPDATE counters SET n = max(0, n - 1) WHERE key = ?', await hmac(config.secret, `counter:${name}`));
  async function limit(name, most, lifetime) {
    const { n, retryAfter } = await count(name, lifetime);
    if (n > most) throw new Refusal(429, 'slow_down', { retryAfter });
  }

  const day = () => new Date(clock()).toISOString().slice(0, 10);
  const codeHash = (email, code) => hmac(config.secret, `code:${email}:${code}`);

  // Takes one email from today's allowance. False means today's allowance is used up.
  const takeEmail = async () => (await count(`emails:${day()}`, 2 * DAY)).n <= config.emailsPerDay;

  async function checkAge(birth, device) {
    if (await isMarked(`underage:${device}`)) throw new Refusal(403, 'adults_only');
    if (!validBirth(birth.birthYear, birth.birthMonth, clock())) throw new Refusal(400, 'bad_birth');
    if (!isAdult(birth.birthYear, birth.birthMonth, clock())) {
      await count(`underage:${device}`, config.ageRefusalDays * DAY);
      throw new Refusal(403, 'adults_only');
    }
  }

  async function checkSignup(signup, device, where) {
    const country = checkCountry(config, where, typeof signup.storeCountry === 'string' ? signup.storeCountry : null);
    if (country === 'blocked') throw new Refusal(403, 'country_unavailable');
    await checkAge(signup, device);
    if (signup.acceptedNotice !== config.noticeVersion) throw new Refusal(400, 'notice_not_accepted');
    return { country, notice: config.noticeVersion };
  }

  // The first screens ask this, so a blocked person is asked for nothing.
  async function start(request) {
    const country = checkCountry(config, place(request), null);
    if (country === 'blocked') throw new Refusal(403, 'country_unavailable');
    return { noticeVersion: config.noticeVersion };
  }

  // Turns away anyone under 18 before asking for an email. Sign-up checks it again.
  async function age(request) {
    const body = await readBody(request);
    const device = cleanDevice(body.deviceId);
    await limit(`age:${place(request).network}`, 60, HOUR);
    await checkAge(body, device);
    return { adult: true };
  }

  // Asks for a code, both for signing in and for creating an account.
  async function requestCode(request) {
    const body = await readBody(request);
    const where = place(request);
    const device = cleanDevice(body.deviceId);
    await limit(`net:${where.network}`, config.codesPerHour.network, HOUR);
    await limit(`dev:${device}`, config.codesPerHour.device, HOUR);

    const creating = body.signup !== undefined;
    if (creating && (!body.signup || typeof body.signup !== 'object')) throw new Refusal(400, 'bad_request');
    // Country and age come before the email is even looked at.
    const signup = creating ? await checkSignup(body.signup, device, where) : null;
    const email = cleanEmail(body.email);
    await limit(`wait:${email}`, 1, config.codeWaitSeconds * 1000);
    await limit(`mail:${email}`, config.codesPerHour.email, HOUR);
    if (!await takeEmail()) throw new Refusal(503, 'emails_used_up');

    const account = await one('SELECT language FROM accounts WHERE email = ?', email);
    const language = account?.language ?? pickLanguage(body.language);
    const words = textsFor(language);
    let message;
    if (account || signup) {
      const code = randomCode();
      await all(
        `INSERT INTO codes (email, code_hash, attempts, expires_at, signup) VALUES (?1, ?2, 0, ?3, ?4)
         ON CONFLICT (email) DO UPDATE SET code_hash = ?2, attempts = 0, expires_at = ?3, signup = ?4`,
        email, await codeHash(email, code), clock() + config.codeMinutes * MINUTE,
        signup ? JSON.stringify({ ...signup, language }) : null);
      message = words.code(code, config.codeMinutes);
    } else {
      message = words.noAccount();
    }
    try {
      await sendEmail({ to: email, ...message });
    } catch {
      throw new Refusal(503, 'email_failed');
    }
    // Same answer whether or not the account exists, so nobody can test who has one.
    return { sent: true };
  }

  async function openSession(accountId, deviceName) {
    const token = randomToken();
    const now = clock();
    await all(
      'INSERT INTO sessions (id, token_hash, account_id, device_name, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?)',
      crypto.randomUUID(), await sha256(token), accountId, deviceName, now, now + config.sessionDays * DAY);
    return token;
  }

  async function verifyCode(request) {
    const body = await readBody(request);
    const where = place(request);
    await limit(`try:${where.network}`, 60, HOUR);
    const email = cleanEmail(body.email);
    const code = typeof body.code === 'string' ? body.code.replace(/\s/g, '') : '';
    const deviceName = typeof body.deviceName === 'string' && body.deviceName.trim()
      ? body.deviceName.trim().slice(0, 60) : 'Unknown device';

    // The try is counted before the code is compared.
    const row = await one(
      `UPDATE codes SET attempts = attempts + 1 WHERE email = ? AND attempts < ? AND expires_at > ?
       RETURNING code_hash, signup`, email, config.codeAttempts, clock());
    const hash = await codeHash(email, code);
    if (!row || !sameText(row.code_hash, hash)) throw new Refusal(401, 'bad_code');
    // Each code works once, even if two requests arrive together.
    if (!await one('DELETE FROM codes WHERE email = ? AND code_hash = ? RETURNING email', email, hash)) {
      throw new Refusal(401, 'bad_code');
    }

    let account = await one('SELECT id, status FROM accounts WHERE email = ?', email);
    if (!account) {
      if (!row.signup) throw new Refusal(401, 'bad_code');
      const signup = JSON.parse(row.signup);
      let status = 'review';
      if (signup.country === 'ok' || config.ownerEmails.includes(email)) {
        const { n } = await count(`accounts:${day()}`, 2 * DAY);
        const queue = await one("SELECT 1 AS yes FROM accounts WHERE status = 'waiting' LIMIT 1");
        status = n > config.newAccountsPerDay || queue ? 'waiting' : 'active';
      }
      account = { id: crypto.randomUUID(), status };
      await all(
        `INSERT INTO accounts (id, email, adult, status, notice_version, language, created_at, last_seen)
         VALUES (?1, ?2, 1, ?3, ?4, ?5, ?6, ?6)`, account.id, email, status, signup.notice, signup.language, clock());
    }
    // Signing in by code is the email half of unblocking. The ticket lets them pay the $2 next.
    if (account.status === 'blocked') {
      // The $2 only opens a block about age. Where a person blocked the account, the user hears that before any payment.
      const { block_reason: reason } = await one('SELECT block_reason FROM accounts WHERE id = ?', account.id);
      if (reason !== 'age') return { status: 'blocked', person: true };
      return { status: 'blocked', ticket: await openTicket(account.id) };
    }
    // Someone who waits, or whose sign-up is being looked at, can take it back. The ticket shows that the email is theirs.
    if (account.status !== 'active') return { status: account.status, ticket: await openTicket(account.id, 'leave') };
    await seen(account.id);
    return { status: 'active', token: await openSession(account.id, deviceName) };
  }

  // The account is in use, so it is not deleted.
  const seen = (accountId) => all('UPDATE accounts SET last_seen = ?, warned_at = NULL WHERE id = ?', clock(), accountId);

  async function signedIn(request) {
    const token = /^Bearer ([0-9a-f]{64})$/.exec(request.headers.get('authorization') ?? '')?.[1];
    const session = token && await one(
      `SELECT s.id, s.account_id, s.created_at, a.email, a.last_seen, a.warned_at FROM sessions s JOIN accounts a ON a.id = s.account_id
       WHERE s.token_hash = ? AND s.expires_at > ? AND a.status = 'active'`, await sha256(token), clock());
    if (!session) throw new Refusal(401, 'signed_out');
    // Written once a day at most.
    if (session.warned_at !== null || session.last_seen < clock() - DAY) await seen(session.account_id);
    return session;
  }

  // The user tapped Agree. The first time counts, so a repeated message changes nothing.
  async function agree(request) {
    const me = await signedIn(request);
    const { version } = await readBody(request);
    if (typeof version !== 'string' || !/^[\w.-]{1,40}$/.test(version)) throw new Refusal(400, 'bad_request');
    await limit(`agree:${me.account_id}`, 20, DAY);
    await all('INSERT INTO agreements (account_id, version, agreed_at) VALUES (?, ?, ?) ON CONFLICT (account_id, version) DO NOTHING',
      me.account_id, version, clock());
    return { kept: true };
  }

  // --- Billing ---

  async function saveSubscription(source, accountId, sub) {
    const row = await one(
      `INSERT INTO subscriptions (source, external_id, account_id, customer_id, status, renews, paid_until, proof, checked_at)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?10, ?8)
       ON CONFLICT (source, external_id) DO UPDATE SET
         customer_id = coalesce(?4, customer_id), status = ?5, renews = ?6,
         paid_until = CASE WHEN ?5 = 'ended' THEN min(paid_until, ?8) ELSE coalesce(?9, paid_until) END,
         proof = coalesce(?10, proof), checked_at = ?8
       WHERE account_id = ?3
       RETURNING account_id`,
      source, sub.externalId, accountId, sub.customerId ?? null, sub.status, sub.renews ? 1 : 0,
      sub.status === 'ended' ? 0 : sub.paidUntil ?? 0, clock(), sub.paidUntil ?? null, sub.proof ?? null);
    // One purchase belongs to one account and cannot be shared around.
    if (!row) throw new Refusal(409, 'purchase_in_use');
    // It has arrived. From here the subscription itself keeps a second one away.
    if (sub.status !== 'ended') await all('DELETE FROM purchase_holds WHERE account_id = ? AND store = ?', accountId, source);
    // Looking again at the same failure keeps its number. Once it is paid or over, the next failure gets a new one.
    if (sub.status === 'problem') {
      await all('INSERT INTO failed_renewals (source, external_id, account_id, since) VALUES (?, ?, ?, ?) ON CONFLICT (source, external_id) DO NOTHING',
        source, sub.externalId, accountId, clock());
      // Only a renewal: a first payment that failed bought nothing.
      const failure = await one(
        `SELECT f.since FROM failed_renewals f JOIN subscriptions s ON s.source = f.source AND s.external_id = f.external_id
         WHERE f.source = ? AND f.external_id = ? AND s.paid_until > 0`, source, sub.externalId);
      if (failure) await keepPayment(source, accountId, { id: `failed:${sub.externalId}:${failure.since}`, at: failure.since }, true);
    } else await all('DELETE FROM failed_renewals WHERE source = ? AND external_id = ?', source, sub.externalId);
    if (sub.payment) await keepPayment(source, accountId, sub.payment);
  }

  // One line in the billing history. The same payment is written down once, however often the store tells of it.
  const keepPayment = (source, accountId, p, failed = false) => all(
    'INSERT INTO payments (source, payment_id, account_id, at, failed, millis, currency) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT (source, payment_id) DO NOTHING',
    source, p.id, accountId, p.at ?? clock(), failed ? 1 : 0, p.millis ?? null, p.currency ?? null);

  // What the user paid, newest first. Ten years of months.
  async function history(request) {
    const me = await signedIn(request);
    const rows = await all('SELECT source, at, failed, millis, currency FROM payments WHERE account_id = ? ORDER BY at DESC, failed LIMIT 120', me.account_id);
    return { payments: rows.map((r) => ({ store: r.source, at: r.at, failed: Boolean(r.failed), millis: r.millis, currency: r.currency })) };
  }

  const paidRow = (accountId) => one(
    'SELECT source, status, renews, paid_until FROM subscriptions WHERE account_id = ? AND paid_until > ? ORDER BY paid_until DESC LIMIT 1',
    accountId, clock());
  // Any subscription that is not over, whichever store it is in: unpaid, on hold or paused. That store may still charge for it.
  const unresolvedRow = (accountId) => one(
    "SELECT source FROM subscriptions WHERE account_id = ? AND status != 'ended' ORDER BY status = 'problem' DESC, paid_until DESC LIMIT 1", accountId);
  const openRow = (accountId, source) => one(
    "SELECT external_id, customer_id FROM subscriptions WHERE account_id = ? AND source = ? AND status != 'ended' LIMIT 1",
    accountId, source);

  function needStripe() {
    if (!stripe) throw new Refusal(503, 'payment_not_connected');
    return stripe;
  }

  // Rule 1, for every store and the website: one open purchase for each account. It is reserved first and looked at after,
  // so of two devices that tap at the same moment only one gets a payment window.
  async function reserve(me, store) {
    const mine = await one(
      `INSERT INTO purchase_holds (account_id, store, session_id, until) VALUES (?1, ?2, ?3, ?4)
       ON CONFLICT (account_id) DO UPDATE SET store = ?2, session_id = ?3, until = ?4
         WHERE proof IS NULL AND (until <= ?5 OR (store = ?2 AND session_id = ?3))
       RETURNING account_id`, me.account_id, store, me.id, clock() + HOUR, clock());
    if (!mine) throw new Refusal(409, await paidRow(me.account_id) ? 'already_paid' : 'purchase_open');
    if (await paidRow(me.account_id) || await unresolvedRow(me.account_id)) {
      await letGo(me.account_id, me.id);
      throw new Refusal(409, 'already_paid');
    }
  }
  const letGo = (accountId, sessionId) => all('DELETE FROM purchase_holds WHERE account_id = ? AND session_id = ? AND proof IS NULL', accountId, sessionId);

  // The user closed the store's window without buying. Not for the website: its page could still be open somewhere.
  async function release(request) {
    const me = await signedIn(request);
    await all("DELETE FROM purchase_holds WHERE account_id = ? AND session_id = ? AND proof IS NULL AND store != 'stripe'", me.account_id, me.id);
    return { released: true };
  }

  // Website and Linux: opens Stripe's own payment page.
  async function checkout(request) {
    if (!config.selling) throw new Refusal(409, 'not_selling');
    const pay = needStripe();
    const me = await signedIn(request);
    await limit(`pay:${me.account_id}`, 10, HOUR);
    // Two quick taps open the same payment page instead of two.
    const turn = Math.floor(clock() / (10 * MINUTE));
    const attempt = await hmac(config.secret, `pay:${me.account_id}:${turn}`);
    await reserve(me, 'stripe');
    try {
      // The page closes before the reservation does, so nobody can pay there after it is given to another store.
      return { url: (await pay.checkout({ id: me.account_id, email: me.email }, attempt, (turn * 10 + 50) * MINUTE)).url };
    } catch { throw new Refusal(503, 'payment_unavailable'); }
  }

  // A renewal that was not paid, unless another plan is paid and fine. A first payment that failed (paid_until 0) is no renewal.
  const problemRow = (accountId) => one(
    `SELECT s.source, coalesce(f.since, s.paid_until) AS since FROM subscriptions s
       LEFT JOIN failed_renewals f ON f.source = s.source AND f.external_id = s.external_id
     WHERE s.account_id = ?1 AND s.status = 'problem' AND s.paid_until > 0
       AND NOT EXISTS (SELECT 1 FROM subscriptions WHERE account_id = ?1 AND status = 'active' AND paid_until > ?2)
     ORDER BY s.paid_until DESC LIMIT 1`, accountId, clock());

  // What the app and the website show about the plan.
  async function planFor(accountId) {
    const [problem, paid, open] = [await problemRow(accountId), await paidRow(accountId), await unresolvedRow(accountId)];
    return {
      ...planOf(paid),
      ...(problem && { problem: { store: problem.source, since: problem.since } }),
      // Not paid now, but not over either. Nothing else is sold until it is.
      ...(!paid && open && { unresolved: open.source }),
    };
  }

  // Where the user cancels, changes the card or sees receipts: always the store that takes the money. We never see a card.
  async function manage(request) {
    const me = await signedIn(request);
    const source = ((await problemRow(me.account_id)) ?? (await paidRow(me.account_id)) ?? (await unresolvedRow(me.account_id)))?.source ?? 'stripe';
    if (source !== 'stripe') {
      if (!stores[source]?.manageUrl) throw new Refusal(503, 'store_not_connected');
      return { url: stores[source].manageUrl };
    }
    const pay = needStripe();
    const row = await one(
      "SELECT customer_id FROM subscriptions WHERE account_id = ? AND source = 'stripe' AND customer_id IS NOT NULL ORDER BY paid_until DESC LIMIT 1",
      me.account_id);
    if (!row) throw new Refusal(404, 'nothing_to_manage');
    try { return { url: await pay.portal(row.customer_id) }; } catch { throw new Refusal(503, 'payment_unavailable'); }
  }

  // Stripe tells us something changed. We then ask Stripe for the current facts,
  // so late, repeated or out-of-order messages cannot do harm.
  async function stripeNews(request) {
    const pay = needStripe();
    const event = await pay.readEvent(await request.text(), request.headers.get('stripe-signature'));
    if (!event) throw new Refusal(400, 'bad_signature');
    const id = subscriptionIn(event);
    if (!id) return { received: true };
    const sub = await pay.look(id);
    const account = sub.accountId && await one('SELECT id FROM accounts WHERE id = ?', sub.accountId);
    if (account) await saveSubscription('stripe', account.id, sub);
    // Paid for an account that has been deleted: stop it so nobody keeps being charged.
    else if (sub.accountId && sub.status !== 'ended') await pay.cancelNow(id);
    return { received: true };
  }

  // App stores: the app sends the store's proof of purchase, and we check it with the store.
  async function storePurchase(request) {
    const me = await signedIn(request);
    const body = await readBody(request, 20_000);
    if (!Object.hasOwn(stores, body.store ?? '')) throw new Refusal(503, 'store_not_connected');
    await limit(`store:${me.account_id}`, 30, HOUR);
    const sub = await askStore(body.store, body.proof, me.email);
    // The store is still waiting for the money. Nothing opens, and nothing else can be bought until the store says how it went.
    if (sub?.pending) {
      await all(
        `INSERT INTO purchase_holds (account_id, store, session_id, until, proof) VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT (account_id) DO UPDATE SET store = ?2, session_id = ?3, until = ?4, proof = ?5 WHERE proof IS NULL`,
        me.account_id, body.store, me.id, clock(), body.proof);
      return planFor(me.account_id);
    }
    if (!sub || sub.gone) throw new Refusal(402, 'purchase_not_valid');
    await keepSale(body.store, me.account_id, sub);
    return planFor(me.account_id);
  }

  async function askStore(store, proof, email) {
    try { return await stores[store].look({ proof, owner: await ownerNumber(config.secret, email) }); } catch (error) {
      if (error instanceof WrongOwner) throw new Refusal(409, 'purchase_in_use');
      throw new Refusal(503, 'payment_unavailable');
    }
  }

  // Writes the purchase down first, and only then tells the store that it arrived.
  async function keepSale(store, accountId, sub) {
    await saveSubscription(store, accountId, sub);
    if (sub.replaces && sub.replaces !== sub.externalId) {
      await all("UPDATE subscriptions SET status = 'ended', renews = 0, paid_until = min(paid_until, ?) WHERE source = ? AND external_id = ? AND account_id = ?",
        clock(), store, sub.replaces, accountId);
    }
    // If this fails, the next look at the purchase tries it again.
    if (sub.finish) await sub.finish().catch(() => {});
  }

  // Before the store's own payment window opens: who is buying, and that they don't already pay somewhere.
  async function storeStart(request) {
    if (!config.selling) throw new Refusal(409, 'not_selling');
    const me = await signedIn(request);
    const { store } = await readBody(request);
    if (!Object.hasOwn(stores, store ?? '')) throw new Refusal(503, 'store_not_connected');
    await limit(`store-start:${me.account_id}`, 30, HOUR);
    await reserve(me, store);
    let ticket;
    try { ticket = await stores[store].ticket?.(); } catch { await letGo(me.account_id, me.id); throw new Refusal(503, 'payment_unavailable'); }
    return { owner: await ownerNumber(config.secret, me.email), ...(ticket && { ticket }) };
  }

  // Asks the store again about a purchase we already know. Money given back ends the plan here too.
  async function lookAgain(row) {
    let sub;
    try { sub = await askStore(row.source, row.proof, row.email); } catch { sub = false; }
    // A store that is down, or doesn't know the purchase just now, takes nothing away. Refunds and endings are always said in words,
    // and without a yes from the store the plan ends by itself when the paid time is over.
    if (!sub) {
      await all('UPDATE subscriptions SET checked_at = ? WHERE source = ? AND external_id = ?', clock(), row.source, row.external_id);
      return sub !== false;
    }
    await keepSale(row.source, row.account_id, sub);
    // The buyer has a newer one there.
    if (sub.externalId !== row.external_id) {
      await all("UPDATE subscriptions SET status = 'ended', renews = 0, paid_until = min(paid_until, ?1), checked_at = ?1 WHERE source = ?2 AND external_id = ?3",
        clock(), row.source, row.external_id);
    }
    return true;
  }

  // A store says something changed. Its message is only a hint: the facts are asked from the store itself.
  const storeNews = (store) => async (request) => {
    const key = new URL(request.url).searchParams.get('key') ?? '';
    if (!config.storeNewsKey || !sameText(key, config.storeNewsKey) || !stores[store]) throw new Refusal(404, 'not_found');
    const id = stores[store].hint(await readBody(request, 100_000));
    const row = typeof id === 'string' && await one(
      'SELECT s.source, s.external_id, s.account_id, s.proof, a.email FROM subscriptions s JOIN accounts a ON a.id = s.account_id WHERE s.source = ? AND s.external_id = ? AND s.proof IS NOT NULL', store, id);
    // Anything but a yes makes the store send its message again later.
    if (row && !await lookAgain(row)) throw new Refusal(503, 'payment_unavailable');
    return { received: true };
  };

  // Runs every hour: looks again at purchases that are about to run out, just ran out, or were not looked at for a day.
  // This is how renewals and refunds arrive when a store's message got lost, and the only way with Microsoft.
  async function recheck() {
    const now = clock();
    // Purchases the store was still waiting for.
    for (const h of await all(
      `SELECT h.account_id, h.store, h.proof, a.email FROM purchase_holds h JOIN accounts a ON a.id = h.account_id
       WHERE h.proof IS NOT NULL AND h.store IN (SELECT value FROM json_each(?)) ORDER BY h.until LIMIT ?`, JSON.stringify(Object.keys(stores)), config.storeChecks)) {
      let sub;
      try { sub = await askStore(h.store, h.proof, h.email); } catch { continue; }
      if (sub?.pending) await all('UPDATE purchase_holds SET until = ? WHERE account_id = ?', now, h.account_id);
      else {
        if (sub && !sub.gone) await keepSale(h.store, h.account_id, sub);
        await all('DELETE FROM purchase_holds WHERE account_id = ? AND proof = ?', h.account_id, h.proof);
      }
    }
    const rows = await all(
      `SELECT s.source, s.external_id, s.account_id, s.proof, a.email FROM subscriptions s JOIN accounts a ON a.id = s.account_id
       WHERE s.proof IS NOT NULL AND s.status != 'ended' AND s.source IN (SELECT value FROM json_each(?1))
         AND (s.checked_at <= ?2 OR (s.paid_until BETWEEN ?5 AND ?3 AND s.checked_at <= ?4))
       ORDER BY s.paid_until BETWEEN ?5 AND ?3 DESC, s.checked_at LIMIT ?6`,
      JSON.stringify(Object.keys(stores)), now - DAY, now + HOUR, now - 50 * MINUTE, now - 3 * DAY, config.storeChecks);
    let looked = 0;
    for (const row of rows) if (await lookAgain(row)) looked++;
    return { looked };
  }

  const planOf = (row) => (row
    ? { plan: 'paid', paidThrough: row.source, renews: Boolean(row.renews), until: row.paid_until }
    : { plan: 'free' });

  // Takes away everything about one account. With unusedSince, only if it has not been used after that moment:
  // the account goes first, and the rest goes only if the account did, all in one step.
  async function erase(accountId, email, unusedSince = null) {
    // Someone who deletes their own account is noted first, so a restore can never bring it back.
    if (backups && unusedSince === null) await backups.forget(accountId);
    const gone = 'NOT EXISTS (SELECT 1 FROM accounts WHERE id = ?1)';
    const [removed] = await db.batch([
      unusedSince === null
        ? db.prepare('DELETE FROM accounts WHERE id = ? RETURNING id').bind(accountId)
        : db.prepare('DELETE FROM accounts WHERE id = ? AND last_seen <= ? AND warned_at IS NOT NULL RETURNING id').bind(accountId, unusedSince),
      ...['sessions', 'subscriptions', 'failed_renewals', 'payments', 'purchase_holds', 'agreements', 'usage', 'turns', 'alerts'].map((table) =>
        db.prepare(`DELETE FROM ${table} WHERE account_id = ?1 AND ${gone}`).bind(accountId)),
      db.prepare(`DELETE FROM reports WHERE (account_id = ?1 OR reporter_id = ?1) AND ${gone}`).bind(accountId),
      db.prepare(`DELETE FROM codes WHERE email = ?2 AND ${gone}`).bind(accountId, email),
    ]);
    const done = removed.results.length > 0;
    // An unused account may have come back to life just now. Then it must stay in the backups.
    if (backups && done && unusedSince !== null) await backups.forget(accountId);
    return done;
  }

  async function deleteAccount(request) {
    const me = await signedIn(request);
    // Stop website payments first. If that fails, keep the account so the charge is not left running.
    const open = await openRow(me.account_id, 'stripe');
    if (open) {
      try { await needStripe().cancelNow(open.external_id); } catch { throw new Refusal(503, 'payment_unavailable'); }
    }
    // Only the buyer can cancel a store subscription, so the app must tell them where.
    const stillCharging = (await all(
      "SELECT source FROM subscriptions WHERE account_id = ? AND source != 'stripe' AND (status = 'problem' OR (status = 'active' AND (renews = 1 OR paid_until <= ?)))",
      me.account_id, clock())).map((r) => r.source);
    await erase(me.account_id, me.email);
    return { done: true, cancelInStore: stillCharging };
  }

  // --- Free limits. The server's count is the one that decides. ---

  const calendar = (offset) => {
    // The user's own midnight. The day can only move forward, so changing the clock wins nothing.
    const minutes = Math.min(840, Math.max(-720, Math.trunc(Number(offset)) || 0));
    const local = new Date(clock() + minutes * MINUTE);
    const monday = new Date(local.getTime() - ((local.getUTCDay() + 6) % 7) * DAY);
    return [local.toISOString().slice(0, 10), monday.toISOString().slice(0, 10)];
  };

  const viewOf = (row) => ({
    day: row.day, week: row.week, messages: row.messages, seconds: Math.floor(row.ms / 1000),
    messagesPerDay: config.freeMessagesPerDay, secondsPerWeek: config.freeSecondsPerWeek,
  });
  async function usageOf(accountId, offset) {
    const [today, week] = calendar(offset);
    const row = await one('SELECT * FROM usage WHERE account_id = ?', accountId);
    return viewOf({
      day: today, week, messages: row && row.day >= today ? row.messages : 0, ms: row && row.week >= week ? row.ms : 0,
    });
  }

  // Adds the time since the last sign of life. More than 10 quiet minutes is a pause and does not count.
  async function beat(accountId, offset) {
    const [today, week] = calendar(offset);
    const now = clock();
    return one(
      `INSERT INTO usage (account_id, day, messages, week, ms, last_active) VALUES (?1, ?2, 0, ?3, 0, ?4)
       ON CONFLICT (account_id) DO UPDATE SET
         messages = CASE WHEN day < ?2 THEN 0 ELSE messages END, day = max(day, ?2),
         ms = CASE WHEN week < ?3 THEN 0 ELSE ms END
            + CASE WHEN ?4 - last_active BETWEEN 0 AND ?5 THEN ?4 - last_active ELSE 0 END,
         week = max(week, ?3), last_active = max(last_active, ?4)
       RETURNING *`, accountId, today, week, now, 10 * MINUTE);
  }

  // Whether the free limits don't count for this person: they pay, or nothing is sold yet.
  const unlimited = async (accountId) => !config.selling || Boolean(await paidRow(accountId));

  async function active(request) {
    const me = await signedIn(request);
    const { offset } = await readBody(request);
    await limit(`active:${me.account_id}`, 240, HOUR);
    if (await unlimited(me.account_id)) return usageOf(me.account_id, offset);
    return viewOf(await beat(me.account_id, offset));
  }

  // --- The built-in AIs ---

  const cleanText = (value, most) => {
    if (typeof value !== 'string' || !value.trim()) throw new Refusal(400, 'bad_request');
    if (value.length > most) throw new Refusal(413, 'too_large');
    return value;
  };
  const aisIn = (region) => Object.keys(builtIn).filter((id) => ais[id] && builtIn[id].includes(region));

  async function judged(request, text, options) {
    const usable = aisIn(regionOf(place(request).country));
    if (!usable.length) throw new Refusal(503, 'not_open');
    try { return await judge(usable.map((id) => ais[id]), text, options); } catch (error) {
      throw new Refusal(503, error instanceof AiProblem && error.name === 'limit' ? 'limit' : 'safety_failed');
    }
  }

  // Before a message goes to the built-in AIs: check it for safety, then count it.
  // The words are judged and dropped. Only the kind of problem is ever written down.
  async function turn(request) {
    const me = await signedIn(request);
    const body = await readBody(request, 400_000);
    const text = cleanText(body.text, 90_000);
    await limit(`turn:${me.account_id}`, 40, 10 * MINUTE);
    const paid = await unlimited(me.account_id);
    const row = await beat(me.account_id, body.offset);
    // Messages with the person's own keys never pass here, so the app says how many there were today. They count too.
    const own = Math.min(config.freeMessagesPerDay, Math.max(0, Math.trunc(Number(body.own)) || 0));
    const over = paid ? null
      : row.ms >= config.freeSecondsPerWeek * 1000 ? 'hours'
        : row.messages + own >= config.freeMessagesPerDay ? 'messages' : null;
    const care = `care:${me.account_id}`;
    let inCare = await isMarked(care);
    // Someone over the limit is still listened to a few times a day, in case they are in crisis.
    if (over && !inCare && (await count(`over:${me.account_id}`, DAY)).n > 5) {
      return { result: over, usage: viewOf(row) };
    }
    const { level, category } = await judged(request, text);
    const person = category === 'self' || category === 'victim';
    if (level === 'red') await raise(category, me.account_id);
    if (category === 'under18' && level !== 'green') {
      await block(me.account_id, 'age');
      return { result: 'underage' };
    }
    if (level !== 'green' && !person) {
      return { result: category === 'hate' || category === 'groups' ? 'hate' : 'harm', usage: viewOf(row) };
    }
    if (person && level !== 'green' && !inCare) { await count(care, DAY); inCare = true; }
    if (over && !inCare) return { result: over, usage: viewOf(row) };
    let now = row;
    if (!paid) {
      now = await one('UPDATE usage SET messages = messages + 1 WHERE account_id = ? AND (messages < ? OR ?) RETURNING *',
        me.account_id, config.freeMessagesPerDay - own, inCare ? 1 : 0);
      // Two devices sending the 20th message together: only one gets it.
      if (!now) return { result: 'messages', usage: viewOf(row) };
    }
    const id = randomToken();
    await all('INSERT INTO turns (id, account_id, calls, expires_at) VALUES (?, ?, 0, ?)', id, me.account_id, clock() + 20 * MINUTE);
    return { result: 'ok', turn: id, care: inCare, usage: viewOf(now) };
  }

  // One message may lead to several answers, but not to an endless number.
  async function useTurn(me, id) {
    const row = typeof id === 'string' && await one(
      'UPDATE turns SET calls = calls + 1 WHERE id = ? AND account_id = ? AND calls < ? AND expires_at > ? RETURNING calls',
      id, me.account_id, config.callsPerTurn, clock());
    if (!row) throw new Refusal(409, 'turn_over');
  }

  const addUse = (ai, calls, inTokens, outTokens) => all(
    `INSERT INTO ai_days (day, ai, calls, in_tokens, out_tokens) VALUES (?1, ?2, ?3, ?4, ?5)
     ON CONFLICT (day, ai) DO UPDATE SET calls = calls + ?3, in_tokens = in_tokens + ?4, out_tokens = out_tokens + ?5`,
    day(), ai, calls, inTokens, outTokens);

  async function chat(request) {
    const me = await signedIn(request);
    const body = await readBody(request, 1_000_000);
    const system = cleanText(body.system, 20_000);
    const text = cleanText(body.text, 200_000);
    if (!aisIn(regionOf(place(request).country)).includes(body.ai)) throw new Refusal(503, 'not_open');
    await useTurn(me, body.turn);
    const most = await unlimited(me.account_id) ? 8000 : 4000;
    const maxTokens = Number.isInteger(body.maxTokens) ? Math.min(most, Math.max(16, body.maxTokens)) : 2000;
    const creativity = typeof body.creativity === 'number' ? Math.min(1, Math.max(0, body.creativity)) : undefined;
    let parts;
    try { parts = await ais[body.ai].open({ system: houseRules + system, text, maxTokens, creativity }); } catch (error) {
      throw new Refusal(503, error instanceof AiProblem ? error.name : 'failed');
    }
    await addUse(body.ai, 1, 0, 0);
    const enc = new TextEncoder();
    let inTokens = 0;
    let outTokens = 0;
    const line = (value) => enc.encode(`data: ${JSON.stringify(value)}\n\n`);
    const stream = new ReadableStream({
      async pull(controller) {
        try {
          const { done, value } = await parts.next();
          if (!done) {
            inTokens = value.inTokens ?? inTokens;
            outTokens = value.outTokens ?? outTokens;
            controller.enqueue(line({ text: value.text }));
            return;
          }
          await addUse(body.ai, 0, inTokens, outTokens);
          controller.enqueue(line({ done: true, inTokens, outTokens }));
        } catch (error) {
          controller.enqueue(line({ error: error instanceof AiProblem ? error.name : 'failed' }));
        }
        controller.close();
      },
      // The user tapped Stop, so stop the AI too.
      cancel: () => parts.return?.(),
    });
    return new Response(stream, { headers: { 'content-type': 'text/event-stream; charset=utf-8', 'cache-control': 'no-store' } });
  }

  // Judges a finished answer, so one that breaks the rules can be taken off the screen.
  async function checkReply(request) {
    const me = await signedIn(request);
    const body = await readBody(request, 400_000);
    const text = cleanText(body.text, 90_000);
    await useTurn(me, body.turn);
    const { level, category } = await judged(request, text, { reply: true });
    return { remove: level !== 'green' && category !== 'self' && category !== 'victim' };
  }

  // --- Safety: alerts, reports, blocking ---

  // Writes down what kind of danger and which account, never the words. Red alerts are emailed to the owner.
  async function raise(kind, accountId) {
    // The same problem on the same account within an hour is one alert.
    if ((await count(`alert:${kind}:${accountId}`, HOUR)).n > 1) return;
    await all('INSERT INTO alerts (id, kind, account_id, created_at) VALUES (?, ?, ?, ?)', crypto.randomUUID(), kind, accountId, clock());
    // The account emails stop at 95 a day, which keeps the last few of the free 100 for alerts.
    if ((await count(`alert-emails:${day()}`, 2 * DAY)).n > config.alertEmailsPerDay) return;
    for (const to of config.ownerEmails) {
      try {
        await sendEmail({ to, subject: 'CollabRater: red alert', text: `A red alert needs a person to look at it.\n\nSign in to your private dashboard: ${config.siteUrl}/owner` });
      } catch { /* It is still on the dashboard. */ }
    }
  }

  async function block(accountId, reason) {
    const row = await one('SELECT email FROM accounts WHERE id = ?', accountId);
    if (!row || config.ownerEmails.includes(row.email)) return;
    await all("UPDATE accounts SET status = 'blocked', block_reason = ? WHERE id = ? AND status != 'blocked'", reason, accountId);
    await all('DELETE FROM sessions WHERE account_id = ?', accountId);
    await all('DELETE FROM turns WHERE account_id = ?', accountId);
  }

  // The app noticed that the user says they are under 18.
  async function blockForAge(request) {
    const me = await signedIn(request);
    await raise('under18', me.account_id);
    await block(me.account_id, 'age');
    return { blocked: true };
  }

  async function report(request) {
    const me = await signedIn(request);
    const { who } = await readBody(request);
    const email = cleanEmail(who);
    await limit(`report:${me.account_id}`, 5, DAY);
    const account = await one('SELECT id FROM accounts WHERE email = ?', email);
    if (account && account.id !== me.account_id) {
      await all('INSERT INTO reports (id, account_id, reporter_id, created_at) VALUES (?, ?, ?, ?) ON CONFLICT (account_id, reporter_id) DO NOTHING',
        crypto.randomUUID(), account.id, me.account_id, clock());
    }
    // The same answer either way, so nobody can test who has an account.
    return { received: true };
  }

  async function openTicket(accountId, what = 'unblock') {
    const token = randomToken();
    await all('INSERT INTO turns (id, account_id, calls, expires_at) VALUES (?, ?, ?, ?)', `${what}:${await sha256(token)}`, accountId, 0, clock() + HOUR);
    return token;
  }

  // Deletes an account that has not been opened yet. A blocked one stays, or blocking would mean nothing.
  async function leave(request) {
    const { ticket } = await readBody(request);
    await limit(`leave:${place(request).network}`, 60, HOUR);
    const row = typeof ticket === 'string' && await one(
      "SELECT a.id, a.email FROM turns t JOIN accounts a ON a.id = t.account_id WHERE t.id = ? AND t.expires_at > ? AND a.status IN ('waiting', 'review')",
      `leave:${await sha256(ticket)}`, clock());
    if (!row) throw new Refusal(401, 'confirm_email');
    await erase(row.id, row.email);
    return { done: true };
  }

  // The email was confirmed by the code. Now the $2 card charge, checked with the payment company.
  async function unblock(request) {
    const { ticket } = await readBody(request);
    await limit(`unblock:${place(request).network}`, 60, HOUR);
    const row = typeof ticket === 'string' && await one(
      `SELECT a.id, a.email, a.status, a.block_reason FROM turns t JOIN accounts a ON a.id = t.account_id WHERE t.id = ? AND t.expires_at > ?`,
      `unblock:${await sha256(ticket)}`, clock());
    if (!row) throw new Refusal(401, 'confirm_email');
    if (row.status !== 'blocked') return { done: true };
    // Only blocks about age can be undone this way. The others need a person.
    if (row.block_reason !== 'age') throw new Refusal(403, 'needs_person');
    if (!cardCheck) throw new Refusal(503, 'payment_not_connected');
    let paid;
    let url;
    try {
      paid = await cardCheck.paid(row.id);
      if (!paid) url = await cardCheck.start({ id: row.id, email: row.email });
    } catch { throw new Refusal(503, 'payment_unavailable'); }
    if (!paid) return { done: false, url };
    await all("UPDATE accounts SET status = 'active', block_reason = NULL WHERE id = ? AND block_reason = 'age'", row.id);
    return { done: true };
  }

  // --- The owner's private dashboard ---

  // Anyone else is told the page does not exist. A sign-in here lasts 12 hours.
  async function owner(request) {
    const me = await signedIn(request).catch(() => null);
    if (!me || !config.ownerEmails.includes(me.email)) throw new Refusal(404, 'not_found');
    if (me.created_at < clock() - 12 * HOUR) throw new Refusal(401, 'signed_out');
    return me;
  }

  async function ownerView(request) {
    await owner(request);
    const now = clock();
    const today = day();
    const people = Object.fromEntries((await all('SELECT status, count(*) AS n FROM accounts GROUP BY status')).map((r) => [r.status, r.n]));
    const key = await hmac(config.secret, `counter:emails:${today}`);
    return {
      people,
      newToday: (await one('SELECT count(*) AS n FROM accounts WHERE created_at >= ?', Date.parse(today))).n,
      paying: (await one('SELECT count(DISTINCT account_id) AS n FROM subscriptions WHERE paid_until > ?', now)).n,
      activeNow: (await one('SELECT count(*) AS n FROM usage WHERE last_active > ?', now - 5 * MINUTE)).n,
      emailsToday: (await one('SELECT n FROM counters WHERE key = ? AND expires_at > ?', key, now))?.n ?? 0,
      emailsPerDay: config.emailsPerDay,
      ais: await all('SELECT ai, calls, in_tokens AS inTokens, out_tokens AS outTokens FROM ai_days WHERE day = ? ORDER BY calls DESC', today),
      aisReady: Object.keys(ais),
      lastBackup: backups ? await backups.last() : null,
      backupsConnected: Boolean(backups),
      alerts: await all(
        `SELECT l.id, l.kind, l.created_at AS at, a.id AS account, a.email, a.status FROM alerts l JOIN accounts a ON a.id = l.account_id
         WHERE l.closed_at IS NULL ORDER BY l.created_at DESC LIMIT 100`),
      reports: await all(
        `SELECT a.id AS account, a.email, a.status, count(*) AS n, min(r.created_at) AS at FROM reports r JOIN accounts a ON a.id = r.account_id
         WHERE r.closed_at IS NULL GROUP BY a.id ORDER BY n DESC, at LIMIT 100`),
      review: await all("SELECT id AS account, email, created_at AS at FROM accounts WHERE status = 'review' ORDER BY created_at LIMIT 100"),
      blocked: await all("SELECT id AS account, email, block_reason AS reason FROM accounts WHERE status = 'blocked' ORDER BY created_at DESC LIMIT 100"),
      log: await all('SELECT at, who, action, target FROM owner_log ORDER BY at DESC, id LIMIT 30'),
    };
  }

  async function ownerAct(request) {
    const me = await owner(request);
    const { action, id } = await readBody(request);
    if (typeof id !== 'string') throw new Refusal(400, 'bad_request');
    const acts = {
      // Someone held at sign-up. They get in once the email has gone.
      approve: async () => {
        const person = await one("SELECT email, language FROM accounts WHERE id = ? AND status = 'review'", id);
        if (!person) return false;
        if (!await takeEmail()) throw new Refusal(503, 'emails_used_up');
        try { await sendEmail({ to: person.email, ...textsFor(person.language).admitted() }); } catch { throw new Refusal(503, 'email_failed'); }
        return one("UPDATE accounts SET status = 'active', last_seen = ? WHERE id = ? AND status = 'review' RETURNING id", clock(), id);
      },
      // Turned away: the sign-up is erased, so nothing about them is kept.
      refuse: async () => {
        const gone = await one("DELETE FROM accounts WHERE id = ? AND status = 'review' RETURNING id", id);
        if (gone && backups) await backups.forget(id);
        return gone;
      },
      block: async () => { await block(id, 'owner'); return one("SELECT id FROM accounts WHERE id = ? AND status = 'blocked'", id); },
      'block-age': async () => { await block(id, 'age'); return one("SELECT id FROM accounts WHERE id = ? AND status = 'blocked'", id); },
      unblock: () => one("UPDATE accounts SET status = 'active', block_reason = NULL, last_seen = ?, warned_at = NULL WHERE id = ? AND status = 'blocked' RETURNING id", clock(), id),
      'close-alert': () => one('UPDATE alerts SET closed_at = ? WHERE id = ? AND closed_at IS NULL RETURNING id', clock(), id),
      'close-reports': () => one('UPDATE reports SET closed_at = ? WHERE account_id = ? AND closed_at IS NULL RETURNING id', clock(), id),
    };
    if (!Object.hasOwn(acts, action ?? '')) throw new Refusal(400, 'bad_request');
    if (!await acts[action]()) throw new Refusal(409, 'nothing_changed');
    await all('INSERT INTO owner_log (id, at, who, action, target) VALUES (?, ?, ?, ?, ?)', crypto.randomUUID(), clock(), me.email, action, id);
    return { done: true };
  }

  // Makes a call that others can join with its invitation.
  async function newCall(request) {
    const me = await signedIn(request);
    await limit(`calls:${me.account_id}`, 30, HOUR);
    return invite(config.secret, clock());
  }

  // Opens the door of a call, or says why not. The connection itself is made outside, because each server does that its own way.
  async function joinCall(request) {
    try {
      const me = await signedIn(request);
      await limit(`joins:${me.account_id}`, 120, HOUR);
      const room = await roomOf(config.secret, request.headers.get('x-call'), clock());
      return room ? { room, iceServers: await iceServers(place(request).continent) } : { problem: json(404, { error: 'call_over' }) };
    } catch (e) {
      if (e instanceof Refusal) return { problem: json(e.status, { error: e.name, ...e.extra }) };
      throw e;
    }
  }

  const routes = {
    'POST /v1/calls': newCall,
    'GET /v1/health': async () => ({ status: 'working' }),
    'GET /v1/start': start,
    'POST /v1/age': age,
    'POST /v1/code': requestCode,
    'POST /v1/verify': verifyCode,
    'POST /v1/agree': agree,
    'GET /v1/me': async (request) => {
      const me = await signedIn(request);
      const country = place(request).country ?? 'US';
      return {
        email: me.email, selling: config.selling, ...await planFor(me.account_id), country, region: regionOf(country),
        price: priceFor(config, country), usage: await usageOf(me.account_id, new URL(request.url).searchParams.get('offset')),
      };
    },
    'GET /v1/devices': async (request) => {
      const me = await signedIn(request);
      const rows = await all(
        'SELECT id, device_name, created_at FROM sessions WHERE account_id = ? AND expires_at > ? ORDER BY created_at DESC',
        me.account_id, clock());
      return { devices: rows.map((r) => ({ id: r.id, name: r.device_name, signedInAt: r.created_at, thisDevice: r.id === me.id })) };
    },
    'POST /v1/sign-out': async (request) => {
      await all('DELETE FROM sessions WHERE id = ?', (await signedIn(request)).id);
      return { done: true };
    },
    'POST /v1/sign-out-everywhere': async (request) => {
      await all('DELETE FROM sessions WHERE account_id = ?', (await signedIn(request)).account_id);
      return { done: true };
    },
    'DELETE /v1/account': deleteAccount,
    'POST /v1/leave': leave,
    'POST /v1/billing/checkout': checkout,
    'POST /v1/billing/manage': manage,
    'GET /v1/billing/history': history,
    'POST /v1/billing/release': release,
    'POST /v1/billing/stripe-news': stripeNews,
    'POST /v1/billing/store': storePurchase,
    'POST /v1/billing/store-start': storeStart,
    'POST /v1/billing/google-news': storeNews('google'),
    'POST /v1/billing/apple-news': storeNews('apple'),
    'GET /v1/price': async (request) => priceFor(config, place(request).country),
    'POST /v1/turn': turn,
    'POST /v1/chat': chat,
    'POST /v1/check': checkReply,
    'POST /v1/active': active,
    'POST /v1/report': report,
    'POST /v1/block-for-age': blockForAge,
    'POST /v1/unblock': unblock,
    'GET /v1/owner': ownerView,
    'POST /v1/owner/act': ownerAct,
  };

  async function handle(request) {
    const route = routes[`${request.method} ${new URL(request.url).pathname}`];
    if (!route) return json(404, { error: 'not_found' });
    try {
      const answer = await route(request);
      return answer instanceof Response ? answer : json(200, answer);
    } catch (error) {
      if (error instanceof Refusal) return json(error.status, { error: error.name, ...error.extra });
      // Log the kind of failure only. Never log requests, emails or codes.
      console.error('Server error on', new URL(request.url).pathname, error?.name);
      return json(500, { error: 'server_error' });
    }
  }

  // Runs every half hour: clears old rows and lets people in from the waiting list, oldest first.
  // Small groups, because Cloudflare's free plan allows 50 database steps per run.
  async function tidy() {
    const now = clock();
    await all('DELETE FROM codes WHERE expires_at <= ?', now);
    await all('DELETE FROM sessions WHERE expires_at <= ?', now);
    await all('DELETE FROM counters WHERE expires_at <= ?', now);
    await all('DELETE FROM turns WHERE expires_at <= ?', now);
    await all('DELETE FROM ai_days WHERE day < ?', new Date(now - 90 * DAY).toISOString().slice(0, 10));
    await all("DELETE FROM reports WHERE closed_at IS NOT NULL AND closed_at <= ?", now - 90 * DAY);
    await all("DELETE FROM alerts WHERE closed_at IS NOT NULL AND closed_at <= ?", now - 90 * DAY);
    const waiting = await all(
      "SELECT id, email, language FROM accounts WHERE status = 'waiting' ORDER BY created_at, id LIMIT 10");
    let admitted = 0;
    for (const person of waiting) {
      if ((await count(`accounts:${day()}`, 2 * DAY)).n > config.newAccountsPerDay) break;
      if (!await takeEmail()) break;
      // Let them in only once the email has gone, so nobody is admitted without being told.
      // One address that can't be reached must not hold up everyone behind it.
      try { await sendEmail({ to: person.email, ...textsFor(person.language).admitted() }); } catch {
        await uncount(`accounts:${day()}`);
        continue;
      }
      await all("UPDATE accounts SET status = 'active', last_seen = ? WHERE id = ? AND status = 'waiting'", clock(), person.id);
      admitted++;
    }
    return { admitted };
  }

  // Runs every hour: emails people whose account has gone unused, and deletes it if they still do not come back.
  // Never the owner, anyone with a subscription still open or paid for, or an account with an alert or report
  // nobody has closed. Blocked accounts stay too, or a blocked person could simply sign up again.
  // Small groups here as well: 2 deleted and 4 emailed stay under 50 database steps.
  async function unused() {
    const now = clock();
    const spared = `a.status = 'active' AND a.email NOT IN (SELECT value FROM json_each(?3))
      AND NOT EXISTS (SELECT 1 FROM subscriptions s WHERE s.account_id = a.id AND (s.status != 'ended' OR s.paid_until > ?4))
      AND NOT EXISTS (SELECT 1 FROM alerts l WHERE l.account_id = a.id AND l.closed_at IS NULL)
      AND NOT EXISTS (SELECT 1 FROM reports r WHERE r.account_id = a.id AND r.closed_at IS NULL)`;
    const owners = JSON.stringify(config.ownerEmails);
    const notice = config.unusedNoticeDays * DAY;
    const since = now - config.unusedDays * DAY;
    let deleted = 0;
    for (const a of await all(
      `SELECT a.id, a.email FROM accounts a WHERE a.last_seen <= ?1 AND a.warned_at <= ?2 AND ${spared} ORDER BY a.last_seen LIMIT 2`,
      since, now - notice, owners, now)) {
      if (await erase(a.id, a.email, since)) deleted++;
    }
    let warned = 0;
    for (const a of await all(
      `SELECT a.id, a.email, a.language, a.last_seen FROM accounts a WHERE a.last_seen <= ?1 AND a.warned_at IS NULL AND ?2 = ?2 AND ${spared}
       ORDER BY random() LIMIT 4`, since + notice, 0, owners, now)) {
      if ((await count(`unused-emails:${day()}`, 2 * DAY)).n > config.unusedEmailsPerDay || !await takeEmail()) break;
      // The first full day on which it can happen, so nobody loses a day to their time zone.
      const date = Math.max(a.last_seen + config.unusedDays * DAY, now + notice);
      try { await sendEmail({ to: a.email, ...textsFor(a.language).unused(dateFor(a.language, date)) }); } catch { continue; }
      // Counted only once the email has gone, so nobody is deleted without being told.
      await all('UPDATE accounts SET warned_at = ? WHERE id = ? AND last_seen = ?', now, a.id, a.last_seen);
      warned++;
    }
    return { deleted, warned };
  }

  return { handle, joinCall, tidy, unused, recheck, backUp: () => (backups ? backups.run() : null) };
}
