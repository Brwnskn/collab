// Pretend stores that answer in the shape the real ones use. No real money, account or key is involved.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { openDatabase } from '../src/sqlite.js';
import { createApple, createGoogle, createMicrosoft, ownerNumber, readSigned, storesFrom } from '../src/stores.js';

const DAY = 86_400_000;
const pem = async (type) => {
  const pair = await crypto.subtle.generateKey(type, true, ['sign', 'verify']);
  const raw = Buffer.from(await crypto.subtle.exportKey('pkcs8', pair.privateKey)).toString('base64');
  return { pair, text: `-----BEGIN PRIVATE KEY-----\n${raw.match(/.{1,64}/g).join('\n')}\n-----END PRIVATE KEY-----\n` };
};
const rsa = await pem({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' });
const ec = await pem({ name: 'ECDSA', namedCurve: 'P-256' });
const note = (body) => ['e30', Buffer.from(JSON.stringify(body)).toString('base64url'), 'x'].join('.');
const SECRET = 'x'.repeat(32);
const TOKEN = 'google-token-aaaaaaaaaaaaaaaa';

function setup({ allowTests = false, selling } = {}) {
  const w = { now: Date.UTC(2026, 11, 25), google: {}, apple: {}, microsoft: {}, asked: [], down: false };
  const clock = () => w.now;
  const fetcher = async (url, { method = 'GET', headers = {}, body } = {}) => {
    if (w.down) return new Response('', { status: 500 });
    w.asked.push({ url, method, headers, body });
    if (url.includes('oauth2')) return Response.json({ access_token: `t:${new URLSearchParams(body).get('resource') ?? 'google'}`, expires_in: 3600 });
    if (url.endsWith(':acknowledge')) { w.google[TOKEN].acknowledgementState = 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED'; return new Response(null, { status: 204 }); }
    if (url.includes('androidpublisher')) { const p = w.google[decodeURIComponent(url.split('/tokens/')[1])]; if (p === 'gone') return new Response('', { status: 410 }); return p ? Response.json(p) : new Response('', { status: 404 }); }
    if (url.includes('storekit')) { const p = w.apple[url.split('/').at(-1)]; return p ? Response.json(p) : new Response('', { status: 404 }); }
    if (url.endsWith('/keys/renew')) return Response.json({ key: w.renewed ?? JSON.parse(body).key });
    return Response.json({ items: w.microsoft[JSON.parse(body).b2bKey] ?? [] });
  };
  const stores = {
    google: createGoogle({ packageName: 'com.b', productId: 'plan', email: 's@b', privateKey: rsa.text, allowTests, clock, fetcher }),
    apple: createApple({ bundleId: 'com.b', productId: 'plan', issuerId: 'i', keyId: 'k', privateKey: ec.text, allowTests, clock, fetcher }),
    microsoft: createMicrosoft({ productId: 'PLAN', tenantId: 't', clientId: 'c', clientSecret: 's', clock, fetcher }),
  };
  w.db = openDatabase();
  w.mail = [];
  w.app = createApp({
    db: w.db, stores, clock, place: () => ({ country: 'US', network: 'n' }), sendEmail: async (m) => w.mail.push(m),
    config: loadConfig({ CODE_SECRET: SECRET, STORE_NEWS_KEY: 'news-key', ...(selling && { SELLING: selling }) }),
  });
  w.call = async (method, path, body, token) => {
    const r = await w.app.handle(new Request(`http://x${path}`, { method, body: body && JSON.stringify(body), headers: token ? { authorization: `Bearer ${token}` } : {} }));
    return { http: r.status, ...(await r.json()) };
  };
  w.join = async (email) => {
    await w.call('POST', '/v1/code', { email, deviceId: `device-${email.replace(/\W/g, '-')}-xxxxx`, signup: { birthYear: 1980, birthMonth: 1, acceptedNotice: 'draft-1' } });
    const { token } = await w.call('POST', '/v1/verify', { email, code: /\d{6}/.exec(w.mail.at(-1).text)[0] });
    const { id } = w.db.raw.prepare('SELECT id FROM accounts WHERE email = ?').get(email);
    return { token, id, owner: await ownerNumber(SECRET, email) };
  };
  w.buy = (who, store, proof) => w.call('POST', '/v1/billing/store', { store, proof }, who.token);
  w.plan = async (who) => (await w.call('GET', '/v1/me', null, who.token));
  w.googleSale = (owner, more = {}) => ({
    subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE', acknowledgementState: 'ACKNOWLEDGEMENT_STATE_PENDING',
    externalAccountIdentifiers: { obfuscatedExternalAccountId: owner },
    lineItems: [{ productId: 'plan', expiryTime: new Date(w.now + 30 * DAY).toISOString(), autoRenewingPlan: { autoRenewEnabled: true } }], ...more,
  });
  w.appleSale = (owner, { status = 1, environment = 'Production', renew = 1, sale = {} } = {}) => ({
    environment, bundleId: 'com.b', data: [{ lastTransactions: [{ status, originalTransactionId: '100',
      signedTransactionInfo: note({ originalTransactionId: '100', transactionId: '101', bundleId: 'com.b', productId: 'plan', appAccountToken: owner, expiresDate: w.now + 30 * DAY, inAppOwnershipType: 'PURCHASED', ...sale }),
      signedRenewalInfo: note({ autoRenewStatus: renew }) }] }],
  });
  w.microsoftSale = (more = {}) => ({ id: 'mdr:1', productId: 'PLAN', autoRenew: true, recurrenceState: 'Active', expirationTime: new Date(w.now + 30 * DAY).toISOString(), ...more });
  w.key = (owner) => note({ 'http://schemas.microsoft.com/marketplace/2015/08/claims/key/userId': owner });
  w.googleNews = (token, key = 'news-key') => w.call('POST', `/v1/billing/google-news?key=${key}`,
    { message: { data: Buffer.from(JSON.stringify({ packageName: 'com.b', subscriptionNotification: { purchaseToken: token } })).toString('base64') } });
  w.appleNews = (id) => w.call('POST', '/v1/billing/apple-news?key=news-key', { signedPayload: note({ data: { bundleId: 'com.b', signedTransactionInfo: note({ originalTransactionId: id }) } }) });
  return w;
}

test('Google: a purchase opens the plan, is confirmed to Google once, and signs in with a real signature', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  assert.equal((await w.call('POST', '/v1/billing/store-start', { store: 'google' }, a.token)).owner, a.owner);
  w.google[TOKEN] = w.googleSale(a.owner);
  assert.deepEqual([(await w.buy(a, 'google', TOKEN)).plan, (await w.plan(a)).paidThrough], ['paid', 'google']);
  await w.buy(a, 'google', TOKEN);
  assert.equal(w.asked.filter((q) => q.url.endsWith(':acknowledge')).length, 1);
  const jwt = new URLSearchParams(w.asked.find((q) => q.url.includes('oauth2')).body).get('assertion').split('.');
  assert.ok(await crypto.subtle.verify('RSASSA-PKCS1-v1_5', rsa.pair.publicKey, Buffer.from(jwt[2], 'base64url'), Buffer.from(`${jwt[0]}.${jwt[1]}`)));
  assert.equal((await w.call('POST', '/v1/billing/store-start', { store: 'google' }, a.token)).error, 'already_paid');
});

test('a purchase counts only for the account that made it, and only once', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  const b = await w.join('b@example.com');
  w.google[TOKEN] = w.googleSale(a.owner);
  w.apple['100'] = w.appleSale(a.owner);
  w.microsoft[w.key(a.owner)] = [w.microsoftSale()];
  for (const [store, proof] of [['google', TOKEN], ['apple', '100'], ['microsoft', w.key(a.owner)]]) {
    assert.equal((await w.buy(b, store, proof)).error, 'purchase_in_use', store);
  }
  // A store that does not say who bought: the first account keeps it.
  w.google[TOKEN].externalAccountIdentifiers = undefined;
  assert.equal((await w.buy(a, 'google', TOKEN)).plan, 'paid');
  assert.equal((await w.buy(b, 'google', TOKEN)).error, 'purchase_in_use');
  assert.equal((await w.plan(b)).plan, 'free');
});

test('made-up proofs, other products and other apps open nothing', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  for (const proof of ['', 'short', '../../x'.repeat(5), 'unknown-token-aaaaaaaaaaaa', null, { a: 1 }]) assert.equal((await w.buy(a, 'google', proof)).error, 'purchase_not_valid');
  w.google[TOKEN] = w.googleSale(a.owner, { lineItems: [{ productId: 'other', expiryTime: '2030-01-01T00:00:00Z' }] });
  assert.equal((await w.buy(a, 'google', TOKEN)).error, 'purchase_not_valid');
  w.apple['100'] = { ...w.appleSale(a.owner), bundleId: 'com.other' };
  assert.equal((await w.buy(a, 'apple', '100')).error, 'purchase_not_valid');
  assert.equal((await w.buy(a, 'apple', 'not.a.note')).error, 'purchase_not_valid');
  w.microsoft[w.key(a.owner)] = [w.microsoftSale({ productId: 'OTHER' })];
  assert.equal((await w.buy(a, 'microsoft', w.key(a.owner))).error, 'purchase_not_valid');
  assert.equal((await w.buy(a, 'constructor', 'x')).error, 'store_not_connected');
  assert.equal((await w.plan(a)).plan, 'free');
});

