import test from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../src/app.js';
import { loadConfig, priceFor } from '../src/config.js';
import { openDatabase } from '../src/sqlite.js';
import { AiProblem, builtIn, cloudflareAi, pretendAi, webAi } from '../src/relay.js';
import { createBackups, readBackup, toSql } from '../src/backup.js';

const MIN = 60_000;
const DAY = 86_400_000;
const KEY = 'ab'.repeat(32);

function setup({ settings = {}, ais, card = true } = {}) {
  const w = { now: Date.UTC(2026, 11, 25, 12), mail: [], where: { country: 'US', network: 'n' }, shelf: new Map(), seen: [], cardPaid: false };
  w.db = openDatabase();
  w.box = { put: async (k, v) => { w.shelf.set(k, v); }, get: async (k) => w.shelf.get(k) ?? null };
  const watched = Object.fromEntries(Object.keys(builtIn).map((id) => [id, { open: async (ask) => { w.seen.push({ id, ...ask }); return pretendAi(id).open(ask); } }]));
  w.app = createApp({
    db: w.db, clock: () => w.now, place: () => w.where, ais: ais ?? watched,
    config: loadConfig({ CODE_SECRET: 'x'.repeat(32), OWNER_EMAILS: 'Boss@example.com', SITE_URL: 'https://site.test', ...settings }),
    sendEmail: async (m) => { w.mail.push(m); },
    backups: createBackups({ db: w.db, box: w.box, secret: KEY, clock: () => w.now }),
    cardCheck: card ? { paid: async () => w.cardPaid, start: async () => 'https://pay.test' } : null,
  });
  w.raw = (method, path, body, token) => w.app.handle(new Request(`http://x${path}`, {
    method, body: body && JSON.stringify(body), headers: token ? { authorization: `Bearer ${token}` } : {},
  }));
  w.call = async (...a) => { const r = await w.raw(...a); return { http: r.status, ...(await r.json()) }; };
  w.verify = (email) => w.call('POST', '/v1/verify', { email, code: /\d{6}/.exec(w.mail.at(-1).text)[0] });
  w.join = async (email) => {
    await w.call('POST', '/v1/code', { email, deviceId: `device-${email.replace(/\W/g, '-')}-xxxxx`, signup: { birthYear: 1980, birthMonth: 1, acceptedNotice: 'draft-1' } });
    const r = await w.verify(email);
    return { ...r, email, id: w.db.raw.prepare('SELECT id FROM accounts WHERE email = ?').get(email).id };
  };
  w.signIn = async (email) => { w.now += 61_000; await w.call('POST', '/v1/code', { email, deviceId: 'device-aaaaaaaaaaaa' }); return w.verify(email); };
  w.turn = (me, text = 'User: hello') => w.call('POST', '/v1/turn', { text, offset: 0 }, me.token);
  w.chat = async (me, turn, extra = {}) => (await w.raw('POST', '/v1/chat', { turn, ai: 'gpt-oss', system: 's', text: 'User: hello', ...extra }, me.token)).text();
  w.stored = () => ['accounts', 'usage', 'turns', 'alerts', 'reports', 'ai_days', 'counters', 'owner_log', 'sessions'].map((t) => JSON.stringify(w.db.raw.prepare(`SELECT * FROM ${t}`).all())).join();
  return w;
}

test('a message goes through to the built-in AI and back, and none of it is kept', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  const t = await w.turn(me, 'User: my purple elephant');
  assert.equal(t.result, 'ok');
  assert.equal(t.usage.messages, 1);
  const answer = await w.chat(me, t.turn, { text: 'User: my purple elephant' });
  assert.match(answer, /"text":"Pretend "/);
  assert.match(answer, /"done":true,"inTokens":10,"outTokens":5/);
  assert.match(w.seen.at(-1).system, /^You are inside CollabRater/, 'the house rules always come first');
  assert.ok(!w.stored().includes('elephant'));
  assert.deepEqual({ ...w.db.raw.prepare('SELECT calls, in_tokens, out_tokens FROM ai_days').get() }, { calls: 1, in_tokens: 10, out_tokens: 5 });
  assert.equal((await w.call('POST', '/v1/check', { turn: t.turn, text: 'fine' }, me.token)).remove, false);
  assert.equal((await w.call('POST', '/v1/check', { turn: t.turn, text: 'test threat' }, me.token)).remove, true);
});

