import test from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { openDatabase } from '../src/sqlite.js';
import { createStripe } from '../src/stripe.js';
import { hmac } from '../src/crypto.js';

const DAY = 86_400_000;
const sec = (ms) => Math.floor(ms / 1000);

// A pretend Stripe that remembers subscriptions, so no real money or account is used.
function setup({ stores } = {}) {
  const w = { now: Date.UTC(2026, 11, 25), subs: {}, calls: [], down: false, mail: [] };
  const fetcher = async (url, { method, body, headers }) => {
    if (w.down) return new Response('', { status: 500 });
    const path = url.replace('https://api.stripe.com/v1/', '').split('?')[0];
    w.calls.push({ method, path, fields: Object.fromEntries(new URLSearchParams(body ?? '')), key: headers['idempotency-key'] });
    if (path === 'checkout/sessions') return Response.json({ id: 'cs_1', url: 'https://checkout.stripe.com/x' });
    if (path === 'billing_portal/sessions') return Response.json({ url: 'https://billing.stripe.com/x' });
    const sub = w.subs[path.split('/')[1]];
    if (method === 'DELETE') sub.status = 'canceled';
    return Response.json(sub);
  };
  const db = openDatabase();
  w.db = db;
  w.app = createApp({
    db, stores, clock: () => w.now, place: () => ({ country: 'US', network: 'n' }),
    config: loadConfig({ CODE_SECRET: 'x'.repeat(32) }), sendEmail: async (m) => w.mail.push(m),
    stripe: createStripe({ secretKey: 'sk', webhookSecret: 'wh', priceId: 'price_1', siteUrl: 'https://site.test', clock: () => w.now, fetcher }),
  });
  w.call = async (method, path, body, token, headers = {}) => {
    const r = await w.app.handle(new Request(`http://x${path}`, { method,
      body: typeof body === 'string' ? body : body && JSON.stringify(body),
      headers: { ...(token && { authorization: `Bearer ${token}` }), ...headers } }));
    return { http: r.status, ...(await r.json()) };
  };
  w.join = async (email) => {
    await w.call('POST', '/v1/code', { email, deviceId: `device-${email.replace(/\W/g, '-')}-xxxxx`,
      signup: { birthYear: 1980, birthMonth: 1, acceptedNotice: 'draft-1' } });
    const { token } = await w.call('POST', '/v1/verify', { email, code: /\d{6}/.exec(w.mail.at(-1).text)[0] });
    return { token, id: db.raw.prepare('SELECT id FROM accounts WHERE email = ?').get(email).id };
  };
  w.news = async (event, { secret = 'wh', at = w.now } = {}) => {
    const text = JSON.stringify(event);
    const sig = await hmac(secret, `${sec(at)}.${text}`);
    return w.call('POST', '/v1/billing/stripe-news', text, null, { 'stripe-signature': `t=${sec(at)},v1=${sig}` });
  };
  w.sub = (accountId, extra = {}, id = 'sub_1') => {
    w.subs[id] = { id, status: 'active', customer: 'cus_1', metadata: { account_id: accountId },
      items: { data: [{ current_period_end: sec(w.now + 30 * DAY) }] }, ...extra };
    return w.news({ type: 'customer.subscription.updated', data: { object: { id } } });
  };
  return w;
}

test('someone signs up on the website, pays, and is upgraded', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).plan, 'free');
  assert.equal((await w.call('POST', '/v1/billing/checkout', {}, me.token)).url, 'https://checkout.stripe.com/x');
  const { fields } = w.calls[0];
  assert.equal(fields['subscription_data[metadata][account_id]'], me.id);
  assert.equal(fields['automatic_tax[enabled]'], 'true');
  assert.equal(fields['payment_method_options[card][request_three_d_secure]'], 'any');
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).plan, 'free', 'opening the payment page is not paying');
  await w.sub(me.id);
  const plan = await w.call('GET', '/v1/me', null, me.token);
  assert.deepEqual([plan.plan, plan.paidThrough, plan.renews], ['paid', 'stripe', true]);
  assert.equal((await w.call('POST', '/v1/billing/manage', {}, me.token)).url, 'https://billing.stripe.com/x');
});

