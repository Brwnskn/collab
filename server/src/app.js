import { hmac, sha256, randomToken, randomCode, sameText } from './crypto.js';
import { isAdult, validBirth } from './age.js';
import { checkCountry } from './country.js';
import { textsFor, pickLanguage } from './texts.js';
import { subscriptionIn } from './stripe.js';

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

// place(request) returns { country, region, network } and must come from a source the user cannot fake.
// stripe is missing until the Stripe account is connected.
// stores holds one checker per app store: async (proof) => { externalId, status, renews, paidUntil }.
// A checker must ask the store itself. The app's word that something was paid is never enough.
export function createApp({ db, config, sendEmail, place, stripe = null, stores = {}, clock = Date.now }) {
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
      if (signup.country === 'ok') {
        const { n } = await count(`accounts:${day()}`, 2 * DAY);
        const queue = await one("SELECT 1 AS yes FROM accounts WHERE status = 'waiting' LIMIT 1");
        status = n > config.newAccountsPerDay || queue ? 'waiting' : 'active';
      }
      account = { id: crypto.randomUUID(), status };
      await all(
        `INSERT INTO accounts (id, email, adult, status, notice_version, language, created_at)
         VALUES (?, ?, 1, ?, ?, ?, ?)`, account.id, email, status, signup.notice, signup.language, clock());
    }
    if (account.status !== 'active') return { status: account.status };
    return { status: 'active', token: await openSession(account.id, deviceName) };
  }

  async function signedIn(request) {
    const token = /^Bearer ([0-9a-f]{64})$/.exec(request.headers.get('authorization') ?? '')?.[1];
    const session = token && await one(
      `SELECT s.id, s.account_id, a.email FROM sessions s JOIN accounts a ON a.id = s.account_id
       WHERE s.token_hash = ? AND s.expires_at > ? AND a.status = 'active'`, await sha256(token), clock());
    if (!session) throw new Refusal(401, 'signed_out');
    return session;
  }

  // --- Billing ---

  async function saveSubscription(source, accountId, sub) {
    const row = await one(
      `INSERT INTO subscriptions (source, external_id, account_id, customer_id, status, renews, paid_until)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
       ON CONFLICT (source, external_id) DO UPDATE SET
         customer_id = coalesce(?4, customer_id), status = ?5, renews = ?6,
         paid_until = CASE WHEN ?5 = 'ended' THEN min(paid_until, ?8) ELSE coalesce(?9, paid_until) END
       WHERE account_id = ?3
       RETURNING account_id`,
      source, sub.externalId, accountId, sub.customerId ?? null, sub.status, sub.renews ? 1 : 0,
      sub.status === 'ended' ? 0 : sub.paidUntil ?? 0, clock(), sub.paidUntil ?? null);
    // One purchase belongs to one account and cannot be shared around.
    if (!row) throw new Refusal(409, 'purchase_in_use');
  }

  const paidRow = (accountId) => one(
    'SELECT source, status, renews, paid_until FROM subscriptions WHERE account_id = ? AND paid_until > ? ORDER BY paid_until DESC LIMIT 1',
    accountId, clock());
  const openRow = (accountId, source) => one(
    "SELECT external_id, customer_id FROM subscriptions WHERE account_id = ? AND source = ? AND status != 'ended' LIMIT 1",
    accountId, source);

  function needStripe() {
    if (!stripe) throw new Refusal(503, 'payment_not_connected');
    return stripe;
  }

  // Website and Linux: opens Stripe's own payment page.
  async function checkout(request) {
    const pay = needStripe();
    const me = await signedIn(request);
    // Nobody pays twice, whichever store they paid through first.
    if (await paidRow(me.account_id) || await openRow(me.account_id, 'stripe')) throw new Refusal(409, 'already_paid');
    await limit(`pay:${me.account_id}`, 10, HOUR);
    // Two quick taps open the same payment page instead of two.
    const attempt = await hmac(config.secret, `pay:${me.account_id}:${Math.floor(clock() / (10 * MINUTE))}`);
    try {
      return { url: (await pay.checkout({ id: me.account_id, email: me.email }, attempt)).url };
    } catch { throw new Refusal(503, 'payment_unavailable'); }
  }

  // Stripe's page to cancel, change the card or see receipts.
  async function manage(request) {
    const pay = needStripe();
    const me = await signedIn(request);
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
    let sub;
    try { sub = await stores[body.store](body.proof); } catch { throw new Refusal(503, 'payment_unavailable'); }
    if (!sub) throw new Refusal(402, 'purchase_not_valid');
    await saveSubscription(body.store, me.account_id, sub);
    return planOf(await paidRow(me.account_id));
  }

  const planOf = (row) => (row
    ? { plan: 'paid', paidThrough: row.source, renews: Boolean(row.renews), until: row.paid_until }
    : { plan: 'free' });

  async function deleteAccount(request) {
    const me = await signedIn(request);
    // Stop website payments first. If that fails, keep the account so the charge is not left running.
    const open = await openRow(me.account_id, 'stripe');
    if (open) {
      try { await needStripe().cancelNow(open.external_id); } catch { throw new Refusal(503, 'payment_unavailable'); }
    }
    // Only the buyer can cancel a store subscription, so the app must tell them where.
    const stillCharging = (await all(
      "SELECT source FROM subscriptions WHERE account_id = ? AND source != 'stripe' AND renews = 1 AND paid_until > ?",
      me.account_id, clock())).map((r) => r.source);
    await db.batch([
      db.prepare('DELETE FROM sessions WHERE account_id = ?').bind(me.account_id),
      db.prepare('DELETE FROM codes WHERE email = ?').bind(me.email),
      db.prepare('DELETE FROM subscriptions WHERE account_id = ?').bind(me.account_id),
      db.prepare('DELETE FROM accounts WHERE id = ?').bind(me.account_id),
    ]);
    return { done: true, cancelInStore: stillCharging };
  }

  const routes = {
    'GET /v1/health': async () => ({ status: 'working' }),
    'GET /v1/start': start,
    'POST /v1/age': age,
    'POST /v1/code': requestCode,
    'POST /v1/verify': verifyCode,
    'GET /v1/me': async (request) => {
      const me = await signedIn(request);
      return { email: me.email, ...planOf(await paidRow(me.account_id)) };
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
    'POST /v1/billing/checkout': checkout,
    'POST /v1/billing/manage': manage,
    'POST /v1/billing/stripe-news': stripeNews,
    'POST /v1/billing/store': storePurchase,
  };

  async function handle(request) {
    const route = routes[`${request.method} ${new URL(request.url).pathname}`];
    if (!route) return json(404, { error: 'not_found' });
    try {
      return json(200, await route(request));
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
    const waiting = await all(
      "SELECT id, email, language FROM accounts WHERE status = 'waiting' ORDER BY created_at, id LIMIT 10");
    let admitted = 0;
    for (const person of waiting) {
      if ((await count(`accounts:${day()}`, 2 * DAY)).n > config.newAccountsPerDay) break;
      if (!await takeEmail()) break;
      // Let them in only once the email has gone, so nobody is admitted without being told.
      try { await sendEmail({ to: person.email, ...textsFor(person.language).admitted() }); } catch { break; }
      await all("UPDATE accounts SET status = 'active' WHERE id = ? AND status = 'waiting'", person.id);
      admitted++;
    }
    return { admitted };
  }

  return { handle, tidy };
}