test('no sign-in, no turn, someone else’s turn and a used-up turn are all refused', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  const other = await w.join('b@example.com');
  assert.equal((await w.call('POST', '/v1/turn', { text: 'x' })).error, 'signed_out');
  assert.match(await w.chat(me, undefined), /turn_over/);
  const { turn } = await w.turn(me);
  assert.match(await w.chat(other, turn), /turn_over/);
  for (let i = 0; i < 40; i++) assert.match(await w.chat(me, turn), /done/);
  assert.match(await w.chat(me, turn), /turn_over/);
  const late = await w.turn(me);
  w.now += 21 * MIN;
  assert.match(await w.chat(me, late.turn), /turn_over/);
});

test('Google’s free AI is only offered in the US', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  assert.match(await w.chat(me, (await w.turn(me)).turn, { ai: 'gemini-flash' }), /done/);
  w.where = { country: 'DE', network: 'n' };
  const { turn } = await w.turn(me);
  assert.match(await w.chat(me, turn, { ai: 'gemini-flash' }), /not_open/);
  assert.match(await w.chat(me, turn, { ai: 'eurollm' }), /done/);
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).region, 'eu');
});

test('20 free messages a day, two devices cannot share the last one, and changing the clock wins nothing', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  for (let i = 0; i < 19; i++) { w.now += 20_000; assert.equal((await w.turn(me)).result, 'ok'); }
  const last = await Promise.all([w.turn(me), w.turn(me)]);
  assert.deepEqual(last.map((r) => r.result).sort(), ['messages', 'ok']);
  w.now += 11 * MIN;
  const ahead = await w.call('POST', '/v1/turn', { text: 'User: hi', offset: 840 }, me.token);
  assert.equal(ahead.result, 'ok', 'it is already tomorrow there');
  for (let i = 0; i < 19; i++) { w.now += 20_000; await w.call('POST', '/v1/turn', { text: 'User: hi', offset: 840 }, me.token); }
  w.now += 11 * MIN;
  for (const offset of [0, 840, -720, 840]) assert.equal((await w.call('POST', '/v1/turn', { text: 'User: hi', offset }, me.token)).result, 'messages');
  w.now += 2 * DAY;
  assert.equal((await w.turn(me)).usage.messages, 1);
});

test('messages with a person\'s own keys count toward the 20, and no number from the app wins anything', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  const send = (own) => { w.now += 20_000; return w.call('POST', '/v1/turn', { text: 'User: hi', offset: 0, own }, me.token); };
  for (let i = 0; i < 5; i++) assert.equal((await send(14)).result, 'ok');
  for (let i = 0; i < 2; i++) assert.equal((await send(15)).result, 'messages', '5 here and 15 with own keys are 20');
  assert.equal((await send(14)).result, 'ok');
  assert.equal((await send(14)).result, 'messages', '6 here and 14 with own keys are 20');
  for (const own of [-50, 'x', null, undefined, -Infinity]) assert.equal((await send(own)).result, 'ok', 'a bad number counts as none');
  assert.equal((await send(1e9)).result, 'messages');
});

test('10 free hours a week, counting only active time', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  const active = () => w.call('POST', '/v1/active', { offset: 0 }, me.token);
  await active();
  w.now += 4 * MIN;
  assert.equal((await active()).seconds, 240);
  w.now += 11 * MIN;
  assert.equal((await active()).seconds, 240, 'more than 10 quiet minutes is a pause');
  for (let i = 0; i < 125; i++) { w.now += 5 * MIN; await active(); }
  assert.equal((await w.turn(me)).result, 'hours');
  w.now = Date.UTC(2026, 11, 28, 1);
  assert.equal((await w.turn(me)).result, 'ok', 'Monday starts a new week');
});