test('a declined payment does not upgrade', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  await w.sub(me.id, { status: 'incomplete' });
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).plan, 'free');
});

test('a failed renewal keeps only the time already paid for', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  await w.sub(me.id);
  w.now += 30 * DAY - 1000;
  await w.sub(me.id, { status: 'past_due' });
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).plan, 'paid');
  w.now += 2000;
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).plan, 'free');
  assert.equal((await w.call('POST', '/v1/billing/checkout', {}, me.token)).error, 'already_paid', 'fix the card, do not buy twice');
});

test('canceling keeps the paid month, and ending stops it', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  await w.sub(me.id, { cancel_at_period_end: true });
  const plan = await w.call('GET', '/v1/me', null, me.token);
  assert.deepEqual([plan.plan, plan.renews], ['paid', false]);
  await w.sub(me.id, { status: 'canceled' });
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).plan, 'free');
  assert.ok((await w.call('POST', '/v1/billing/checkout', {}, me.token)).url, 'they can come back');
});

test('fake or old payment messages are refused', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  w.subs.sub_1 = { id: 'sub_1', status: 'active', metadata: { account_id: me.id }, items: { data: [{ current_period_end: sec(w.now + DAY) }] } };
  const event = { type: 'customer.subscription.updated', data: { object: { id: 'sub_1' } } };
  assert.equal((await w.news(event, { secret: 'wrong' })).error, 'bad_signature');
  assert.equal((await w.news(event, { at: w.now - 600_000 })).error, 'bad_signature');
  assert.equal((await w.call('POST', '/v1/billing/stripe-news', '{}')).error, 'bad_signature');
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).plan, 'free');
});

test('nobody pays twice, and two quick taps share one payment page', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  await w.call('POST', '/v1/billing/checkout', {}, me.token);
  await w.call('POST', '/v1/billing/checkout', {}, me.token);
  assert.equal(w.calls[0].key, w.calls[1].key);
  assert.deepEqual(w.calls[0].fields, w.calls[1].fields, 'Stripe refuses the same key with other words');
  const closes = Number(w.calls[0].fields.expires_at) * 1000;
  assert.ok(closes > w.now + 30 * 60_000 && closes < w.now + 3_600_000, 'longer than Stripe asks for, shorter than the reservation');
  await w.sub(me.id);
  assert.equal((await w.call('POST', '/v1/billing/checkout', {}, me.token)).error, 'already_paid');
});

test('deleting an account stops the charge first, and waits if it cannot', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  await w.sub(me.id);
  w.down = true;
  assert.equal((await w.call('DELETE', '/v1/account', null, me.token)).error, 'payment_unavailable');
  w.down = false;
  assert.equal((await w.call('DELETE', '/v1/account', null, me.token)).done, true);
  assert.equal(w.subs.sub_1.status, 'canceled');
  await w.sub('deleted-account', {}, 'sub_2');
  assert.equal(w.subs.sub_2.status, 'canceled', 'a payment for a deleted account is stopped');
});

test('app stores: checked with the store, one purchase per account', async () => {
  const w = setup({ stores: { google: { look: async ({ proof }) => (proof === 'good'
    ? { externalId: 'gp_1', status: 'active', renews: true, paidUntil: Date.UTC(2027, 0, 25) } : null) } } });
  const a = await w.join('a@example.com');
  const b = await w.join('b@example.com');
  const buy = (who, store, proof) => w.call('POST', '/v1/billing/store', { store, proof }, who.token);
  assert.equal((await buy(a, 'google', 'bad')).error, 'purchase_not_valid');
  assert.equal((await buy(a, 'google', 'good')).paidThrough, 'google');
  assert.equal((await buy(b, 'google', 'good')).error, 'purchase_in_use');
  assert.equal((await buy(a, 'apple', 'x')).error, 'store_not_connected');
  assert.equal((await w.call('POST', '/v1/billing/checkout', {}, a.token)).error, 'already_paid');
  assert.deepEqual((await w.call('DELETE', '/v1/account', null, a.token)).cancelInStore, ['google']);
});

