const $ = (id) => document.getElementById(id);
// Kept only until this tab is closed.
const store = {
  get: () => { try { return sessionStorage.getItem('owner'); } catch { return null; } },
  set: (v) => { try { v ? sessionStorage.setItem('owner', v) : sessionStorage.removeItem('owner'); } catch { /* private window */ } },
};
let token = store.get();
let email = '';
const say = (text) => { $('message').textContent = text ?? ''; $('message').hidden = !text; };
const WORDS = {
  bad_email: 'That email doesn’t look right.', bad_code: 'That code is wrong or has expired.',
  slow_down: 'Please wait a minute, then try again.', emails_used_up: 'Today’s emails are used up. Try again tomorrow.',
  nothing_changed: 'Nothing changed. It may already be done, or it is your own account.',
  email_failed: 'The email could not be sent, so nothing was changed.', not_found: 'This account can’t open this page.',
};
async function call(method, path, body) {
  let response;
  try {
    response = await fetch(path, { method, body: body && JSON.stringify(body),
      headers: { 'content-type': 'application/json', ...(token && { authorization: `Bearer ${token}` }) } });
  } catch { throw new Error('CollabRater can’t be reached. Check your internet connection.'); }
  const data = await response.json().catch(() => ({}));
  if (response.ok) return data;
  if (data.error === 'signed_out' || data.error === 'not_found') { token = null; store.set(null); signIn(); }
  throw new Error(data.error === 'signed_out' ? 'Please sign in again.' : WORDS[data.error] ?? 'Something went wrong. Please try again.');
}
function signIn() { $('board').hidden = true; $('signin').hidden = false; $('codeForm').hidden = true; }

// Everything is added as plain text, so an odd email address can never run as code.
const make = (tag, text) => { const e = document.createElement(tag); if (text !== undefined) e.textContent = text; return e; };
const when = (ms) => new Date(ms).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' });
const KINDS = {
  self: 'Someone may be in danger from themselves', victim: 'Someone may be getting hurt', violence: 'Threat or plan to hurt someone',
  child: 'Child safety', under18: 'Says they are under 18', groups: 'Violent group', hate: 'Serious hate', manipulation: 'Manipulation',
};
const ACTS = { approve: 'let in', refuse: 'turned away', block: 'blocked', 'block-age': 'blocked as under 18', unblock: 'unblocked', 'close-alert': 'closed an alert for', 'close-reports': 'closed reports for' };

function list(id, rows, empty, line, buttons) {
  $(id).replaceChildren(...(rows.length ? rows.map((row) => {
    const item = make('div');
    item.className = 'item';
    item.append(make('p', line(row)));
    const bar = make('div');
    bar.className = 'bar';
    for (const [label, action, target] of buttons?.(row) ?? []) {
      const b = make('button', label);
      b.addEventListener('click', async () => {
        // The ones that shut someone out need a second tap.
        if (['block', 'block-age', 'refuse'].includes(action) && b.dataset.sure !== 'yes') { b.dataset.sure = 'yes'; b.textContent = `Tap again: ${label}`; return; }
        b.disabled = true;
        try { await call('POST', '/v1/owner/act', { action, id: target }); await load(); } catch (e) { b.disabled = false; say(e.message); }
      });
      bar.append(b);
    }
    if (bar.childElementCount) item.append(bar);
    return item;
  }) : [make('p', empty)]));
}

async function load() {
  const d = await call('GET', '/v1/owner');
  say('');
  $('signin').hidden = true;
  $('board').hidden = false;
  $('alertsBox').classList.toggle('quiet', !d.alerts.length);
  list('alerts', d.alerts, 'No red alerts.', (r) => `${KINDS[r.kind] ?? r.kind} · ${r.email}${r.status === 'blocked' ? ' (blocked)' : ''} · ${when(r.at)}`,
    (r) => [['I’ve dealt with this', 'close-alert', r.id], ...(r.status === 'blocked' ? [] : [['Block this account', 'block', r.account]])]);
  list('reports', d.reports, 'No open reports.', (r) => `${r.email}${r.status === 'blocked' ? ' (blocked)' : ''} · ${r.n} ${r.n === 1 ? 'person' : 'people'} · since ${when(r.at)}`,
    (r) => [[r.status === 'blocked' ? 'Done' : 'Not under 18', 'close-reports', r.account], ...(r.status === 'blocked' ? [] : [['Block as under 18', 'block-age', r.account]])]);
  list('review', d.review, 'Nobody is waiting.', (r) => `${r.email} · ${when(r.at)}`,
    (r) => [['Let in', 'approve', r.account], ['Turn away', 'refuse', r.account]]);
  list('blocked', d.blocked, 'No blocked accounts.', (r) => `${r.email} · ${r.reason === 'age' ? 'under 18' : 'by you'}`, (r) => [['Unblock', 'unblock', r.account]]);
  list('log', d.log, 'Nothing yet.', (r) => `${when(r.at)} · ${r.who} ${ACTS[r.action] ?? r.action} ${r.target.slice(0, 8)}`);
  const late = !d.lastBackup || Date.now() - d.lastBackup > 36 * 3600e3;
  const numbers = {
    'Accounts open': d.people.active ?? 0, 'On the waiting list': d.people.waiting ?? 0, 'New today': d.newToday, 'Using it now': d.activeNow, Paying: d.paying,
    'Emails sent today': `${d.emailsToday} of ${d.emailsPerDay}`,
    'Last backup': !d.backupsConnected ? 'Not connected yet' : d.lastBackup ? `${when(d.lastBackup)}${late ? ' · late, please check' : ''}` : 'None yet',
  };
  $('numbers').replaceChildren(...Object.entries(numbers).flatMap(([k, v]) => [make('dt', k), make('dd', String(v))]));
  list('ais', d.ais, d.aisReady.length ? 'Not used yet today.' : 'No built-in AI is connected yet.',
    (r) => `${r.ai} · ${r.calls} ${r.calls === 1 ? 'answer' : 'answers'} · ${(r.inTokens + r.outTokens).toLocaleString()} tokens`);
}

const on = (id, type, job) => $(id).addEventListener(type, async (event) => {
  event.preventDefault();
  const button = event.target.closest('button') ?? event.target.querySelector('button');
  button.disabled = true;
  try { await job(); } catch (e) { say(e.message); } finally { button.disabled = false; }
});
on('emailForm', 'submit', async () => {
  email = $('address').value.trim();
  await call('POST', '/v1/code', { email, deviceId: crypto.randomUUID(), language: 'en' });
  say('If this email has an account, a code is on its way.');
  $('codeForm').hidden = false;
  $('digits').focus();
});
on('codeForm', 'submit', async () => {
  const result = await call('POST', '/v1/verify', { email, code: $('digits').value, deviceName: 'Private dashboard' });
  if (!result.token) throw new Error(WORDS.not_found);
  token = result.token;
  store.set(token);
  await load();
});
on('refresh', 'click', load);
on('out', 'click', async () => { await call('POST', '/v1/sign-out', {}); token = null; store.set(null); signIn(); });
if (token) load().catch((e) => { signIn(); say(e.message); }); else signIn();
// Looks again every minute while the page is open.
setInterval(() => { if (token && !document.hidden && !document.querySelector('[data-sure=yes]')) load().catch((e) => say(e.message)); }, 60_000);
