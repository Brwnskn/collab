let token = store.get('token');
let device = store.get('device');
if (!device) { device = crypto.randomUUID(); store.set('device', device); }
let noticeVersion = null;
let signup = null;
let email = '';
let ticket = null;

// What the server says, and the words for it.
const PROBLEMS = {
  adults_only: '@errAdults', bad_birth: '@errBirth', bad_email: '@errEmail', bad_code: '@errCode', emails_used_up: '@errEmailsUsed',
  email_failed: '@errEmailFailed', payment_not_connected: '@storeNotConnected', payment_unavailable: '@payFailed', already_paid: '@planPaid', purchase_open: '@payOpen',
  signed_out: '@signInAgain', confirm_email: '@signInAgain', needs_person: '@errNeedsPerson', slow_down: '@errWait',
};
const say = (text) => { $('message').textContent = text ?? ''; $('message').hidden = !text; };

async function call(method, path, body) {
  let response;
  try {
    response = await fetch(path, {
      method,
      headers: { 'content-type': 'application/json', ...(token && { authorization: `Bearer ${token}` }) },
      body: body && JSON.stringify(body),
    });
  } catch { throw new Error(T('errOffline')); }
  const data = await response.json().catch(() => ({}));
  if (response.ok) return data;
  if (data.error === 'signed_out') { token = null; store.set('token', null); }
  if (data.error === 'country_unavailable') { show('closed'); throw new Error(''); }
  throw new Error(T((PROBLEMS[data.error] ?? '@errOther').slice(1), { minutes: Math.ceil((data.retryAfter ?? 60) / 60) }));
}

function show(name) {
  say('');
  for (const section of document.querySelectorAll('section')) section.hidden = section.id !== name;
  $(name).querySelector('input,select')?.focus();
}

// Runs one job at a time per button and shows any problem in plain words.
async function busy(button, job) {
  button.disabled = true;
  try { await job(); } catch (error) { say(error.message); } finally { button.disabled = false; }
}
const onSubmit = (form, job) => $(form).addEventListener('submit', (event) => {
  event.preventDefault();
  busy(event.target.querySelector('button'), job);
});
const onClick = (id, job) => $(id).addEventListener('click', (event) => busy(event.currentTarget, job));

const STORES = { stripe: 'CollabRater', google: 'Google Play', apple: 'App Store', microsoft: 'Microsoft Store', amazon: 'Amazon Appstore', samsung: 'Galaxy Store' };
let me = null;
// The words that hold a name, a price or a date. They change with the language too.
function accountWords() {
  if (email) $('sentTo').textContent = T('codeBody', { email });
  if (!me) return;
  const price = priceWords(me.price.cents);
  $('who').textContent = T('signedInAs', { email: me.email });
  $('priceMonth').textContent = T('priceMonth', { price });
  $('dueToday').textContent = T('dueToday', { price });
  if (me.plan === 'paid') {
    $('until').textContent = `${T('paidWith', { store: STORES[me.paidThrough] ?? me.paidThrough })} · ${me.renews && !me.problem ? T('renewsOn', { date: dateWords(me.until) }) : T('endsOn', { date: dateWords(me.until) })}`;
  }
}

// Every payment on a line of its own: the day, the amount, the store, and whether it failed.
let bills = null;
function showBills() {
  $('billList').hidden = !bills;
  if (!bills) return;
  const line = (words) => Object.assign(document.createElement('p'), { textContent: words });
  const amount = (b) => (b.millis === null ? null : (b.millis / 1000).toLocaleString(tag(), { style: 'currency', currency: b.currency }));
  $('billList').replaceChildren(
    ...(bills.length ? bills.map((b) => line([dateWords(b.at), amount(b), STORES[b.store] ?? b.store, b.failed && T('billNotPaid')].filter(Boolean).join(' · '))) : [line(T('billNone'))]),
    line(T('billStore')), line(T('billNote')));
}

async function account() {
  bills = null;
  showBills();
  me = await call('GET', '/v1/me');
  const paid = me.plan === 'paid';
  // A plan that is unpaid or paused, in any store, comes first. Until it is settled there is nothing else to buy.
  $('free').hidden = paid || Boolean(me.unresolved);
  $('paid').hidden = !paid;
  $('problem').hidden = !me.problem;
  $('manage').hidden = !paid && !me.unresolved;
  $('cancelNote').hidden = me.paidThrough === 'stripe';
  accountWords();
  show('account');
  return paid;
}