test('unpaid and pretend purchases open nothing on the real server', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.google[TOKEN] = w.googleSale(a.owner, { subscriptionState: 'SUBSCRIPTION_STATE_PENDING' });
  assert.equal((await w.buy(a, 'google', TOKEN)).plan, 'free', 'not paid yet: nothing opens');
  w.google[TOKEN] = w.googleSale(a.owner, { testPurchase: {} });
  assert.equal((await w.buy(a, 'google', TOKEN)).error, 'purchase_not_valid');
  w.apple['100'] = w.appleSale(a.owner, { environment: 'Sandbox' });
  assert.equal((await w.buy(a, 'apple', '100')).error, 'purchase_not_valid');
  const t = setup({ allowTests: true });
  const c = await t.join('a@example.com');
  t.google[TOKEN] = t.googleSale(c.owner, { testPurchase: {} });
  assert.equal((await t.buy(c, 'google', TOKEN)).plan, 'paid');
});

test('renewal, cancelling, waiting for payment and expiry, through Google’s messages', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.buy(a, 'google', TOKEN);
  w.now += 29 * DAY;
  w.google[TOKEN] = w.googleSale(a.owner);
  assert.equal((await w.googleNews(TOKEN)).received, true);
  assert.equal((await w.plan(a)).until, w.now + 30 * DAY, 'renewed');
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_CANCELED';
  await w.googleNews(TOKEN);
  assert.deepEqual([(await w.plan(a)).plan, (await w.plan(a)).renews], ['paid', false], 'paid until the month ends');
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_ON_HOLD';
  await w.googleNews(TOKEN);
  assert.equal((await w.plan(a)).plan, 'free');
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.googleNews(TOKEN);
  assert.equal((await w.plan(a)).plan, 'paid', 'the payment came through after all');
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_EXPIRED';
  await w.googleNews(TOKEN);
  assert.equal((await w.plan(a)).plan, 'free', 'given back or run out');
});

