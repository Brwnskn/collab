// Limits and lists live here and can be changed on the server without an app update.
const int = (value, fallback) => {
  if (value === undefined || value === '') return fallback;
  const n = Number(value);
  if (!Number.isInteger(n) || n < 0) throw new Error(`Bad number in settings: ${value}`);
  return n;
};
const list = (value, fallback) =>
  (value ?? fallback).split(',').map((s) => s.trim().toUpperCase()).filter(Boolean);

export function loadConfig(env) {
  if (!env.CODE_SECRET || env.CODE_SECRET.length < 32) {
    throw new Error('CODE_SECRET must be set to at least 32 random characters.');
  }
  return {
    secret: env.CODE_SECRET,
    // Turning a country on means adding it here. The blocked list always wins.
    allowedCountries: list(env.ALLOWED_COUNTRIES, 'US'),
    // DRAFT for testing. A lawyer sets the final list before launch.
    blockedCountries: list(env.BLOCKED_COUNTRIES, 'CU,IR,KP,RU,BY'),
    blockedRegions: list(env.BLOCKED_REGIONS, 'UA-43,UA-14,UA-09'),
    newAccountsPerDay: int(env.NEW_ACCOUNTS_PER_DAY, 200),
    // Stays under the email company's free limit of 100 a day.
    emailsPerDay: int(env.EMAILS_PER_DAY, 95),
    noticeVersion: env.NOTICE_VERSION ?? 'draft-1',
    codeMinutes: 10,
    codeAttempts: 5,
    codeWaitSeconds: 60,
    codesPerHour: { email: 5, device: 10, network: 20 },
    sessionDays: 90,
    ageRefusalDays: 365,
  };
}
