// For testing on your own computer only. Codes are printed here instead of emailed.
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { createApp } from './app.js';
import { loadConfig } from './config.js';
import { randomToken } from './crypto.js';
import { openDatabase } from './sqlite.js';
import { builtIn, pretendAi } from './relay.js';
import { createBackups } from './backup.js';
import { callsOn } from './local-calls.js';

// Keeps backups in memory, like Cloudflare's storage would.
const shelf = new Map();
const box = { put: async (k, v) => { shelf.set(k, v); }, get: async (k) => shelf.get(k) ?? null };
const db = openDatabase(process.env.DB_FILE ?? ':memory:');

const port = Number(process.env.PORT ?? 8787);
const app = createApp({
  db,
  // Everything below is pretend: practice AIs, no real card, and backups that go when you close it.
  ais: Object.fromEntries(Object.keys(builtIn).map((id) => [id, pretendAi(id)])),
  backups: createBackups({ db, box, secret: randomToken() }),
  cardCheck: { start: async () => `http://localhost:${port}/`, paid: async () => true },
  config: loadConfig({ CODE_SECRET: randomToken(), OWNER_EMAILS: 'owner@example.com', SITE_URL: `http://localhost:${port}`, ...process.env }),
  sendEmail: async ({ to, subject, text }) => console.log(`\n--- Test email to ${to}: ${subject}\n${text}\n---`),
  place: () => ({ country: process.env.TEST_COUNTRY ?? 'US', region: process.env.TEST_REGION, continent: process.env.TEST_CONTINENT, network: 'local' }),
});

const pages = { '/': ['index.html', 'text/html'], '/site.js': ['site.js', 'text/javascript'], '/site.css': ['site.css', 'text/css'],
  '/legal.html': ['legal.html', 'text/html'], '/legal.js': ['legal.js', 'text/javascript'], '/download.html': ['download.html', 'text/html'],
  '/download.js': ['download.js', 'text/javascript'], '/download-targets.json': ['download-targets.json', 'application/json'],
  '/words.js': ['words.js', 'text/javascript'], '/keys.html': ['keys.html', 'text/html'], '/help.html': ['help.html', 'text/html'],
  '/owner': ['owner.html', 'text/html'], '/owner.js': ['owner.js', 'text/javascript'] };

const server = createServer(async (req, res) => {
  const path = req.url.split('?')[0];
  const page = pages[path] ?? (/^\/words\/\w+\.json$/.test(path) ? [path.slice(1), 'application/json'] : null);
  if (page && req.method === 'GET') {
    res.writeHead(200, { 'content-type': `${page[1]}; charset=utf-8` }).end(await readFile(new URL(`../public/${page[0]}`, import.meta.url)));
    return;
  }
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 1_000_000) { res.writeHead(413).end(); return; }
    chunks.push(chunk);
  }
  const hasBody = !['GET', 'HEAD'].includes(req.method);
  const reply = await app.handle(new Request(`http://localhost${req.url}`, {
    method: req.method, headers: req.headers, body: hasBody ? Buffer.concat(chunks) : undefined,
  }));
  res.writeHead(reply.status, Object.fromEntries(reply.headers));
  for await (const part of reply.body ?? []) res.write(part);
  res.end();
});

// Video calls, on this computer only. ws is needed for that: npm install.
await callsOn(server, app).catch(() => console.log('Video calls are off here. Run npm install to try them.'));
server.listen(port, process.env.HOST ?? '127.0.0.1', () => console.log(`CollabRater test site: http://localhost:${port}`));