test('store messages need the key, are never believed by themselves, and are sent again when a store is down', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.buy(a, 'google', TOKEN);
  assert.equal((await w.googleNews(TOKEN, 'wrong')).http, 404);
  assert.equal((await w.googleNews('someone-elses-token-aaaaaa')).received, true);
  assert.equal((await w.plan(a)).plan, 'paid');
  w.down = true;
  assert.equal((await w.googleNews(TOKEN)).http, 503);
  assert.equal((await w.plan(a)).plan, 'paid', 'a store that is down takes nothing away');
});

test('Apple: buying, restoring, grace, payment trouble and money back', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.apple['100'] = w.appleSale(a.owner);
  assert.equal((await w.buy(a, 'apple', note({ originalTransactionId: '100', transactionId: '101' }))).plan, 'paid');
  assert.equal((await w.buy(a, 'apple', '100')).plan, 'paid', 'restoring is the same as asking again');
  assert.equal(w.db.raw.prepare('SELECT count(*) AS n FROM subscriptions').get().n, 1);
  const jwt = w.asked.find((q) => q.url.includes('storekit')).headers.authorization.slice(7).split('.');
  assert.ok(await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, ec.pair.publicKey, Buffer.from(jwt[2], 'base64url'), Buffer.from(`${jwt[0]}.${jwt[1]}`)));
  w.apple['100'] = w.appleSale(a.owner, { status: 3, sale: { expiresDate: w.now - 1 } });
  await w.appleNews('100');
  assert.equal((await w.plan(a)).plan, 'free');
  w.apple['100'] = w.appleSale(a.owner, { status: 5, sale: { revocationDate: w.now } });
  await w.appleNews('100');
  assert.equal(w.db.raw.prepare('SELECT status FROM subscriptions').get().status, 'ended');
  w.apple['100'] = w.appleSale(a.owner, { sale: { inAppOwnershipType: 'FAMILY_SHARED' } });
  assert.equal((await w.buy(a, 'apple', '100')).error, 'purchase_not_valid');
});

