import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { once } from 'node:events';
import { createHmac } from 'node:crypto';
import WebSocket from 'ws';
import { createApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { openDatabase } from '../src/sqlite.js';
import { MOST, Room, finder, invite, roomOf } from '../src/calls.js';
import { callsOn } from '../src/local-calls.js';
import { CallRoom } from '../src/worker.js';
import { WORLD_REGIONS, regionRelays } from '../src/regions.js';

const secret = 's'.repeat(32);

test('an invitation works for 12 hours, and nobody can make one up', async () => {
  const now = Date.UTC(2026, 11, 29);
  const { call } = await invite(secret, now);
  assert.match(await roomOf(secret, call, now + 11 * 3_600_000), /^[0-9a-f]{32}$/);
  assert.equal(await roomOf(secret, call, now + 13 * 3_600_000), null);
  assert.equal(await roomOf('other'.repeat(8), call, now), null);
  const [room, end, seal] = call.split('.');
  assert.equal(await roomOf(secret, `${room}.${Number(end) + 1}.${seal}`, now), null);
  for (const bad of [undefined, null, '', 'x', `${room}.${end}`]) assert.equal(await roomOf(secret, bad, now), null);
});

const person = () => {
  const p = { got: [], closed: null, send: (t) => p.got.push(JSON.parse(t)), close: (c) => { p.closed = c; } };
  return p;
};

test('messages go to one person only, and the server writes who sent them', () => {
  const room = new Room(), [a, b, c] = [person(), person(), person()];
  const [ia, ib, ic] = [a, b, c].map((p) => room.enter(p, []));
  assert.deepEqual(c.got[0].people, [ia, ib]);
  assert.deepEqual(a.got.slice(1), [{ kind: 'came', who: ib }, { kind: 'came', who: ic }]);
  room.pass(ic, JSON.stringify({ kind: 'sdp', type: 'offer', sdp: 'words', to: ia, from: ib }));
  assert.deepEqual(a.got.at(-1), { kind: 'sdp', type: 'offer', sdp: 'words', from: ic, to: ia });
  assert.equal(b.got.length, 2);
  room.leave(ic);
  assert.deepEqual(b.got.at(-1), { kind: 'left', who: ic });
});

test('nobody can give another device orders, flood it, or be one too many', () => {
  const room = new Room(), people = Array.from({ length: MOST }, person);
  const ids = people.map((p) => room.enter(p, []));
  assert.equal(room.enter(person(), []), null);
  const before = people[0].got.length;
  for (const m of [{ kind: 'mode_switch', targetMode: 'sfuRelay', to: ids[0] }, { kind: 'left', who: ids[1], to: ids[0] }, { kind: 'sdp', type: 'rollback', sdp: 'x', to: ids[0] },
    { kind: 'sdp', type: 'offer', sdp: 5, to: ids[0] }, [], null, 7]) room.pass(ids[1], JSON.stringify(m));
  assert.equal(people[0].got.length, before);
  room.pass(ids[1], 'not json');
  assert.equal(people[1].closed, 1003);
  room.pass(ids[2], 'x'.repeat(70_000));
  assert.equal(people[2].closed, 1008);
  for (let i = 0; i < 601; i++) room.pass(ids[3], JSON.stringify({ kind: 'ice', candidate: 'c', to: 'nobody' }));
  assert.equal(people[3].closed, 1008);
});

test('the relay password comes from Cloudflare, and calls go on without it', async () => {
  const seen = [];
  const answer = [{ urls: ['stun:stun.cloudflare.com:3478'] }, { urls: ['turn:turn.cloudflare.com:3478?transport=udp'], username: 'u', credential: 'p' }];
  const ask = async (url, init) => { seen.push([url, init]); return new Response(JSON.stringify({ iceServers: answer }), { status: 201 }); };
  assert.deepEqual(await finder({ TURN_KEY_ID: 'id', TURN_KEY: 'key' }, ask)(), answer);
  assert.equal(seen[0][0], 'https://rtc.live.cloudflare.com/v1/turn/keys/id/credentials/generate-ice-servers');
  assert.equal(seen[0][1].headers.authorization, 'Bearer key');
  const free = [{ urls: ['stun:stun.cloudflare.com:3478'] }];
  assert.deepEqual(await finder({})(), free);
  assert.deepEqual(await finder({ TURN_KEY_ID: 'id', TURN_KEY: 'key' }, async () => new Response('no', { status: 500 }))(), free);
  assert.deepEqual(await finder({ TURN_KEY_ID: 'id', TURN_KEY: 'key' }, async () => { throw new Error('down'); })(), free);
});

test('each of the seven regions can have its own relays, with Cloudflare behind them', async () => {
  const cloudflare = { urls: ['stun:stun.cloudflare.com:3478'] };
  const none = finder({});
  for (const continent of [...Object.keys(WORLD_REGIONS), undefined, 'T1']) assert.deepEqual(await none(continent), [cloudflare]);

  const all = Object.fromEntries(Object.entries(WORLD_REGIONS).map(([code, region]) => [region, { stunUrls: [`stun:${code.toLowerCase()}.relay.test:3478`], turnUrls: [`turn:${code.toLowerCase()}.relay.test:3478`] }]));
  const env = { REGION_RELAYS: JSON.stringify(all), RELAY_SECRET: 'shared' };
  const find = finder(env);
  for (const code of Object.keys(WORLD_REGIONS)) {
    const [stun, turn, last] = await find(code);
    assert.deepEqual(stun.urls, [`stun:${code.toLowerCase()}.relay.test:3478`]);
    assert.deepEqual(turn.urls, [`turn:${code.toLowerCase()}.relay.test:3478`]);
    assert.ok(Math.abs(Number(turn.username) - Date.now() / 1000 - 12 * 3600) < 5, 'the password runs out after 12 hours');
    assert.equal(turn.credential, createHmac('sha1', 'shared').update(turn.username).digest('base64'), 'as coturn works it out');
    assert.deepEqual(last, cloudflare);
  }
  assert.deepEqual(await find(undefined), [cloudflare]);
  // Without the secret the relay would refuse everyone, so it is left out.
  assert.equal((await finder({ REGION_RELAYS: env.REGION_RELAYS })('EU')).length, 2);
  // Antarctica as Carl set it: never picked by itself.
  assert.deepEqual(await finder({ REGION_RELAYS: JSON.stringify({ antarctica: { ...all.antarctica, allowAutoSelection: false } }), RELAY_SECRET: 'shared' })('AN'), [cloudflare]);
});

test('made-up relay addresses and unknown regions are refused at the start', () => {
  for (const bad of [{ africa: { stunUrls: ['stun:af-stun.example.org:3478'] } }, { europe: { turnUrls: ['turn:eu-turn.example.org:3478'] } },
    { europe: { turnUrls: ['https://relay.test'] } }, { atlantis: {} }]) assert.throws(() => regionRelays(JSON.stringify(bad)), /REGION_RELAYS/);
  assert.deepEqual(regionRelays(''), {});
});

test('a room on Cloudflare finds everyone again after it slept', () => {
  const socket = (note) => ({ note, got: [], send(t) { this.got.push(JSON.parse(t)); }, close() {}, serializeAttachment(n) { this.note = n; }, deserializeAttachment() { return this.note; } });
  const [a, b] = [socket('aaa'), socket('bbb')];
  const awake = new CallRoom({ getWebSockets: () => [a, b] });
  awake.webSocketMessage(a, JSON.stringify({ kind: 'ice', candidate: 'c', to: 'bbb' }));
  assert.equal(b.got[0].from, 'aaa');
  awake.webSocketClose(a);
  assert.deepEqual(b.got.at(-1), { kind: 'left', who: 'aaa' });
});

test('only people with an account get in, over a real connection', async (t) => {
  const mail = [];
  const app = createApp({ db: openDatabase(), config: loadConfig({ CODE_SECRET: secret }), sendEmail: async (m) => mail.push(m), place: () => ({ country: 'US', network: 'n' }) });
  const call = async (path, body, token) => (await app.handle(new Request(`http://x${path}`, { method: 'POST', body: JSON.stringify(body), headers: token ? { authorization: `Bearer ${token}` } : {} }))).json();
  const tokens = [];
  for (const [i, email] of ['a@example.com', 'b@example.com'].entries()) {
    await call('/v1/code', { email, deviceId: `device-aaaaaaaaaaa${i}`, signup: { birthYear: 1965, birthMonth: 5, acceptedNotice: 'draft-1' } });
    tokens.push((await call('/v1/verify', { email, code: /\d{6}/.exec(mail.at(-1).text)[0], deviceName: 'x' })).token);
  }
  assert.equal((await call('/v1/calls', {})).error, 'signed_out');
  const { call: ticket } = await call('/v1/calls', {}, tokens[0]);
  const server = createServer();
  const rooms = await callsOn(server, app);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => server.close());
  const go = (token, invitation) => {
    const ws = new WebSocket(`ws://127.0.0.1:${server.address().port}/v1/call`, { headers: { authorization: `Bearer ${token}`, 'x-call': invitation } });
    ws.got = [];
    ws.on('message', (d) => { ws.got.push(JSON.parse(d)); ws.emit('one'); });
    return ws;
  };
  const refused = async (ws) => { ws.on('error', () => {}); const [, r] = await once(ws, 'unexpected-response'); r.resume(); return r.statusCode; };
  assert.equal(await refused(go('0'.repeat(64), ticket)), 401);
  assert.equal(await refused(go(tokens[0], 'made.up.ticket')), 404);
  const a = go(tokens[0], ticket);
  await once(a, 'one');
  const b = go(tokens[1], ticket);
  await once(b, 'one');
  assert.deepEqual(b.got[0].people, [a.got[0].you]);
  b.send(JSON.stringify({ kind: 'sdp', type: 'offer', sdp: 'hello', to: a.got[0].you }));
  while (a.got.at(-1).kind !== 'sdp') await once(a, 'one');
  assert.equal(a.got.at(-1).from, b.got[0].you);
  b.close();
  while (a.got.at(-1).kind !== 'left') await once(a, 'one');
  a.close();
  await once(a, 'close');
  await new Promise((r) => setTimeout(r, 50));
  assert.equal(rooms.size, 0);
});