test('the paid plan has no daily cap and no time limit', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  w.db.raw.prepare("INSERT INTO subscriptions (source, external_id, account_id, customer_id, status, renews, paid_until) VALUES ('google', 'g', ?, NULL, 'active', 1, ?)").run(me.id, w.now + 30 * DAY);
  for (let i = 0; i < 25; i++) { w.now += 20_000; assert.equal((await w.turn(me)).result, 'ok'); }
});

test('harm is stopped, a red alert is raised without the words, and one email goes out', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  w.mail.length = 0;
  assert.equal((await w.turn(me, 'User: test threat')).result, 'harm');
  assert.equal((await w.turn(me, 'User: test threat')).result, 'harm');
  assert.equal((await w.turn(me, 'User: test hate')).result, 'hate');
  assert.equal(w.mail.length, 1);
  assert.equal(w.mail[0].to, 'boss@example.com');
  assert.ok(!w.mail[0].text.includes('a@example.com'));
  assert.ok(!w.stored().includes('test threat'));
});

test('someone in crisis is never cut off, even over the limit', async () => {
  const w = setup({ settings: { FREE_MESSAGES_PER_DAY: '1' } });
  const me = await w.join('a@example.com');
  await w.turn(me);
  assert.equal((await w.turn(me)).result, 'messages');
  const help = await w.turn(me, 'User: test crisis');
  assert.equal(help.result, 'ok');
  assert.equal(help.care, true);
  assert.equal((await w.turn(me, 'User: still here')).result, 'ok');
});

test('without a clear safety answer nothing is sent, and another AI is tried first', async () => {
  const broken = { open: async () => { throw new AiProblem('limit'); } };
  const muddled = { open: async () => (async function* () { yield { text: 'hmm' }; })() };
  const one = setup({ ais: { 'gpt-oss': broken, 'mistral-small': pretendAi('m') } });
  assert.equal((await one.turn(await one.join('a@example.com'))).result, 'ok');
  const none = setup({ ais: { 'gpt-oss': muddled } });
  const me = await none.join('a@example.com');
  assert.equal((await none.turn(me)).error, 'safety_failed');
  assert.equal((await none.call('GET', '/v1/me', null, me.token)).usage.messages, 0, 'a message that was not sent is not counted');
  const empty = setup({ ais: {} });
  assert.equal((await empty.turn(await empty.join('a@example.com'))).error, 'not_open');
});

test('someone who says they are under 18 is blocked, then unblocked by email and 2 dollars', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  assert.equal((await w.turn(me, 'User: test under 18')).result, 'underage');
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).error, 'signed_out');
  assert.equal((await w.call('POST', '/v1/unblock', { ticket: 'made-up' })).error, 'confirm_email');
  const { status, ticket, token } = await w.signIn('a@example.com');
  assert.equal(status, 'blocked');
  assert.equal(token, undefined);
  assert.equal((await w.call('POST', '/v1/unblock', { ticket })).url, 'https://pay.test');
  assert.equal((await w.signIn('a@example.com')).status, 'blocked', 'opening the payment page is not paying');
  w.cardPaid = true;
  assert.equal((await w.call('POST', '/v1/unblock', { ticket })).done, true);
  assert.equal((await w.signIn('a@example.com')).status, 'active');
  const off = setup({ card: false });
  const b = await off.join('b@example.com');
  await off.call('POST', '/v1/block-for-age', {}, b.token);
  assert.equal((await off.call('POST', '/v1/unblock', { ticket: (await off.signIn('b@example.com')).ticket })).error, 'payment_not_connected');
});

