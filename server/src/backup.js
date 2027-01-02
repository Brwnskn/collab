// A locked copy of the account records, made once a day and kept for 14 days.
// Chats are never on the server, so they are never in a backup.
import { sha256 } from './crypto.js';

const KEEP_SECONDS = 14 * 86_400;
const ROWS = 1000;
export const backedUp = {
  accounts: 'id', agreements: 'rowid', subscriptions: 'rowid', payments: 'rowid', reports: 'id', alerts: 'id', owner_log: 'id',
};
const bytes = (hex) => Uint8Array.from(hex.match(/../g), (b) => parseInt(b, 16));
const keyFrom = (hex) => crypto.subtle.importKey('raw', bytes(hex), 'AES-GCM', false, ['encrypt', 'decrypt']);

async function lock(key, text) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const body = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(text)));
  const out = new Uint8Array(12 + body.length);
  out.set(iv);
  out.set(body, 12);
  return out;
}
async function open(key, data) {
  const all = new Uint8Array(data);
  return new TextDecoder().decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: all.slice(0, 12) }, key, all.slice(12)));
}

// box is a Cloudflare KV space, or anything with put, get and list.
export function createBackups({ db, box, secret, clock = Date.now }) {
  if (!/^[0-9a-f]{64}$/i.test(secret)) throw new Error('BACKUP_KEY must be 64 characters, 0-9 and a-f.');
  const options = { expirationTtl: KEEP_SECONDS };
  return {
    async run() {
      const key = await keyFrom(secret);
      const day = new Date(clock()).toISOString().slice(0, 10);
      const parts = [];
      for (const [table, order] of Object.entries(backedUp)) {
        for (let from = 0; ; from += ROWS) {
          const { results } = await db.prepare(`SELECT * FROM ${table} ORDER BY ${order} LIMIT ${ROWS} OFFSET ?`).bind(from).all();
          if (results.length) {
            const name = `backup/${day}/${table}/${from / ROWS}`;
            await box.put(name, await lock(key, JSON.stringify(results)), options);
            parts.push({ name, table });
          }
          if (results.length < ROWS) break;
        }
      }
      // The list goes last, so a backup that was cut short never counts as one.
      await box.put(`backup/${day}/list`, await lock(key, JSON.stringify({ at: clock(), parts })), options);
      await box.put('backup/last', String(clock()));
      return { day, parts: parts.length };
    },
    last: async () => Number(await box.get('backup/last')) || null,
    // Remembers a deleted account until every backup that holds it is gone, so a restore cannot bring it back.
    forget: async (accountId) => box.put(`gone/${await sha256(accountId)}`, '1', { expirationTtl: KEEP_SECONDS + 86_400 }),
  };
}

// Gives back the rows of one day's backup, without anyone who has deleted their account since.
export async function readBackup({ box, secret, day }) {
  const key = await keyFrom(secret);
  const list = await box.get(`backup/${day}/list`, 'arrayBuffer');
  if (!list) throw new Error(`There is no finished backup for ${day}.`);
  const tables = {};
  for (const { name, table } of JSON.parse(await open(key, list)).parts) {
    const part = await box.get(name, 'arrayBuffer');
    if (!part) throw new Error(`A part of this backup is missing: ${name}`);
    (tables[table] ??= []).push(...JSON.parse(await open(key, part)));
  }
  const gone = new Set();
  for (const { id } of tables.accounts ?? []) if (await box.get(`gone/${await sha256(id)}`)) gone.add(id);
  // Someone may have come back after this backup, so everyone gets a new email before an unused account goes.
  tables.accounts = (tables.accounts ?? []).filter((r) => !gone.has(r.id)).map((r) => ({ ...r, warned_at: null }));
  for (const table of ['agreements', 'subscriptions', 'payments', 'reports', 'alerts']) {
    tables[table] = (tables[table] ?? []).filter((r) => !gone.has(r.account_id));
  }
  return tables;
}

const quote = (v) => (v === null || v === undefined ? 'NULL' : typeof v === 'number' ? String(v) : `'${String(v).replaceAll("'", "''")}'`);
export const toSql = (tables) => Object.keys(backedUp).flatMap((table) => (tables[table] ?? []).map((row) =>
  `INSERT OR REPLACE INTO ${table} (${Object.keys(row).join(', ')}) VALUES (${Object.values(row).map(quote).join(', ')});`)).join('\n');