test('Microsoft: the ticket, the purchase, and renewals and refunds found by looking again', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  assert.equal((await w.call('POST', '/v1/billing/store-start', { store: 'microsoft' }, a.token)).ticket, 't:https://onestore.microsoft.com/b2b/keys/create/purchase');
  const key = w.key(a.owner);
  w.microsoft[key] = [w.microsoftSale()];
  assert.equal((await w.buy(a, 'microsoft', key)).plan, 'paid');
  assert.equal((await w.app.recheck()).looked, 0, 'nothing to look at yet');
  w.now += 30 * DAY - 1000;
  w.microsoft[key] = [w.microsoftSale()];
  assert.equal((await w.app.recheck()).looked, 1);
  assert.equal((await w.plan(a)).until, w.now + 30 * DAY);
  w.now += 2 * DAY;
  w.microsoft[key] = [w.microsoftSale({ recurrenceState: 'Canceled', expirationTime: new Date(w.now - 1000).toISOString() })];
  await w.app.recheck();
  assert.equal((await w.plan(a)).plan, 'free');
});

test('subscribing again replaces the old purchase, and one the store forgot runs out by itself', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.buy(a, 'google', TOKEN);
  const next = `${TOKEN}-2`;
  w.google[next] = w.googleSale(a.owner, { linkedPurchaseToken: TOKEN, acknowledgementState: 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED' });
  await w.buy(a, 'google', next);
  assert.deepEqual(w.db.raw.prepare('SELECT status FROM subscriptions ORDER BY external_id').all().map((r) => r.status), ['ended', 'active']);
  delete w.google[next];
  w.now += 2 * DAY;
  await w.app.recheck();
  assert.equal((await w.plan(a)).plan, 'paid', 'an unclear answer takes nothing away');
  w.now += 29 * DAY;
  await w.app.recheck();
  assert.equal((await w.plan(a)).plan, 'free');
});

test('Microsoft’s key is renewed long before it runs out, and the new one is used from then on', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  const owner = 'http://schemas.microsoft.com/marketplace/2015/08/claims/key/userId';
  const old = note({ [owner]: a.owner, exp: (w.now + 90 * DAY) / 1000 });
  w.microsoft[old] = [w.microsoftSale({ expirationTime: new Date(w.now + 365 * DAY).toISOString() })];
  await w.buy(a, 'microsoft', old);
  const proof = () => w.db.raw.prepare('SELECT proof FROM subscriptions').get().proof;
  assert.equal(proof(), old, 'still new');
  w.now += 20 * DAY;
  w.renewed = note({ [owner]: a.owner, exp: (w.now + 90 * DAY) / 1000 });
  w.microsoft[w.renewed] = w.microsoft[old];
  await w.app.recheck();
  assert.equal(proof(), w.renewed);
});