test('billing needs a sign-in', async () => {
  const w = setup();
  for (const path of ['checkout', 'manage', 'store']) assert.equal((await w.call('POST', `/v1/billing/${path}`, {})).error, 'signed_out');
});

test('the date, a renewal that failed, and the page to change the card', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  const plan = () => w.call('GET', '/v1/me', null, me.token);
  assert.equal((await plan()).problem, undefined);
  assert.equal((await w.call('POST', '/v1/billing/manage', {}, me.token)).error, 'nothing_to_manage');
  await w.sub(me.id, { status: 'incomplete' });
  assert.equal((await plan()).problem, undefined, 'a first payment that failed is no failed renewal');
  const until = w.now + 30 * DAY;
  await w.sub(me.id);
  assert.deepEqual([(await plan()).until, (await plan()).renews, (await plan()).problem], [until, true, undefined]);
  w.now += 30 * DAY - 1000;
  await w.sub(me.id, { status: 'past_due' });
  assert.deepEqual([(await plan()).plan, (await plan()).problem], ['paid', { store: 'stripe', since: until - 1000 }]);
  w.now += 2000;
  assert.deepEqual([(await plan()).plan, (await plan()).problem], ['free', { store: 'stripe', since: until - 1000 }]);
  assert.equal((await w.call('POST', '/v1/billing/manage', {}, me.token)).url, 'https://billing.stripe.com/x');
  await w.sub(me.id);
  assert.deepEqual([(await plan()).plan, (await plan()).problem], ['paid', undefined], 'the card was changed');
  await w.sub(me.id, { status: 'past_due' });
  await w.sub(me.id, { status: 'canceled' });
  assert.deepEqual([(await plan()).plan, (await plan()).problem], ['free', undefined], 'it ended, so there is nothing to put right');
});

test('billing history: what was really paid, each payment once, failures too, and only the own ones', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  const other = await w.join('b@example.com');
  const list = async (who) => (await w.call('GET', '/v1/billing/history', null, who.token)).payments;
  const bill = (id, more = {}) => ({ latest_invoice: { id, status: 'paid', amount_paid: 549, currency: 'usd', created: sec(w.now), status_transitions: { paid_at: sec(w.now) }, ...more } });
  assert.deepEqual(await list(me), []);
  await w.sub(me.id, { status: 'incomplete', ...bill('in_0', { status: 'open', amount_paid: 0 }) });
  assert.deepEqual(await list(me), [], 'a first payment that failed bought nothing');
  const first = w.now;
  await w.sub(me.id, bill('in_1'));
  await w.sub(me.id, bill('in_1'));
  assert.deepEqual(await list(me), [{ store: 'stripe', at: first, failed: false, millis: 5490, currency: 'USD' }]);
  w.now += 30 * DAY;
  for (let i = 0; i < 2; i++) { await w.sub(me.id, { status: 'past_due', ...bill('in_2', { status: 'open', amount_paid: 0 }) }); w.now += DAY; }
  await w.sub(me.id, bill('in_2', { amount_paid: 500, currency: 'jpy' }));
  assert.deepEqual((await list(me)).map((p) => [p.failed, p.millis, p.currency]), [[false, 500000, 'JPY'], [true, null, null], [false, 5490, 'USD']]);
  assert.deepEqual(await list(other), []);
  assert.equal((await w.call('GET', '/v1/billing/history')).error, 'signed_out');
  await w.call('DELETE', '/v1/account', null, me.token);
  assert.equal(w.db.raw.prepare('SELECT count(*) AS n FROM payments').get().n, 0);
});