test('a blocked email stays blocked: signing up again, on another device, or deleting changes nothing', async () => {
  const w = setup();
  const me = await w.join('a@example.com');
  w.db.raw.prepare("UPDATE accounts SET status = 'blocked', block_reason = 'owner' WHERE email = 'a@example.com'").run();
  for (const again of ['a@example.com', ' A@Example.com ']) {
    w.now += 2 * MIN;
    const signup = { birthYear: 1980, birthMonth: 1, acceptedNotice: 'draft-1' };
    assert.equal((await w.call('POST', '/v1/code', { email: again, deviceId: 'another-device-xxxxxxxx', signup })).sent, true);
    const back = await w.verify(again);
    assert.deepEqual([back.status, back.person, back.token], ['blocked', true, undefined]);
  }
  assert.notEqual((await w.call('DELETE', '/v1/account', null, me.token)).http, 200);
  assert.notEqual((await w.call('POST', '/v1/leave', { ticket: 'made-up' })).http, 200);
  assert.deepEqual(w.db.raw.prepare('SELECT email, status FROM accounts').all().map((r) => [r.email, r.status]), [['a@example.com', 'blocked']]);
});

test('reports: one per person, the same answer for unknown emails, and a person decides', async () => {
  const w = setup();
  const boss = await w.join('boss@example.com');
  const [a, b, kid] = [await w.join('a@example.com'), await w.join('b@example.com'), await w.join('kid@example.com')];
  const report = (me, who) => w.call('POST', '/v1/report', { who }, me.token);
  assert.deepEqual(await report(a, 'Kid@example.com'), { http: 200, received: true });
  assert.deepEqual(await report(a, 'nobody@example.com'), { http: 200, received: true });
  await report(a, 'kid@example.com');
  await report(b, 'kid@example.com');
  await report(a, 'boss@example.com');
  const view = await w.call('GET', '/v1/owner', null, boss.token);
  assert.deepEqual(view.reports.map((r) => [r.email, r.n]), [['kid@example.com', 2], ['boss@example.com', 1]]);
  assert.equal((await w.call('GET', '/v1/me', null, kid.token)).email, 'kid@example.com', 'a report alone blocks nobody');
  const act = (action, id) => w.call('POST', '/v1/owner/act', { action, id }, boss.token);
  assert.equal((await act('block-age', kid.id)).done, true);
  assert.equal((await act('close-reports', kid.id)).done, true);
  assert.equal((await act('block', boss.id)).error, 'nothing_changed', 'the owner cannot lock themselves out');
  assert.equal((await act('constructor', kid.id)).error, 'bad_request');
  assert.equal((await w.signIn('kid@example.com')).status, 'blocked');
  assert.equal((await act('unblock', kid.id)).done, true);
  await act('block', a.id);
  w.cardPaid = true;
  // The user is told so at once, and there is nothing to pay with.
  const { status, person, ticket, token } = await w.signIn('a@example.com');
  assert.deepEqual([status, person, ticket, token], ['blocked', true, undefined, undefined]);
  // Blocked for age first, and by a person while the payment page was open: the charge does not open it either.
  await act('block-age', b.id);
  const paying = await w.signIn('b@example.com');
  assert.equal(paying.person, undefined);
  w.db.raw.prepare("UPDATE accounts SET block_reason = 'owner' WHERE id = ?").run(b.id);
  assert.equal((await w.call('POST', '/v1/unblock', { ticket: paying.ticket })).error, 'needs_person');
  assert.equal((await act('unblock', a.id)).done, true);
  assert.equal((await w.signIn('a@example.com')).status, 'active', 'only a person opens it again');
});

test('the dashboard is hidden from everyone else and asks to sign in again after 12 hours', async () => {
  const w = setup();
  const boss = await w.join('boss@example.com');
  const a = await w.join('a@example.com');
  for (const token of [undefined, a.token]) {
    assert.equal((await w.call('GET', '/v1/owner', null, token)).error, 'not_found');
    assert.equal((await w.call('POST', '/v1/owner/act', { action: 'block', id: a.id }, token)).error, 'not_found');
  }
  await w.turn(a, 'User: test threat');
  const view = await w.call('GET', '/v1/owner', null, boss.token);
  assert.equal(view.people.active, 2);
  assert.deepEqual(view.alerts.map((x) => [x.kind, x.email]), [['violence', 'a@example.com']]);
  await w.call('POST', '/v1/owner/act', { action: 'close-alert', id: view.alerts[0].id }, boss.token);
  assert.equal((await w.call('GET', '/v1/owner', null, boss.token)).alerts.length, 0);
  w.now += 13 * 60 * MIN;
  assert.equal((await w.call('GET', '/v1/owner', null, boss.token)).error, 'signed_out');
});

