// A real server with three made-up accounts and one invitation, for trying calls on this computer. Prints what they need, as one line.
import { createServer } from 'node:http';
import { createApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { randomToken } from '../src/crypto.js';
import { openDatabase } from '../src/sqlite.js';
import { callsOn } from '../src/local-calls.js';

const mail = [];
const relay = process.env.TEST_RELAY; // turn:address, with the name and password "test".
const app = createApp({
  db: openDatabase(), config: loadConfig({ CODE_SECRET: randomToken() }), sendEmail: async (m) => mail.push(m), place: () => ({ country: 'US', network: 'n' }),
  iceServers: async () => (relay ? [{ urls: [relay], username: 'test', credential: 'test' }] : []),
});
const post = async (path, body, token) => (await app.handle(new Request(`http://x${path}`, { method: 'POST', body: JSON.stringify(body), headers: token ? { authorization: `Bearer ${token}` } : {} }))).json();
const tokens = [];
for (const i of [1, 2, 3]) {
  const email = `person${i}@example.com`;
  await post('/v1/code', { email, deviceId: `device-aaaaaaaaaaa${i}`, signup: { birthYear: 1965, birthMonth: 5, acceptedNotice: 'draft-1' } });
  tokens.push((await post('/v1/verify', { email, code: /\d{6}/.exec(mail.at(-1).text)[0], deviceName: 'test' })).token);
}
const server = createServer(async (req, res) => {
  let body = '';
  for await (const part of req) body += part;
  const reply = await app.handle(new Request(`http://x${req.url}`, { method: req.method, headers: req.headers, body: req.method === 'GET' ? undefined : body }));
  res.writeHead(reply.status, Object.fromEntries(reply.headers)).end(await reply.text());
});
await callsOn(server, app);
server.listen(Number(process.env.PORT ?? 8788), '127.0.0.1', async () => {
  console.log(JSON.stringify({ server: `http://127.0.0.1:${server.address().port}`, tokens, call: (await post('/v1/calls', {}, tokens[0])).call }));
});