test('Apple: a number somebody guessed, with no owner on it, opens nothing', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.apple['100'] = w.appleSale(undefined);
  assert.equal((await w.buy(a, 'apple', '100')).error, 'purchase_not_valid');
});

test('someone who deletes the account and joins again gets back what they paid for', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.buy(a, 'google', TOKEN);
  assert.deepEqual((await w.call('DELETE', '/v1/account', null, a.token)).cancelInStore, ['google']);
  w.now += DAY;
  const again = await w.join('a@example.com');
  assert.notEqual(again.id, a.id);
  assert.equal((await w.buy(again, 'google', TOKEN)).plan, 'paid');
});

test('a store is off until every setting is there', () => {
  assert.deepEqual(Object.keys(storesFrom({})), []);
  assert.deepEqual(Object.keys(storesFrom({ GOOGLE_PACKAGE: 'a', GOOGLE_PRODUCT: 'b', GOOGLE_EMAIL: 'c' })), []);
  assert.deepEqual(Object.keys(storesFrom({ GOOGLE_PACKAGE: 'a', GOOGLE_PRODUCT: 'b', GOOGLE_EMAIL: 'c', GOOGLE_KEY: 'd' })), ['google']);
  assert.equal(readSigned('nonsense'), null);
});

test('a failed renewal in a store is told, a pause is not, and each store opens its own page', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  const manage = async (who) => (await w.call('POST', '/v1/billing/manage', {}, who.token)).url;
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.buy(a, 'google', TOKEN);
  assert.equal((await w.plan(a)).problem, undefined);
  const page = new URL(await manage(a));
  assert.deepEqual([page.origin + page.pathname, page.searchParams.get('sku')], ['https://play.google.com/store/account/subscriptions', 'plan']);
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD';
  await w.googleNews(TOKEN);
  assert.deepEqual([(await w.plan(a)).plan, (await w.plan(a)).problem.store], ['paid', 'google'], 'still open, but told');
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_ON_HOLD';
  await w.googleNews(TOKEN);
  assert.deepEqual([(await w.plan(a)).plan, (await w.plan(a)).problem.store], ['free', 'google']);
  assert.ok((await manage(a)).startsWith('https://play.google.com/'));
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_PAUSED';
  await w.googleNews(TOKEN);
  assert.deepEqual([(await w.plan(a)).plan, (await w.plan(a)).problem], ['free', undefined], 'the user paused it');
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.googleNews(TOKEN);
  assert.deepEqual([(await w.plan(a)).plan, (await w.plan(a)).problem], ['paid', undefined]);

  const b = await w.join('b@example.com');
  w.apple['200'] = w.appleSale(b.owner, { sale: { originalTransactionId: '200' } });
  await w.buy(b, 'apple', '200');
  assert.equal(await manage(b), 'https://apps.apple.com/account/subscriptions');
  w.apple['200'] = w.appleSale(b.owner, { status: 3, sale: { originalTransactionId: '200', expiresDate: w.now - 1 } });
  await w.appleNews('200');
  assert.deepEqual([(await w.plan(b)).plan, (await w.plan(b)).problem.store], ['free', 'apple']);

  const c = await w.join('c@example.com');
  const key = w.key(c.owner);
  w.microsoft[key] = [w.microsoftSale()];
  await w.buy(c, 'microsoft', key);
  assert.equal(await manage(c), 'https://account.microsoft.com/services');
  w.now += 30 * DAY + 1000;
  w.microsoft[key] = [w.microsoftSale({ recurrenceState: 'InDunning', expirationTime: new Date(w.now - 1000).toISOString(), expirationTimeWithGrace: new Date(w.now + DAY).toISOString() })];
  await w.app.recheck();
  assert.deepEqual([(await w.plan(c)).plan, (await w.plan(c)).problem.store], ['paid', 'microsoft']);
});