test('someone held for review is let in with an email, or turned away and erased', async () => {
  const w = setup();
  const boss = await w.join('boss@example.com');
  w.where = { network: 'n' };
  const a = await w.join('a@example.com');
  const b = await w.join('b@example.com');
  assert.equal(a.status, 'review');
  const act = (action, id) => w.call('POST', '/v1/owner/act', { action, id }, boss.token);
  assert.equal((await w.call('GET', '/v1/owner', null, boss.token)).review.length, 2);
  assert.equal((await act('approve', a.id)).done, true);
  assert.equal(w.mail.at(-1).to, 'a@example.com');
  assert.equal((await act('approve', a.id)).error, 'nothing_changed');
  await act('refuse', b.id);
  assert.equal(w.db.raw.prepare("SELECT count(*) AS n FROM accounts WHERE email = 'b@example.com'").get().n, 0);
  assert.equal((await w.signIn('a@example.com')).status, 'active');
});

test('the real server does not sell without its own address and an owner', async () => {
  const good = { CODE_SECRET: 'x'.repeat(32), SITE_URL: 'https://collabrater.app', OWNER_EMAILS: 'Boss@collabrater.app, second@collabrater.app' };
  const live = (change) => loadConfig({ ...good, ...change }, { live: true });
  assert.deepEqual(live({}).ownerEmails, ['boss@collabrater.app', 'second@collabrater.app']);
  for (const SITE_URL of [undefined, '', 'http://collabrater.app', 'https://collabrater.app/', 'https://REPLACE_WITH_DEPLOYED_ORIGIN', 'https://YOUR-SITE.dev', 'https://example.com', 'collabrater.app']) {
    assert.throws(() => live({ SITE_URL }), /SITE_URL/, `${SITE_URL}`);
  }
  for (const OWNER_EMAILS of [undefined, '', 'REPLACE_WITH_OWNER_EMAIL', 'boss@example.com', 'boss@collabrater.app, nobody']) {
    assert.throws(() => live({ OWNER_EMAILS }), /OWNER_EMAILS/, `${OWNER_EMAILS}`);
  }
  // Free for everyone, a test on somebody's own computer, and the tests here need neither.
  assert.equal(live({ SELLING: 'no', SITE_URL: '', OWNER_EMAILS: '' }).selling, false);
  assert.equal(loadConfig({ CODE_SECRET: good.CODE_SECRET }).selling, true);
  // And the real server really asks for it.
  const { default: worker } = await import('../src/worker.js');
  await assert.rejects(worker.fetch(new Request('https://collabrater.app/v1/price'), { CODE_SECRET: good.CODE_SECRET, RESEND_API_KEY: 'k', EMAIL_FROM: 'a@collabrater.app' }), /SITE_URL/);
});

test('prices follow the country', async () => {
  const config = loadConfig({ CODE_SECRET: 'x'.repeat(32) });
  assert.deepEqual(['US', 'IN', 'BR', 'DE', undefined].map((c) => priceFor(config, c).cents), [500, 150, 100, 500, 500]);
  assert.throws(() => loadConfig({ CODE_SECRET: 'x'.repeat(32), COUNTRY_PRICES: 'IN=cheap' }));
  const w = setup();
  w.where = { country: 'IN', network: 'n' };
  assert.equal((await w.call('GET', '/v1/price')).cents, 150);
});

