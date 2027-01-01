// Limits and lists live here and can be changed on the server without an app update.
const int = (value, fallback) => {
  if (value === undefined || value === '') return fallback;
  const n = Number(value);
  if (!Number.isInteger(n) || n < 0) throw new Error(`Bad number in settings: ${value}`);
  return n;
};
const list = (value, fallback) =>
  (value ?? fallback).split(',').map((s) => s.trim().toUpperCase()).filter(Boolean);

// "IN=1.50,BR=1.00" becomes { IN: 150, BR: 100 }.
function prices(value) {
  const out = {};
  for (const item of (value ?? '').split(',').map((x) => x.trim()).filter(Boolean)) {
    const [, country, amount] = /^([A-Za-z]{2})=(\d+(?:\.\d{1,2})?)$/.exec(item) ?? [];
    if (!country) throw new Error(`Bad price in settings: ${item}`);
    out[country.toUpperCase()] = Math.round(Number(amount) * 100);
  }
  return out;
}

// What the plan costs each month where the person is, before tax. Each store must be set to the same prices.
export const priceFor = (config, country) => ({ cents: config.prices[country] ?? config.normalPrice, currency: 'USD' });

// A text left over from a template is not an address.
const leftover = /REPLACE|FILL_IN|YOUR-SITE|example\.(com|org|net)$/i;
const isSite = (text) => {
  try { const at = new URL(text); return at.protocol === 'https:' && at.origin === text && at.hostname.includes('.') && !leftover.test(text); } catch { return false; }
};
const isEmail = (text) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(text) && !leftover.test(text);

// [live] is true only on the real server. Once it sells, it does not start without its own address and an owner to warn.
export function loadConfig(env, { live = false } = {}) {
  if (!env.CODE_SECRET || env.CODE_SECRET.length < 32) {
    throw new Error('CODE_SECRET must be set to at least 32 random characters.');
  }
  const selling = env.SELLING !== 'no';
  const ownerEmails = (env.OWNER_EMAILS ?? '').split(',').map((e) => e.trim().toLowerCase()).filter(Boolean);
  const siteUrl = (env.SITE_URL ?? '').trim();
  if (live && selling) {
    if (!isSite(siteUrl)) throw new Error('SITE_URL must be the real https address of the website, with nothing after it.');
    if (!ownerEmails.length || !ownerEmails.every(isEmail)) throw new Error('OWNER_EMAILS must hold a real email address.');
  }
  return {
    live,
    secret: env.CODE_SECRET,
    // Carl, Dec 31, 2026: every country is open, without a list of allowed ones. Only the places below are closed.
    // Russia and Belarus are open too: the US sanctions there are about certain people, banks and goods, not the whole country.
    // DRAFT for testing. A lawyer sets the final list before launch.
    blockedCountries: list(env.BLOCKED_COUNTRIES, 'CU,IR,KP'),
    blockedRegions: list(env.BLOCKED_REGIONS, 'UA-43,UA-14,UA-09'),
    newAccountsPerDay: int(env.NEW_ACCOUNTS_PER_DAY, 200),
    // Stays under the email company's free limit of 100 a day.
    emailsPerDay: int(env.EMAILS_PER_DAY, 95),
    alertEmailsPerDay: 5,
    // Who may open the private dashboard. These accounts can never be blocked.
    ownerEmails,
    siteUrl,
    // Until Carl starts selling, everyone has everything for free. SELLING="no" in wrangler.toml says so.
    selling,
    freeMessagesPerDay: int(env.FREE_MESSAGES_PER_DAY, 20),
    freeSecondsPerWeek: int(env.FREE_HOURS_PER_WEEK, 10) * 3600,
    // Three AIs, three extra rounds, the watchdog and a check of each of them take 26. The rest is for tools, two for each.
    callsPerTurn: 40,
    // The stores put this in the address they send their messages to.
    storeNewsKey: env.STORE_NEWS_KEY ?? '',
    // How many purchases are looked at again each hour. Those about to run out come first.
    storeChecks: Number(env.STORE_CHECKS) || 8,
    normalPrice: 500,
    // India $1.50, South America $1. Countries not listed pay $5.
    prices: prices(env.COUNTRY_PRICES
      ?? 'IN=1.50,AR=1.00,BO=1.00,BR=1.00,CL=1.00,CO=1.00,EC=1.00,GY=1.00,PE=1.00,PY=1.00,SR=1.00,UY=1.00,VE=1.00'),
    noticeVersion: env.NOTICE_VERSION ?? 'draft-1',
    codeMinutes: 10,
    codeAttempts: 5,
    codeWaitSeconds: 60,
    codesPerHour: { email: 5, device: 10, network: 20 },
    sessionDays: 90,
    ageRefusalDays: 365,
    // Accounts nobody uses are deleted after about 6 months, always at least 14 days after an email about it.
    unusedDays: 183,
    unusedNoticeDays: 14,
    // These emails share the daily allowance with sign-in codes, so they never take more than this.
    unusedEmailsPerDay: int(env.UNUSED_EMAILS_PER_DAY, 20),
  };
}