function months() {
  const picked = $('month').value;
  $('month').replaceChildren(...Array.from({ length: 12 }, (_, i) => new Option(new Date(2000, i, 1).toLocaleDateString(tag(), { month: 'long' }), i + 1)));
  if (picked) $('month').value = picked;
}
document.addEventListener('language', () => { months(); accountWords(); showBills(); $('remove').dataset.sure = ''; });
document.querySelectorAll('[data-go]').forEach((button) => button.addEventListener('click', () => {
  if (button.closest('#welcome')) signup = null;
  show(button.dataset.go);
}));
onSubmit('ageForm', async () => {
  signup = { birthYear: Number($('year').value), birthMonth: Number($('month').value) };
  await call('POST', '/v1/age', { deviceId: device, ...signup });
  show('notice');
});
onClick('agree', async () => { signup.acceptedNotice = noticeVersion; show('email'); });
onSubmit('emailForm', async () => {
  email = $('address').value.trim();
  await call('POST', '/v1/code', { email, deviceId: device, language, ...(signup && { signup }) });
  accountWords();
  $('digits').value = '';
  show('code');
});
onSubmit('codeForm', async () => {
  const result = await call('POST', '/v1/verify', { email, code: $('digits').value, deviceName: 'Website' });
  ticket = result.ticket ?? null;
  // Where a person blocked the account, there is nothing to pay.
  for (const e of document.querySelectorAll('.byPerson')) e.hidden = !result.person;
  for (const e of document.querySelectorAll('.byAge, #unblock')) e.hidden = Boolean(result.person);
  if (result.status !== 'active') { show(result.status); return; }
  token = result.token;
  store.set('token', token);
  signup = null;
  await account();
});
onClick('pay', async () => { location.assign((await call('POST', '/v1/billing/checkout', {})).url); });
onClick('manage', async () => { location.assign((await call('POST', '/v1/billing/manage', {})).url); });
onClick('bills', async () => { bills = bills ? null : (await call('GET', '/v1/billing/history')).payments; showBills(); });
onClick('unblock', async () => {
  const result = await call('POST', '/v1/unblock', { ticket });
  if (result.url) { location.assign(result.url); return; }
  show('email');
  say(T('unblocked'));
});
document.querySelectorAll('.leave').forEach((button) => button.addEventListener('click', () => busy(button, async () => {
  if (button.dataset.sure !== 'yes') {
    button.dataset.sure = 'yes';
    button.textContent = T('deleteQuestion');
    return;
  }
  await call('POST', '/v1/leave', { ticket });
  ticket = null;
  $('goneMore').textContent = '';
  show('gone');
})));
const leave = () => { token = null; me = null; store.set('token', null); show('welcome'); };
onClick('out', async () => { await call('POST', '/v1/sign-out', {}); leave(); });
onClick('everywhere', async () => { await call('POST', '/v1/sign-out-everywhere', {}); leave(); });
onClick('remove', async () => {
  if ($('remove').dataset.sure !== 'yes') {
    $('remove').dataset.sure = 'yes';
    $('remove').textContent = T('deleteQuestion');
    return;
  }
  const { cancelInStore } = await call('DELETE', '/v1/account');
  leave();
  $('goneMore').textContent = cancelInStore.length ? T('deletedStore') : '';
  show('gone');
});

(async () => {
  await ready;
  months();
  const back = new URLSearchParams(location.search).get('paid');
  if (back !== null) history.replaceState(null, '', '/');
  try {
    if (token) {
      // Stripe's confirmation can arrive a few seconds after the buyer does.
      for (let i = 0; !await account() && back === '1' && i < 5; i++) await new Promise((r) => setTimeout(r, 2000));
      if (back === '1' && $('paid').hidden) say(T('payWaiting'));
      if (back === '0') say(T('leftPay'));
      return;
    }
  } catch (error) { if (token) { say(error.message); return; } }
  try { ({ noticeVersion } = await call('GET', '/v1/start')); show('welcome'); } catch (error) { say(error.message); }
})();