// ChatGPT's check, Jan 1, 2027.
test('with a plan unpaid or paused in one store, no other store and not the website can sell a second one', async () => {
  for (const state of ['IN_GRACE_PERIOD', 'ON_HOLD', 'PAUSED']) {
    const w = setup();
    const a = await w.join('a@example.com');
    w.google[TOKEN] = w.googleSale(a.owner);
    await w.buy(a, 'google', TOKEN);
    w.google[TOKEN].subscriptionState = `SUBSCRIPTION_STATE_${state}`;
    await w.googleNews(TOKEN);
    for (const store of ['apple', 'microsoft', 'google']) {
      assert.equal((await w.call('POST', '/v1/billing/store-start', { store }, a.token)).error, 'already_paid', `${state} ${store}`);
    }
    if (state !== 'IN_GRACE_PERIOD') assert.equal((await w.plan(a)).unresolved, 'google');
    w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_EXPIRED';
    await w.googleNews(TOKEN);
    assert.equal((await w.plan(a)).unresolved, undefined);
    assert.ok((await w.call('POST', '/v1/billing/store-start', { store: 'apple' }, a.token)).owner, 'it is over, so they can buy again');
  }
});

test('one failed renewal keeps one number however often it is looked at, and the next failure gets another', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.buy(a, 'google', TOKEN);
  const seen = [];
  for (const state of ['IN_GRACE_PERIOD', 'ON_HOLD', 'ON_HOLD', 'ON_HOLD']) {
    w.now += 2 * DAY;
    w.google[TOKEN].subscriptionState = `SUBSCRIPTION_STATE_${state}`;
    state === 'ON_HOLD' ? await w.app.recheck() : await w.googleNews(TOKEN);
    seen.push((await w.plan(a)).problem.since);
  }
  assert.equal(new Set(seen).size, 1);
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.googleNews(TOKEN);
  assert.equal((await w.plan(a)).problem, undefined);
  w.now += DAY;
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_ON_HOLD';
  await w.googleNews(TOKEN);
  assert.notEqual((await w.plan(a)).problem.since, seen[0]);
  assert.deepEqual((await w.call('DELETE', '/v1/account', null, a.token)).cancelInStore, ['google'], 'Google may still charge');
  assert.equal(w.db.raw.prepare('SELECT count(*) AS n FROM failed_renewals').get().n, 0);
});

test('only the store ends a subscription: not finding it is no end, however long ago, and its own word is', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  w.google[TOKEN] = w.googleSale(a.owner);
  await w.buy(a, 'google', TOKEN);
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_ON_HOLD';
  await w.googleNews(TOKEN);
  delete w.google[TOKEN];
  w.now += 61 * DAY;
  await w.app.recheck();
  assert.equal((await w.plan(a)).unresolved, 'google');
  w.google[TOKEN] = 'gone';
  w.now += 2 * DAY;
  await w.app.recheck();
  assert.equal((await w.plan(a)).unresolved, undefined);
  const b = await w.join('b@example.com');
  assert.equal((await w.buy(b, 'google', TOKEN)).error, 'purchase_not_valid');
});