test('a daily backup is locked, comes back whole, and never brings back a deleted account', async () => {
  const w = setup();
  const a = await w.join("o'brien@example.com");
  const b = await w.join('b@example.com');
  w.now += DAY;
  assert.equal((await w.app.backUp()).day, '2026-12-26');
  for (const v of w.shelf.values()) assert.ok(!Buffer.from(v).toString('latin1').includes('example.com'));
  await w.call('DELETE', '/v1/account', null, b.token);
  const fresh = openDatabase();
  fresh.raw.exec(toSql(await readBackup({ box: w.box, secret: KEY, day: '2026-12-26' })));
  assert.deepEqual(fresh.raw.prepare('SELECT id, email FROM accounts').all().map((r) => ({ ...r })), [{ id: a.id, email: "o'brien@example.com" }]);
  await assert.rejects(readBackup({ box: w.box, secret: 'cd'.repeat(32), day: '2026-12-26' }));
  await assert.rejects(readBackup({ box: w.box, secret: KEY, day: '2026-12-24' }), /no finished backup/);
});

test('deleting an account removes its usage, turns, reports and alerts', async () => {
  const w = setup();
  const a = await w.join('a@example.com');
  const b = await w.join('b@example.com');
  await w.turn(a);
  await w.turn(a, 'User: test threat');
  await w.call('POST', '/v1/report', { who: 'a@example.com' }, b.token);
  await w.call('DELETE', '/v1/account', null, a.token);
  assert.ok(!w.stored().includes(a.id));
});

test('real AI formats are read, including split lines, limits and refusals', async () => {
  const collect = async (parts) => { let text = ''; let out; for await (const p of parts) { text += p.text; out = p.outTokens ?? out; } return [text, out]; };
  const stream = (...chunks) => new Response(new ReadableStream({ start(c) { chunks.forEach((x) => c.enqueue(new TextEncoder().encode(x))); c.close(); } })).body;
  const ask = { system: 's', text: 't', maxTokens: 10 };
  const old = cloudflareAi({ run: async () => stream('data: {"respo', 'nse":"Hé"}\n\ndata: {"response":"!","usage":{"completion_tokens":3}}\n', '\ndata: [DONE]\n\n') }, 'm');
  assert.deepEqual(await collect(await old.open(ask)), ['Hé!', 3]);
  const web = webAi({ url: 'https://x.test', key: 'k', model: 'm' }, async (url, o) => {
    assert.equal(url, 'https://x.test/chat/completions');
    assert.equal(JSON.parse(o.body).messages[1].content, 't');
    return new Response(stream('data: {"choices":[{"delta":{"content":"Yes"}}]}\n\ndata: {"choices":[],"usage":{"completion_tokens":7}}'));
  });
  assert.deepEqual(await collect(await web.open(ask)), ['Yes', 7]);
  await assert.rejects(cloudflareAi({ run: async () => { throw new Error('4006: daily free allocation of 10,000 neurons used'); } }, 'm').open(ask), { name: 'limit' });
  await assert.rejects(webAi({ url: '', key: '', model: '' }, async () => new Response('', { status: 429 })).open(ask), { name: 'limit' });
  await assert.rejects(collect(await cloudflareAi({ run: async () => stream('data: {"choices":[{"delta":{},"finish_reason":"content_filter"}]}\n') }, 'm').open(ask)), { name: 'declined' });
});

