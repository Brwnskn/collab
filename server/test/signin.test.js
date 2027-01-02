import test from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { openDatabase } from '../src/sqlite.js';
import { isAdult } from '../src/age.js';
import { resendSender } from '../src/email.js';

const DAY = 86_400_000;
function setup(settings = {}, { failEmail = false } = {}) {
  const world = { now: Date.UTC(2026, 11, 25, 12), where: { country: 'US', network: 'n1' }, mail: [], failEmail };
  world.db = openDatabase();
  world.app = createApp({
    db: world.db,
    config: loadConfig({ CODE_SECRET: 'x'.repeat(32), ...settings }),
    sendEmail: async (m) => { if (world.failEmail === true || world.failEmail === m.to) throw new Error('down'); world.mail.push(m); },
    place: () => world.where,
    clock: () => world.now,
  });
  world.call = async (method, path, body, token) => {
    const r = await world.app.handle(new Request(`http://x${path}`, {
      method, body: body && JSON.stringify(body), headers: token ? { authorization: `Bearer ${token}` } : {},
    }));
    return { status: r.status, ...(await r.json()) };
  };
  world.ask = (email, extra = {}, device = 'device-aaaaaaaaaaaa') => world.call('POST', '/v1/code', {
    email, deviceId: device, signup: { birthYear: 1965, birthMonth: 5, acceptedNotice: 'draft-1', ...extra },
  });
  world.askSignIn = (email) => world.call('POST', '/v1/code', { email, deviceId: 'device-aaaaaaaaaaaa' });
  world.code = () => /\d{6}/.exec(world.mail.at(-1).text)[0];
  world.verify = (email, code = world.code()) => world.call('POST', '/v1/verify', { email, code, deviceName: 'Laptop' });
  world.join = async (email, device) => { await world.ask(email, {}, device); return world.verify(email); };
  return world;
}

test('an adult signs up, signs out and signs back in', async () => {
  const w = setup();
  const { status, token } = await w.join('Carl@Example.com ');
  assert.equal(status, 'active');
  assert.equal((await w.call('GET', '/v1/me', null, token)).email, 'carl@example.com');
  await w.call('POST', '/v1/sign-out', {}, token);
  assert.equal((await w.call('GET', '/v1/me', null, token)).error, 'signed_out');
  w.now += 2 * 60_000;
  await w.askSignIn('carl@example.com');
  assert.ok((await w.verify('carl@example.com')).token);
});

test('a 17-year-old is refused and cannot change the date', async () => {
  const w = setup();
  assert.equal((await w.ask('kid@example.com', { birthYear: 2009, birthMonth: 6 })).error, 'adults_only');
  assert.equal((await w.ask('kid@example.com', { birthYear: 1990 })).error, 'adults_only');
  assert.equal(w.mail.length, 0);
  assert.ok(!JSON.stringify(w.db.raw.prepare('SELECT * FROM counters').all()).includes('2009'));
});

test('the age screen refuses before any email is asked for', async () => {
  const w = setup();
  const ask = (birthYear) => w.call('POST', '/v1/age', { deviceId: 'device-aaaaaaaaaaaa', birthYear, birthMonth: 1 });
  assert.equal((await ask(1980)).adult, true);
  assert.equal((await ask(2012)).error, 'adults_only');
  assert.equal((await ask(1980)).error, 'adults_only');
});

test('age edge: the birthday month itself waits, the next month passes', () => {
  assert.equal(isAdult(2008, 12, Date.UTC(2026, 11, 31)), false);
  assert.equal(isAdult(2008, 12, Date.UTC(2027, 0, 1)), true);
  assert.equal(isAdult(2008, 11, Date.UTC(2026, 11, 1)), true);
});

