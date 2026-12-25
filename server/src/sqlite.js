// Lets the same code run on a normal computer. Mirrors the parts of Cloudflare D1 that we use.
import { DatabaseSync } from 'node:sqlite';
import { readFileSync } from 'node:fs';

export function openDatabase(file = ':memory:') {
  const raw = new DatabaseSync(file);
  raw.exec(readFileSync(new URL('../schema.sql', import.meta.url), 'utf8'));
  const prepare = (sql) => ({
    bind: (...args) => ({ all: async () => ({ results: raw.prepare(sql).all(...args) }) }),
  });
  return {
    prepare,
    async batch(statements) {
      raw.exec('BEGIN');
      try {
        const results = [];
        for (const statement of statements) results.push(await statement.all());
        raw.exec('COMMIT');
        return results;
      } catch (error) { raw.exec('ROLLBACK'); throw error; }
    },
    raw,
  };
}
