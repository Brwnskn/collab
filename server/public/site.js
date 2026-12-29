const $ = (id) => document.getElementById(id);
const store = {
  get: (k) => { try { return localStorage.getItem(k); } catch { return null; } },
  set: (k, v) => { try { v === null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch { /* private window */ } },
};
let token = store.get('token');
let device = store.get('device');
if (!device) { device = crypto.randomUUID(); store.set('device', device); }
let noticeVersion = null;
let signup = null;
let email = '';
let ticket = null;

const WORDS = {
  adults_only: 'CollabRater is for adults 18 and over. You can’t sign up right now.',
  bad_birth: 'Check the month and year you were born.',
  bad_email: 'That email doesn’t look right. Check it and try again.',
  bad_code: 'That code is wrong or has expired. Try again, or send a new one.',
  emails_used_up: 'We can’t send more codes today. Please try again tomorrow.',
  email_failed: 'The email could not be sent. Try again in a minute.',
  payment_not_connected: 'Payment isn’t open yet. You have not been charged.',
  payment_unavailable: 'Payment isn’t answering right now. Nothing was changed. Try again in a minute.',
  already_paid: 'You already have a paid plan, so there is nothing to pay.',
  signed_out: 'Please sign in again.',
  confirm_email: 'Please sign in again to confirm your email.',
  needs_person: 'This account was blocked by a person, so a person has to look at it.',
};
// The same names the server uses. Chinese comes in two scripts.
const language = /^zh\b.*(hant|tw|hk|mo)/i.test(navigator.language) ? 'zh_Hant' : navigator.language.slice(0, 2).toLowerCase();
const say = (text) => { $('message').textContent = text ?? ''; $('message').hidden = !text; };

async function call(method, path, body) {
  let response;
  try {
    response = await fetch(path, {
      method,
      headers: { 'content-type': 'application/json', ...(token && { authorization: `Bearer ${token}` }) },
      body: body && JSON.stringify(body),
    });
  } catch { throw new Error('CollabRater can’t be reached. Check your internet connection.'); }
  const data = await response.json().catch(() => ({}));
  if (response.ok) return data;
  if (data.error === 'signed_out') { token = null; store.set('token', null); }
  if (data.error === 'country_unavailable') { show('closed'); throw new Error(''); }
  if (data.error === 'slow_down') {
    const minutes = Math.ceil(data.retryAfter / 60);
    throw new Error(`Please wait ${data.retryAfter < 90 ? `${data.retryAfter} seconds` : `${minutes} minutes`}, then try again.`);
  }
  throw new Error(WORDS[data.error] ?? 'Something went wrong on our side. Please try again.');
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

const STORES = { stripe: 'the CollabRater website', google: 'Google Play', apple: 'the App Store', microsoft: 'the Microsoft Store', amazon: 'the Amazon Appstore', samsung: 'the Galaxy Store' };
async function account() {
  const me = await call('GET', '/v1/me');
  $('who').textContent = `Signed in as ${me.email}`;
  document.querySelectorAll('.price').forEach((e) => { e.textContent = `$${(me.price.cents / 100).toFixed(2)}`; });
  const paid = me.plan === 'paid';
  $('free').hidden = paid;
  $('paid').hidden = !paid;
  if (paid) {
    const date = new Date(me.until).toLocaleDateString(undefined, { dateStyle: 'long' });
    const where = STORES[me.paidThrough] ?? me.paidThrough;
    $('until').textContent = `Paid through ${where}. ${me.renews ? 'Renews' : 'Ends'} on ${date}.${me.paidThrough === 'stripe' ? '' : ` To cancel, open ${where}.`}`;
    $('manage').hidden = me.paidThrough !== 'stripe';
  }
  show('account');
  return paid;
}

$('month').append(...Array.from({ length: 12 }, (_, i) =>
  new Option(new Date(2000, i, 1).toLocaleDateString(undefined, { month: 'long' }), i + 1)));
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
  $('sentTo').textContent = email;
  $('digits').value = '';
  show('code');
});
onSubmit('codeForm', async () => {
  const result = await call('POST', '/v1/verify', { email, code: $('digits').value, deviceName: 'Website' });
  ticket = result.ticket ?? null;
  if (result.status !== 'active') { show(result.status); return; }
  token = result.token;
  store.set('token', token);
  signup = null;
  await account();
});
onClick('pay', async () => { location.assign((await call('POST', '/v1/billing/checkout', {})).url); });
onClick('manage', async () => { location.assign((await call('POST', '/v1/billing/manage', {})).url); });
onClick('unblock', async () => {
  const result = await call('POST', '/v1/unblock', { ticket });
  if (result.url) { location.assign(result.url); return; }
  show('email');
  say('Your account is unblocked. Sign in to go on.');
});
const leave = () => { token = null; store.set('token', null); show('welcome'); };
onClick('out', async () => { await call('POST', '/v1/sign-out', {}); leave(); });
onClick('everywhere', async () => { await call('POST', '/v1/sign-out-everywhere', {}); leave(); });
onClick('remove', async () => {
  if ($('remove').dataset.sure !== 'yes') {
    $('remove').dataset.sure = 'yes';
    $('remove').textContent = 'Tap again to delete. This cannot be undone';
    return;
  }
  const { cancelInStore } = await call('DELETE', '/v1/account');
  leave();
  $('goneMore').textContent = cancelInStore.length
    ? `One more step: you can still be charged by ${cancelInStore.map((s) => STORES[s] ?? s).join(' and ')}. Open it and cancel your subscription there.` : '';
  show('gone');
});

(async () => {
  const back = new URLSearchParams(location.search).get('paid');
  if (back !== null) history.replaceState(null, '', '/');
  try {
    if (token) {
      // Stripe's confirmation can arrive a few seconds after the buyer does.
      for (let i = 0; !await account() && back === '1' && i < 5; i++) await new Promise((r) => setTimeout(r, 2000));
      if (back === '1' && $('paid').hidden) say('Your payment is still being confirmed. Refresh this page in a minute.');
      if (back === '0') say('You left before paying. You have not been charged.');
      return;
    }
  } catch (error) { if (token) { say(error.message); return; } }
  try { ({ noticeVersion } = await call('GET', '/v1/start')); show('welcome'); } catch (error) { say(error.message); }
})();