test('billing history from the stores: one line for each month, with the amount where the store tells it', async () => {
  const w = setup();
  const list = async (who) => (await w.call('GET', '/v1/billing/history', null, who.token)).payments.map((p) => [p.store, p.failed, p.millis, p.currency]);
  const a = await w.join('a@example.com');
  const sale = (order) => { const s = w.googleSale(a.owner); Object.assign(s.lineItems[0], { latestSuccessfulOrderId: order }); s.lineItems[0].autoRenewingPlan.recurringPrice = { currencyCode: 'USD', units: '5', nanos: 490000000 }; return s; };
  w.google[TOKEN] = sale('GPA.1');
  await w.buy(a, 'google', TOKEN);
  await w.googleNews(TOKEN);
  w.now += 30 * DAY;
  w.google[TOKEN].subscriptionState = 'SUBSCRIPTION_STATE_ON_HOLD';
  await w.googleNews(TOKEN);
  w.now += DAY;
  w.google[TOKEN] = sale('GPA.1..0');
  await w.googleNews(TOKEN);
  assert.deepEqual(await list(a), [['google', false, 5490, 'USD'], ['google', true, null, null], ['google', false, 5490, 'USD']]);

  const b = await w.join('b@example.com');
  w.apple['300'] = w.appleSale(b.owner, { sale: { originalTransactionId: '300', transactionId: '301', purchaseDate: w.now, price: 4990, currency: 'EUR' } });
  await w.buy(b, 'apple', '300');
  await w.buy(b, 'apple', '300');
  assert.deepEqual(await list(b), [['apple', false, 4990, 'EUR']]);

  const c = await w.join('c@example.com');
  const key = w.key(c.owner);
  w.microsoft[key] = [w.microsoftSale()];
  await w.buy(c, 'microsoft', key);
  await w.buy(c, 'microsoft', key);
  assert.deepEqual(await list(c), [['microsoft', false, null, null]]);
});

const second = async (w, email) => {
  w.now += 61_000;
  await w.call('POST', '/v1/code', { email, deviceId: 'device-second-xxxxxxxxx' });
  return { token: (await w.call('POST', '/v1/verify', { email, code: /\d{6}/.exec(w.mail.at(-1).text)[0] })).token };
};

test('one open purchase for each account, whichever device and store ask, and it is given back', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  const tablet = await second(w, 'a@example.com');
  const start = (who, store) => w.call('POST', '/v1/billing/store-start', { store }, who.token);
  // Two taps at the same moment: one window.
  const both = await Promise.all([start(a, 'google'), start(tablet, 'apple')]);
  assert.deepEqual(both.map((r) => r.error ?? 'open').sort(), ['open', 'purchase_open']);
  const [first, other, store] = both[0].owner ? [a, tablet, 'google'] : [tablet, a, 'apple'];
  assert.ok((await start(first, store)).owner, 'the same one may tap again');
  await w.call('POST', '/v1/billing/release', {}, other.token);
  assert.equal((await start(other, 'microsoft')).error, 'purchase_open', 'another sign-in cannot give it back');
  await w.call('POST', '/v1/billing/release', {}, first.token);
  assert.ok((await start(other, 'google')).owner);
  w.now += 61 * 60_000;
  assert.ok((await start(first, 'apple')).owner, 'forgotten windows end by themselves');
  // Somebody else is never in the way.
  assert.ok((await start(await w.join('b@example.com'), 'google')).owner);
});

test('a purchase that Google still waits for keeps the place until Google says how it went', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  const start = (store) => w.call('POST', '/v1/billing/store-start', { store }, a.token);
  for (const [end, plan] of [['PENDING_PURCHASE_CANCELED', 'free'], ['ACTIVE', 'paid']]) {
    await start('google');
    w.google[TOKEN] = w.googleSale(a.owner, { subscriptionState: 'SUBSCRIPTION_STATE_PENDING' });
    assert.equal((await w.buy(a, 'google', TOKEN)).plan, 'free');
    w.now += 3 * DAY;
    await w.app.recheck();
    assert.equal((await start('apple')).error, 'purchase_open');
    w.google[TOKEN].subscriptionState = `SUBSCRIPTION_STATE_${end}`;
    await w.app.recheck();
    assert.equal((await w.plan(a)).plan, plan);
    assert.equal((await start('apple')).error, plan === 'paid' ? 'already_paid' : undefined);
    await w.call('POST', '/v1/billing/release', {}, a.token);
  }
});

test('while nothing is sold, no store and no website opens a payment', async () => {
  const w = setup({ selling: 'no' });
  const a = await w.join('a@example.com');
  assert.equal((await w.plan(a)).selling, false);
  for (const store of ['google', 'apple', 'microsoft']) assert.equal((await w.call('POST', '/v1/billing/store-start', { store }, a.token)).error, 'not_selling');
  assert.equal((await w.call('POST', '/v1/billing/checkout', {}, a.token)).error, 'not_selling');
});