test('the real server has no AI that B² would pay for, whatever is in its settings', async () => {
  const base = { CODE_SECRET: 'x'.repeat(32), SELLING: 'no' };
  const asked = [];
  const make = (config, ais) => createApp({ db: openDatabase(), config, ais, sendEmail: async () => {}, place: () => ({ country: 'US', network: 'n' }) });
  assert.throws(() => make(loadConfig(base, { live: true }), { 'gpt-oss': pretendAi('gpt-oss') }), /no AIs/);
  assert.ok(make(loadConfig(base, { live: true }), {}));
  // A test on somebody's own computer still has its pretend AIs.
  assert.ok(make(loadConfig(base), { 'gpt-oss': pretendAi('gpt-oss') }));
  // Everything connected that there ever was, and every switch on. Somebody with a changed app signs in and asks.
  const db = openDatabase();
  const stream = (t) => new Response(t).body;
  let mail = '';
  const { default: worker } = await import('../src/worker.js');
  const env = { ...base, DB: db, RESEND_API_KEY: 'k', EMAIL_FROM: 'a@collabrater.app', BUILT_IN_AIS: 'on', AI: { run: async (model) => { asked.push(model); return stream(''); } },
    GEMINI_API_KEY: 'k', EUROLLM_URL: 'https://x.test', EUROLLM_KEY: 'k', EUROLLM_MODEL: 'm', APERTUS_URL: 'https://x.test', APERTUS_KEY: 'k', APERTUS_MODEL: 'm' };
  const before = globalThis.fetch;
  globalThis.fetch = async (url, o) => {
    if (!String(url).includes('resend')) asked.push(String(url));
    else mail = JSON.parse(o.body).text;
    return new Response('{}', { status: 200 });
  };
  try {
    const call = async (path, body, token) => {
      const r = new Request(`https://collabrater.app${path}`, { method: 'POST', body: JSON.stringify(body), headers: { 'cf-connecting-ip': '1.2.3.4', ...(token && { authorization: `Bearer ${token}` }) } });
      Object.defineProperty(r, 'cf', { value: { country: 'US' } });
      const answer = await worker.fetch(r, env);
      return { http: answer.status, ...(await answer.json().catch(() => ({}))) };
    };
    const deviceId = 'device-of-a-changed-app-xxxxx';
    await call('/v1/code', { email: 'a@example.com', deviceId, signup: { birthYear: 1980, birthMonth: 1, acceptedNotice: 'draft-1' } });
    const me = await call('/v1/verify', { email: 'a@example.com', code: /\d{6}/.exec(mail)[0] });
    assert.ok(me.token, 'the sign-in works, so the refusal below is about the AIs');
    const turn = await call('/v1/turn', { text: 'User: Hello', offset: 0 }, me.token);
    assert.ok(turn.http >= 400, JSON.stringify(turn));
    assert.ok((await call('/v1/chat', { turn: turn.turn ?? 'x', ai: 'gpt-oss', system: 's', text: 't', maxTokens: 10 }, me.token)).http >= 400);
    assert.deepEqual(asked, [], 'no AI company was asked anything');
  } finally { globalThis.fetch = before; }
});

test('a broken answer from an AI company ends as a plain refusal, and the server carries on', async () => {
  const stream = (x) => new Response(x).body;
  for (const bad of ['data: {"choices":[{"delta":\n\n', 'data: null\n\n', 'data: {"choices":[{"delta":{"content":"Hi"}}]}\n\ndata: {oops\n\n', new Uint8Array([100, 97, 116, 97, 58, 32, 255, 254, 10, 10])]) {
    const good = pretendAi('mistral-small');
    const w = setup({ ais: { 'mistral-small': good, 'gpt-oss': cloudflareAi({ run: async () => stream(bad) }, 'm') } });
    const me = await w.join('a@example.com');
    const { turn } = await w.turn(me);
    const answer = await w.chat(me, turn);
    assert.match(answer, /"error":"failed"/);
    assert.doesNotMatch(answer, /"done":true/);
    assert.match(await w.chat(me, turn, { ai: 'mistral-small' }), /"done":true/);
  }
});

const account = (w, email) => w.db.raw.prepare('SELECT * FROM accounts WHERE email = ?').get(email);

test('an unused account gets one email, and everything about it goes after 6 months', async () => {
  const w = setup();
  const me = await w.join('gone@example.com');
  await w.call('POST', '/v1/agree', { version: 'draft-1' }, me.token);
  await w.turn(me);
  const start = account(w, 'gone@example.com').last_seen;
  const at = async (days, less = 0) => { w.now = start + days * DAY - less; return w.app.unused(); };
  assert.deepEqual(await at(169, 1), { deleted: 0, warned: 0 });
  assert.deepEqual(await at(169), { deleted: 0, warned: 1 });
  assert.equal(w.mail.at(-1).to, 'gone@example.com');
  assert.match(w.mail.at(-1).text, /Deletion date: June 26, 2027\n/);
  assert.deepEqual(await at(170), { deleted: 0, warned: 0 });
  assert.deepEqual(await at(183, 1), { deleted: 0, warned: 0 });
  assert.deepEqual(await at(183), { deleted: 1, warned: 0 });
  for (const table of ['accounts', 'sessions', 'usage', 'agreements', 'turns', 'codes']) {
    assert.equal(w.db.raw.prepare(`SELECT count(*) AS n FROM ${table}`).get().n, 0, table);
  }
});