test('wrong, expired, reused and over-tried codes fail', async () => {
  const w = setup();
  await w.ask('a@example.com');
  const good = w.code();
  const bad = good === '000000' ? '000001' : '000000';
  assert.equal((await w.verify('a@example.com', bad)).error, 'bad_code');
  assert.equal((await w.verify('b@example.com', good)).error, 'bad_code');
  assert.ok((await w.verify('a@example.com', good)).token);
  assert.equal((await w.verify('a@example.com', good)).error, 'bad_code');
  w.now += 61_000; await w.askSignIn('a@example.com'); w.now += 10 * 60_000;
  assert.equal((await w.verify('a@example.com')).error, 'bad_code');
  await w.askSignIn('a@example.com');
  const wrong = w.code() === '000000' ? '000001' : '000000';
  for (let i = 0; i < 5; i++) await w.verify('a@example.com', wrong);
  assert.equal((await w.verify('a@example.com')).error, 'bad_code');
});

test('one code used twice at the same moment opens one session', async () => {
  const w = setup();
  await w.ask('a@example.com');
  const results = await Promise.all([w.verify('a@example.com'), w.verify('a@example.com')]);
  assert.equal(results.filter((r) => r.token).length, 1);
});

test('repeated requests are slowed down', async () => {
  const w = setup();
  await w.ask('a@example.com');
  const again = await w.ask('a@example.com');
  assert.equal(again.error, 'slow_down');
  assert.ok(again.retryAfter > 0 && again.retryAfter <= 60);
  for (let i = 0; i < 4; i++) { w.now += 61_000; assert.equal((await w.ask('a@example.com')).sent, true); }
  w.now += 61_000;
  assert.equal((await w.ask('a@example.com')).error, 'slow_down');
});

test('blocked places cannot sign up, and are asked for nothing', async () => {
  const w = setup();
  for (const where of [{ country: 'IR' }, { country: 'UA', region: '43' }]) {
    w.where = { ...where, network: 'n2' };
    assert.equal((await w.call('GET', '/v1/start')).error, 'country_unavailable');
    assert.equal((await w.ask('a@example.com')).error, 'country_unavailable');
  }
  for (const [i, where] of [{ country: 'UA', region: '30' }, { country: 'RU' }, { country: 'BY' }, { country: 'DE' }].entries()) {
    w.where = { ...where, network: 'n2' };
    assert.equal((await w.ask(`open${i}@example.com`)).sent, true, where.country);
  }
});

test('language never decides: a Russian speaker in the US signs up', async () => {
  const w = setup();
  await w.call('POST', '/v1/code', { email: 'a@example.com', deviceId: 'device-aaaaaaaaaaaa', language: 'ru',
    signup: { birthYear: 1990, birthMonth: 1, acceptedNotice: 'draft-1' } });
  assert.equal((await w.verify('a@example.com')).status, 'active');
});

test('every other country is open, without a list', async () => {
  const w = setup();
  for (const [i, country] of ['US', 'DE', 'MX', 'CA', 'IN', 'BR', 'FR'].entries()) {
    w.where = { country, network: `n${i}` };
    assert.equal((await w.join(`${country}@example.com`)).status, 'active', country);
  }
});

test('signals that disagree or are missing go to review, with no session', async () => {
  const w = setup();
  await w.ask('a@example.com', { storeCountry: 'CA' });
  assert.equal((await w.verify('a@example.com')).status, 'review');
  w.where = { network: 'n1' };
  assert.equal((await w.join('b@example.com')).status, 'review');
});

test('daily limit of 2: the third person waits and gets in the next day', async () => {
  const w = setup({ NEW_ACCOUNTS_PER_DAY: '2' });
  assert.equal((await w.join('a@example.com')).status, 'active');
  assert.equal((await w.join('b@example.com')).status, 'active');
  assert.equal((await w.join('c@example.com')).status, 'waiting');
  assert.equal((await w.app.tidy()).admitted, 0);
  w.now += DAY;
  assert.equal((await w.join('d@example.com')).status, 'waiting', 'newcomers do not jump the line');
  w.failEmail = true;
  assert.equal((await w.app.tidy()).admitted, 0);
  w.failEmail = false; w.now += DAY;
  assert.equal((await w.app.tidy()).admitted, 2);
  assert.match(w.mail.at(-2).to + w.mail.at(-1).to, /c@example.comd@example.com/);
  await w.askSignIn('c@example.com');
  assert.ok((await w.verify('c@example.com')).token);
});

