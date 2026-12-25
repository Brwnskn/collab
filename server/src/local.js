// For testing on your own computer only. Codes are printed here instead of emailed.
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { createApp } from './app.js';
import { loadConfig } from './config.js';
import { randomToken } from './crypto.js';
import { openDatabase } from './sqlite.js';

const port = Number(process.env.PORT ?? 8787);
const app = createApp({
  db: openDatabase(process.env.DB_FILE ?? ':memory:'),
  config: loadConfig({ CODE_SECRET: randomToken(), ...process.env }),
  sendEmail: async ({ to, subject, text }) => console.log(`\n--- Test email to ${to}: ${subject}\n${text}\n---`),
  place: () => ({ country: process.env.TEST_COUNTRY ?? 'US', region: process.env.TEST_REGION, network: 'local' }),
});

const pages = { '/': ['index.html', 'text/html'], '/site.js': ['site.js', 'text/javascript'], '/site.css': ['site.css', 'text/css'] };

createServer(async (req, res) => {
  const page = pages[req.url.split('?')[0]];
  if (page && req.method === 'GET') {
    res.writeHead(200, { 'content-type': `${page[1]}; charset=utf-8` }).end(await readFile(new URL(`../public/${page[0]}`, import.meta.url)));
    return;
  }
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 10_000) { res.writeHead(413).end(); return; }
    chunks.push(chunk);
  }
  const hasBody = !['GET', 'HEAD'].includes(req.method);
  const reply = await app.handle(new Request(`http://localhost${req.url}`, {
    method: req.method, headers: req.headers, body: hasBody ? Buffer.concat(chunks) : undefined,
  }));
  res.writeHead(reply.status, Object.fromEntries(reply.headers)).end(await reply.text());
}).listen(port, '127.0.0.1', () => console.log(`CollabRater test site: http://localhost:${port}`));