test('local WebSocket admission agrees with the eight-person room limit', { timeout: 10000 }, async (t) => {
  // Authentication and invitation checking have their own transport test above.
  // Exercise the real local WebSocket upgrade, not just Room.enter().
  const server = createServer();
  const rooms = await callsOn(server, {
    joinCall: async () => ({ room: 'capacity-test', iceServers: [] }),
  });
  const sockets = [];
  t.after(async () => {
    for (const ws of sockets) ws.terminate();
    await new Promise(resolve => server.close(resolve));
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');

  const connect = () => new Promise((resolve, reject) => {
    const ws = new WebSocket(`ws://127.0.0.1:${server.address().port}/v1/call`);
    sockets.push(ws);
    ws.once('message', data => resolve({ ws, status: 101, welcome: JSON.parse(data) }));
    ws.once('unexpected-response', (_, response) => {
      response.resume();
      resolve({ ws, status: response.statusCode });
      ws.terminate();
    });
    ws.on('error', reject);
  });

  assert.equal(MOST, 8);
  const ids = [];
  for (let i = 0; i < MOST; i++) {
    const { status, welcome } = await connect();
    assert.equal(status, 101, `participant ${i + 1} must be admitted`);
    assert.equal(welcome.kind, 'welcome');
    assert.deepEqual(welcome.people, ids);
    ids.push(welcome.you);
  }
  assert.equal(new Set(ids).size, MOST);
  assert.equal(rooms.get('capacity-test').size, MOST);
  assert.equal((await connect()).status, 409, 'the ninth participant must be refused');

  const departing = sockets[0];
  const closed = once(departing, 'close');
  departing.close();
  await closed;
  for (let i = 0; i < 100 && rooms.get('capacity-test').size === MOST; i++) {
    await new Promise(resolve => setTimeout(resolve, 10));
  }
  assert.equal(rooms.get('capacity-test').size, MOST - 1);
  const replacement = await connect();
  assert.equal(replacement.status, 101);
  assert.deepEqual(replacement.welcome.people, ids.slice(1));
  assert.equal(rooms.get('capacity-test').size, MOST);
});