test('devices, sign out everywhere, and delete account', async () => {
  const w = setup();
  const first = (await w.join('a@example.com')).token;
  w.now += 61_000; await w.askSignIn('a@example.com');
  const second = (await w.verify('a@example.com')).token;
  const { devices } = await w.call('GET', '/v1/devices', null, second);
  assert.equal(devices.length, 2);
  assert.equal(devices.filter((d) => d.thisDevice).length, 1);
  await w.call('POST', '/v1/sign-out-everywhere', {}, second);
  assert.equal((await w.call('GET', '/v1/me', null, first)).error, 'signed_out');
  w.now += 61_000; await w.askSignIn('a@example.com');
  const third = (await w.verify('a@example.com')).token;
  await w.call('DELETE', '/v1/account', null, third);
  for (const table of ['accounts', 'sessions', 'codes', 'counters']) {
    assert.ok(!JSON.stringify(w.db.raw.prepare(`SELECT * FROM ${table}`).all()).includes('a@example.com'), table);
  }
  assert.equal(w.db.raw.prepare('SELECT * FROM accounts').all().length, 0);
});

test('unknown email gets the same answer, and no code', async () => {
  const w = setup();
  assert.deepEqual(await w.askSignIn('nobody@example.com'), { status: 200, sent: true });
  assert.doesNotMatch(w.mail[0].text, /\d{6}/);
});

test('the safety notice must be accepted', async () => {
  const w = setup();
  assert.equal((await w.ask('a@example.com', { acceptedNotice: undefined })).error, 'notice_not_accepted');
});

test('emails stop at the free allowance', async () => {
  const w = setup({ EMAILS_PER_DAY: '1' });
  assert.equal((await w.ask('a@example.com')).sent, true);
  assert.equal((await w.ask('b@example.com')).error, 'emails_used_up');
});

test('codes and tokens are not stored as typed, and birth dates never are', async () => {
  const w = setup();
  await w.ask('a@example.com');
  const code = w.code();
  const stored = () => ['accounts', 'sessions', 'codes'].map((t) => JSON.stringify(w.db.raw.prepare(`SELECT * FROM ${t}`).all())).join();
  assert.ok(!stored().includes(`"${code}"`) && !stored().includes('1965'));
  const { token } = await w.verify('a@example.com', code);
  assert.ok(!stored().includes(token));
});

test('bad input gets a clean refusal, and an email failure leaks nothing', async () => {
  const w = setup();
  for (const body of [[], { deviceId: 5 }, { deviceId: 'device-aaaaaaaaaaaa', email: 'x' }, { deviceId: 'device-aaaaaaaaaaaa', signup: null }]) {
    assert.equal((await w.call('POST', '/v1/code', body)).status, 400);
  }
  const send = resendSender('key', 'from', async () => new Response('', { status: 500 }));
  await assert.rejects(send({ to: 'a', subject: 's', text: '123456' }), (e) => !e.message.includes('123456'));
  assert.equal((await w.call('GET', '/nope')).status, 404);
  assert.throws(() => loadConfig({}));
});

test('the server keeps which terms were accepted and when, and forgets it with the account', async () => {
  const w = setup();
  const { token } = await w.join('carl@example.com');
  const rows = () => w.db.raw.prepare('SELECT version, agreed_at FROM agreements ORDER BY agreed_at').all().map((r) => ({ ...r }));
  assert.equal((await w.call('POST', '/v1/agree', { version: 'v1' })).error, 'signed_out');
  assert.equal((await w.call('POST', '/v1/agree', { version: '<b>' }, token)).error, 'bad_request');
  assert.equal((await w.call('POST', '/v1/agree', {}, token)).error, 'bad_request');
  const first = w.now;
  assert.equal((await w.call('POST', '/v1/agree', { version: 'v1' }, token)).kept, true);
  w.now += 60_000;
  assert.equal((await w.call('POST', '/v1/agree', { version: 'v1' }, token)).kept, true);
  assert.equal((await w.call('POST', '/v1/agree', { version: 'v2' }, token)).kept, true);
  assert.deepEqual(rows(), [{ version: 'v1', agreed_at: first }, { version: 'v2', agreed_at: first + 60_000 }]);
  await w.call('DELETE', '/v1/account', null, token);
  assert.deepEqual(rows(), []);
});

