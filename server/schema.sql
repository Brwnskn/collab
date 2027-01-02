-- What the server stores about people. Keep this list short.
-- No birth dates, passwords, chat text or card numbers belong here.
CREATE TABLE IF NOT EXISTS accounts (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  adult INTEGER NOT NULL CHECK (adult = 1),
  status TEXT NOT NULL CHECK (status IN ('active', 'waiting', 'review', 'blocked')),
  block_reason TEXT CHECK (block_reason IN ('age', 'owner')),
  notice_version TEXT NOT NULL,
  language TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  -- The last day the account was used, and when the email about deleting it went out. Nothing about what was done.
  last_seen INTEGER NOT NULL,
  warned_at INTEGER
);
CREATE INDEX IF NOT EXISTS accounts_waiting ON accounts (status, created_at);
CREATE INDEX IF NOT EXISTS accounts_unused ON accounts (status, last_seen);

-- Which version of the terms each account agreed to, and when. The time is the server's own.
CREATE TABLE IF NOT EXISTS agreements (
  account_id TEXT NOT NULL,
  version TEXT NOT NULL,
  agreed_at INTEGER NOT NULL,
  PRIMARY KEY (account_id, version)
);

CREATE TABLE IF NOT EXISTS sessions (
  id TEXT PRIMARY KEY,
  token_hash TEXT NOT NULL UNIQUE,
  account_id TEXT NOT NULL,
  device_name TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_account ON sessions (account_id);

-- One live code per email. Codes are stored scrambled, never as typed.
CREATE TABLE IF NOT EXISTS codes (
  email TEXT PRIMARY KEY,
  code_hash TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER NOT NULL,
  signup TEXT
);

-- Short-lived counters. Keys are scrambled, so they hold no email or address.
CREATE TABLE IF NOT EXISTS counters (
  key TEXT PRIMARY KEY,
  n INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

-- One row per subscription, whichever store or website sold it. No card details, ever.
CREATE TABLE IF NOT EXISTS subscriptions (
  source TEXT NOT NULL,
  external_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  customer_id TEXT,
  status TEXT NOT NULL CHECK (status IN ('active', 'problem', 'ended')),
  renews INTEGER NOT NULL,
  paid_until INTEGER NOT NULL,
  -- What the store needs to be asked again, and when that was last done. It opens nothing by itself.
  proof TEXT,
  checked_at INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (source, external_id)
);
-- When a renewal was first found unpaid. It stays the same until the payment is put right, so the user is told once.
CREATE TABLE IF NOT EXISTS failed_renewals (
  source TEXT NOT NULL,
  external_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  since INTEGER NOT NULL,
  PRIMARY KEY (source, external_id)
);

-- One open payment window per account. It is taken before the window opens, so two devices can't buy at the same time.
-- A purchase that the store is still waiting for (proof) keeps it until the store says how it went.
CREATE TABLE IF NOT EXISTS purchase_holds (
  account_id TEXT PRIMARY KEY,
  store TEXT NOT NULL,
  session_id TEXT NOT NULL,
  until INTEGER NOT NULL,
  proof TEXT
);

-- The billing history each user can see: paid and failed renewals. No card details, ever.
-- millis is a thousandth of the money's main unit, so $5.00 is 5000. It is empty when the store does not say how much.
CREATE TABLE IF NOT EXISTS payments (
  source TEXT NOT NULL,
  payment_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  at INTEGER NOT NULL,
  failed INTEGER NOT NULL,
  millis INTEGER,
  currency TEXT,
  PRIMARY KEY (source, payment_id)
);
CREATE INDEX IF NOT EXISTS payments_account ON payments (account_id, at);

CREATE INDEX IF NOT EXISTS subscriptions_account ON subscriptions (account_id, paid_until);

-- How much of the free plan each account has used. One row each, no history.
CREATE TABLE IF NOT EXISTS usage (
  account_id TEXT PRIMARY KEY,
  day TEXT NOT NULL,
  messages INTEGER NOT NULL,
  week TEXT NOT NULL,
  ms INTEGER NOT NULL,
  last_active INTEGER NOT NULL
);

-- Short-lived passes: one per message to the built-in AIs, and one per account being unblocked.
CREATE TABLE IF NOT EXISTS turns (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  calls INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS turns_account ON turns (account_id);

-- Totals per AI per day, for the dashboard. Nothing about who used it.
CREATE TABLE IF NOT EXISTS ai_days (
  day TEXT NOT NULL,
  ai TEXT NOT NULL,
  calls INTEGER NOT NULL,
  in_tokens INTEGER NOT NULL,
  out_tokens INTEGER NOT NULL,
  PRIMARY KEY (day, ai)
);

-- "I think this account belongs to someone under 18." One per person per account.
CREATE TABLE IF NOT EXISTS reports (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  reporter_id TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  closed_at INTEGER,
  UNIQUE (account_id, reporter_id)
);

-- Red alerts: the kind of danger and the account. Never what was said.
CREATE TABLE IF NOT EXISTS alerts (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  account_id TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  closed_at INTEGER
);

-- Who did what on the private dashboard.
CREATE TABLE IF NOT EXISTS owner_log (
  id TEXT PRIMARY KEY,
  at INTEGER NOT NULL,
  who TEXT NOT NULL,
  action TEXT NOT NULL,
  target TEXT NOT NULL
);