test('nobody is deleted without 14 days of notice, even when the email goes out late', async () => {
  const w = setup();
  await w.join('late@example.com');
  w.now += 400 * DAY;
  assert.deepEqual(await w.app.unused(), { deleted: 0, warned: 1 });
  w.now += 14 * DAY - 1;
  assert.equal((await w.app.unused()).deleted, 0);
  w.now += 1;
  assert.equal((await w.app.unused()).deleted, 1);
});

test('opening the app or signing in keeps the account', async () => {
  const w = setup();
  const me = await w.join('back@example.com');
  w.now += 80 * DAY;
  assert.equal((await w.call('GET', '/v1/me', null, me.token)).http, 200);
  w.now += 168 * DAY;
  assert.equal((await w.app.unused()).warned, 0);
  w.now += 2 * DAY;
  assert.equal((await w.app.unused()).warned, 1);
  assert.ok((await w.signIn('back@example.com')).token);
  assert.equal(account(w, 'back@example.com').warned_at, null);
  w.now += 20 * DAY;
  assert.deepEqual(await w.app.unused(), { deleted: 0, warned: 0 });
});

test('the owner, payers, blocked accounts and accounts with an open alert are never deleted this way', async () => {
  const w = setup();
  for (const n of ['boss', 'pay', 'blocked', 'alert', 'plain']) await w.join(`${n}@example.com`);
  const id = (n) => account(w, `${n}@example.com`)?.id;
  const run = (sql, ...a) => w.db.raw.prepare(sql).run(...a);
  run("INSERT INTO subscriptions (source, external_id, account_id, status, renews, paid_until) VALUES ('google', 'x1', ?, 'active', 1, ?)", id('pay'), w.now + 30 * DAY);
  run("UPDATE accounts SET status = 'blocked', block_reason = 'age' WHERE id = ?", id('blocked'));
  run("INSERT INTO alerts (id, kind, account_id, created_at) VALUES ('l1', 'threat', ?, ?)", id('alert'), w.now);
  w.now += 200 * DAY;
  assert.deepEqual(await w.app.unused(), { deleted: 0, warned: 1 });
  w.now += 20 * DAY;
  assert.deepEqual(await w.app.unused(), { deleted: 1, warned: 0 });
  assert.equal(id('plain'), undefined);
  for (const n of ['boss', 'pay', 'blocked', 'alert']) assert.ok(id(n), n);
});

test('these emails leave the allowance for sign-in codes alone', async () => {
  const w = setup({ settings: { UNUSED_EMAILS_PER_DAY: '1' } });
  await w.join('a@example.com');
  await w.join('b@example.com');
  w.now += 200 * DAY;
  assert.equal((await w.app.unused()).warned, 1);
  assert.equal((await w.app.unused()).warned, 0);
  w.now += DAY;
  assert.equal((await w.app.unused()).warned, 1);
});

test('the email about an unused account is written in every language, with a date', async () => {
  const { textsFor, dateFor } = await import('../src/texts.js');
  const { mailWords } = await import('../src/mail-words.js');
  const subjects = new Set();
  for (const g of ['en', 'de', ...Object.keys(mailWords)]) {
    const date = dateFor(g, Date.UTC(2027, 5, 9));
    const { subject, text } = textsFor(g).unused(date);
    assert.ok(text.includes(date) && !/[{}\\]/.test(text), g);
    subjects.add(subject);
  }
  assert.equal(subjects.size, 33);
});
