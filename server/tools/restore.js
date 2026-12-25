// Brings back a day's backup. Run it on your own computer:
//   node tools/restore.js 2026-12-25 > restore.sql
//   npx wrangler d1 execute collabrater --remote --file restore.sql
// It needs CF_ACCOUNT_ID, CF_API_TOKEN, KV_ID and BACKUP_KEY to be set. Delete restore.sql afterwards.
import { readBackup, toSql } from '../src/backup.js';

const { CF_ACCOUNT_ID, CF_API_TOKEN, KV_ID, BACKUP_KEY } = process.env;
const day = process.argv[2];
if (!/^\d{4}-\d\d-\d\d$/.test(day ?? '') || !CF_ACCOUNT_ID || !CF_API_TOKEN || !KV_ID || !BACKUP_KEY) {
  console.error('Give a day like 2026-12-25, and set CF_ACCOUNT_ID, CF_API_TOKEN, KV_ID and BACKUP_KEY.');
  process.exit(1);
}
const box = {
  async get(name, type) {
    const r = await fetch(`https://api.cloudflare.com/client/v4/accounts/${CF_ACCOUNT_ID}/storage/kv/namespaces/${KV_ID}/values/${encodeURIComponent(name)}`,
      { headers: { authorization: `Bearer ${CF_API_TOKEN}` } });
    if (r.status === 404) return null;
    if (!r.ok) throw new Error(`Cloudflare answered ${r.status}`);
    return type === 'arrayBuffer' ? r.arrayBuffer() : r.text();
  },
};
console.log(toSql(await readBackup({ box, secret: BACKUP_KEY, day })));