test('one address that cannot be reached does not hold up the people behind it', async () => {
  const w = setup({ NEW_ACCOUNTS_PER_DAY: '1' });
  await w.join('a@example.com');
  await w.join('c@example.com');
  await w.join('d@example.com');
  w.now += DAY; w.failEmail = 'c@example.com';
  await w.app.tidy();
  w.now += DAY;
  await w.app.tidy();
  assert.equal(w.db.raw.prepare("SELECT status FROM accounts WHERE email = 'd@example.com'").get().status, 'active');
  assert.equal(w.db.raw.prepare("SELECT status FROM accounts WHERE email = 'c@example.com'").get().status, 'waiting');
});

test('until Carl starts selling everything is free and nothing can be bought', async () => {
  const w = setup({ SELLING: 'no' });
  const { token } = await w.join('a@example.com');
  assert.equal((await w.call('GET', '/v1/me', null, token)).selling, false);
  for (const [path, body] of [['/v1/billing/checkout', {}], ['/v1/billing/store-start', { store: 'google' }]]) {
    assert.equal((await w.call('POST', path, body, token)).error, 'not_selling', path);
  }
  const later = setup();
  assert.equal((await later.call('GET', '/v1/me', null, (await later.join('a@example.com')).token)).selling, true);
});

test('someone who waits can delete the account, and a blocked one cannot', async () => {
  const w = setup({ NEW_ACCOUNTS_PER_DAY: '1' });
  await w.join('a@example.com', 'device-aaaaaaaaaaaa');
  const { ticket } = await w.join('b@example.com', 'device-bbbbbbbbbbbb');
  assert.equal((await w.call('POST', '/v1/leave', { ticket: 'wrong' })).error, 'confirm_email');
  assert.equal((await w.call('POST', '/v1/leave', { ticket })).done, true);
  assert.equal(w.db.raw.prepare("SELECT count(*) AS n FROM accounts WHERE email = 'b@example.com'").get().n, 0);
  assert.equal((await w.call('POST', '/v1/leave', { ticket })).error, 'confirm_email', 'only once');
  w.db.raw.prepare("UPDATE accounts SET status = 'blocked' WHERE email = 'a@example.com'").run();
  w.now += 2 * 60_000;
  await w.askSignIn('a@example.com');
  const blocked = await w.verify('a@example.com');
  assert.equal((await w.call('POST', '/v1/leave', { ticket: blocked.ticket })).error, 'confirm_email');
});

test('LIST-29 LIST-31 the website is indigo and links to the terms and the privacy statement', async () => {
  const { readFile } = await import('node:fs/promises');
  const at = (name) => readFile(new URL(`../public/${name}`, import.meta.url), 'utf8');
  assert.ok((await at('site.css')).includes('#3b2a9e') && !(await at('site.css')).includes('#176b5e'));
  for (const part of ['terms', 'privacy', 'notice']) assert.ok((await at('index.html')).includes(`/legal.html#${part}`));
  for (const code of Object.keys(JSON.parse(await at('words/languages.json')))) {
    const legal = JSON.parse(await at(`words/legal_${code}.json`));
    assert.ok(legal.terms.length === 18 && legal.privacy.length === 12 && legal.address.length > 2, code);
  }
});

test('LIST-32 the safety notice says that no words are kept', async () => {
  const { readFile } = await import('node:fs/promises');
  const at = async (code) => JSON.parse(await readFile(new URL(`../public/words/${code}.json`, import.meta.url), 'utf8')).safetyNotice;
  assert.match(await at('en'), /never your words/);
  assert.doesNotMatch(await at('en'), /review the messages/);
  assert.match(await at('de'), /niemals deine Worte/);
});
