// Asks each app store itself what somebody bought. The app's word is never enough.
// Every store is { look({ proof, owner }) }, which returns the facts we keep, or null when the purchase is not valid here.
// owner is the number the app gave the store when buying, so a purchase can only count for the account that made it.
import { hmac } from './crypto.js';

export class WrongOwner extends Error {}

const enc = new TextEncoder();
const b64url = (data) => btoa(String.fromCharCode(...new Uint8Array(typeof data === 'string' ? enc.encode(data) : data)))
  .replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
const fromB64url = (text) => Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), (c) => c.charCodeAt(0));

// The words inside a signed note. The signature is not checked here, so what it says is only used to look things up,
// or when it came straight from the store over its own locked connection.
export function readSigned(text) {
  try {
    const body = JSON.parse(new TextDecoder().decode(fromB64url(String(text).split('.')[1])));
    return body && typeof body === 'object' ? body : null;
  } catch { return null; }
}

const KINDS = {
  RS256: [{ name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, { name: 'RSASSA-PKCS1-v1_5' }],
  ES256: [{ name: 'ECDSA', namedCurve: 'P-256' }, { name: 'ECDSA', hash: 'SHA-256' }],
};
async function signed(kind, pem, head, body) {
  const [type, how] = KINDS[kind];
  const raw = Uint8Array.from(atob(pem.replaceAll('\\n', '\n').replace(/-----[^-]+-----|\s/g, '')), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', raw, type, false, ['sign']);
  const text = `${b64url(JSON.stringify({ alg: kind, typ: 'JWT', ...head }))}.${b64url(JSON.stringify(body))}`;
  return `${text}.${b64url(await crypto.subtle.sign(how, key, enc.encode(text)))}`;
}

// The number a store gets in place of the account's own. It looks like the kind Apple asks for, and tells nobody who it is.
// It comes from the email address, so someone who deletes the account and joins again can still bring back what they paid for.
export async function ownerNumber(secret, email) {
  const h = await hmac(secret, `store-owner:${email}`);
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-4${h.slice(13, 16)}-a${h.slice(17, 20)}-${h.slice(20, 32)}`;
}

function caller(fetcher) {
  return async (url, { missing = [404], over = [], ...options } = {}) => {
    const response = await fetcher(url, { ...options, signal: AbortSignal.timeout(15_000) });
    if (over.includes(response.status)) return { gone: true };
    if (missing.includes(response.status)) return null;
    // Never include what was sent: it may hold a proof of purchase.
    if (!response.ok) throw new Error(`The store answered ${response.status}`);
    return response.status === 204 ? {} : response.json().catch(() => ({}));
  };
}

// Keeps a sign-in until shortly before it runs out.
function kept(clock, get) {
  let now = null;
  return async () => {
    if (!now || now.until <= clock()) {
      const { token, seconds } = await get();
      now = { token, until: clock() + Math.max(0, seconds - 120) * 1000 };
    }
    return now.token;
  };
}

const sameOwner = (found, owner) => {
  if (found && owner && String(found).toLowerCase() !== owner.toLowerCase()) throw new WrongOwner('another account');
};

export function createGoogle({ packageName, productId, email, privateKey, allowTests = false, clock = Date.now, fetcher = (...a) => fetch(...a) }) {
  const call = caller(fetcher);
  const base = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodeURIComponent(packageName)}/purchases`;
  const token = kept(clock, async () => {
    const now = Math.floor(clock() / 1000);
    const assertion = await signed('RS256', privateKey, {}, {
      iss: email, scope: 'https://www.googleapis.com/auth/androidpublisher', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
    });
    const got = await call('https://oauth2.googleapis.com/token', {
      missing: [], method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }).toString(),
    });
    return { token: got.access_token, seconds: got.expires_in };
  });
  return {
    // Google's own page for this one subscription: the card, and cancelling.
    manageUrl: `https://play.google.com/store/account/subscriptions?${new URLSearchParams({ sku: productId, package: packageName })}`,
    async look({ proof, owner }) {
      if (typeof proof !== 'string' || !/^[\w.-]{20,1000}$/.test(proof)) return null;
      const headers = { authorization: `Bearer ${await token()}` };
      const p = await call(`${base}/subscriptionsv2/tokens/${encodeURIComponent(proof)}`, { headers, missing: [400, 404], over: [410] });
      // Google's own word for a subscription that has been over for a long time. Not finding one (404) is no such word.
      if (p?.gone) return { gone: true, externalId: proof, status: 'ended', renews: false, paidUntil: 0 };
      const line = p?.lineItems?.find((l) => l.productId === productId);
      if (!line || (p.testPurchase && !allowTests)) return null;
      sameOwner(p.externalAccountIdentifiers?.obfuscatedExternalAccountId, owner);
      const until = Date.parse(line.expiryTime ?? '') || 0;
      const state = String(p.subscriptionState).replace('SUBSCRIPTION_STATE_', '');
      // Not paid yet, for example cash at a shop. Nothing opens before the money is there.
      if (state === 'PENDING') return { pending: true };
      if (state.startsWith('PENDING') || state === 'UNSPECIFIED') return null;
      const open = ['ACTIVE', 'IN_GRACE_PERIOD', 'CANCELED'].includes(state) && until > clock();
      return {
        externalId: proof, proof,
        // In the days of grace the plan stays open, but the user has to hear that the payment failed.
        // A pause is the user's own wish, not a failed payment: nothing is open, and it is looked at again until it goes on.
        status: ['IN_GRACE_PERIOD', 'ON_HOLD'].includes(state) ? 'problem' : open || state === 'PAUSED' ? 'active' : 'ended',
        renews: open && state !== 'CANCELED' && line.autoRenewingPlan?.autoRenewEnabled !== false,
        paidUntil: open ? until : Math.min(until, clock()),
        // Google counts every renewal with an order number of its own. After a failure the last one may be the failed one.
        payment: ['ACTIVE', 'CANCELED'].includes(state) ? {
          id: line.latestSuccessfulOrderId ?? p.latestOrderId ?? `${proof}:${until}`,
          ...(line.autoRenewingPlan?.recurringPrice?.currencyCode && {
            millis: Number(line.autoRenewingPlan.recurringPrice.units ?? 0) * 1000 + Math.round((line.autoRenewingPlan.recurringPrice.nanos ?? 0) / 1e6),
            currency: line.autoRenewingPlan.recurringPrice.currencyCode,
          }),
        } : null,
        // Someone who subscribes again gets a new number. The old one must not count as a second plan.
        replaces: p.linkedPurchaseToken ?? null,
        // Google gives the money back after three days unless we say the purchase arrived.
        finish: p.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING' && open
          ? async () => { await call(`${base}/subscriptions/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(proof)}:acknowledge`, { method: 'POST', headers, missing: [], body: '{}' }); }
          : null,
      };
    },
    // Google's message is only a hint. The facts are then asked from Google itself.
    hint: (news) => {
      try {
        const body = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(news.message.data), (c) => c.charCodeAt(0))));
        return body.packageName === packageName ? body.subscriptionNotification?.purchaseToken ?? body.voidedPurchaseNotification?.purchaseToken ?? null : null;
      } catch { return null; }
    },
  };
}

export function createApple({
  bundleId, productId, issuerId, keyId, privateKey, allowTests = false, clock = Date.now, fetcher = (...a) => fetch(...a),
  host = 'https://api.storekit.apple.com', testHost = 'https://api.storekit-sandbox.apple.com',
}) {
  const call = caller(fetcher);
  const token = kept(clock, async () => {
    const now = Math.floor(clock() / 1000);
    return {
      token: await signed('ES256', privateKey, { kid: keyId }, { iss: issuerId, iat: now, exp: now + 1200, aud: 'appstoreconnect-v1', bid: bundleId }),
      seconds: 1200,
    };
  });
  return {
    manageUrl: 'https://apps.apple.com/account/subscriptions',
    async look({ proof, owner }) {
      // The app sends Apple's signed note, or only its number when a purchase is looked at again.
      const number = /^\d{1,32}$/.test(String(proof)) ? String(proof) : String(readSigned(proof)?.originalTransactionId ?? readSigned(proof)?.transactionId ?? '');
      if (!/^\d{1,32}$/.test(number)) return null;
      const headers = { authorization: `Bearer ${await token()}` };
      let answer = await call(`${host}/inApps/v1/subscriptions/${number}`, { headers, missing: [400, 404] });
      if (!answer && allowTests) answer = await call(`${testHost}/inApps/v1/subscriptions/${number}`, { headers, missing: [400, 404] });
      if (!answer || answer.bundleId !== bundleId || (answer.environment !== 'Production' && !allowTests)) return null;
      const all = (answer.data ?? []).flatMap((g) => g.lastTransactions ?? [])
        .map((l) => ({ status: l.status, sale: readSigned(l.signedTransactionInfo), next: readSigned(l.signedRenewalInfo) }))
        .filter((l) => l.sale?.productId === productId && l.sale.bundleId === bundleId);
      const found = all.find((l) => l.sale.originalTransactionId === number) ?? all[0];
      if (!found) return null;
      const { sale, next, status } = found;
      // A family member's copy is not a purchase of its own.
      if (sale.inAppOwnershipType && sale.inAppOwnershipType !== 'PURCHASED') return null;
      // Apple's numbers can be guessed, so a purchase without an owner counts for nobody.
      if (owner && !sale.appAccountToken) return null;
      sameOwner(sale.appAccountToken, owner);
      const until = Math.max(sale.expiresDate ?? 0, status === 4 ? next?.gracePeriodExpiresDate ?? 0 : 0);
      // 1 active, 2 expired, 3 asking for payment again, 4 a few days' grace, 5 given back
      const open = [1, 4].includes(status) && !sale.revocationDate && until > clock();
      return {
        externalId: sale.originalTransactionId, proof: sale.originalTransactionId,
        status: [3, 4].includes(status) && !sale.revocationDate ? 'problem' : open ? 'active' : 'ended',
        renews: open && next?.autoRenewStatus === 1,
        paidUntil: open ? until : Math.min(until, sale.revocationDate ?? Infinity, clock()),
        // Apple's last sale is always one that was paid.
        payment: sale.transactionId ? {
          id: sale.transactionId, at: sale.purchaseDate,
          ...(sale.currency && Number.isFinite(sale.price) && { millis: sale.price, currency: sale.currency }),
        } : null,
        replaces: null, finish: null,
      };
    },
    hint: (news) => {
      const data = readSigned(news.signedPayload)?.data;
      return data?.bundleId === bundleId ? readSigned(data.signedTransactionInfo)?.originalTransactionId ?? null : null;
    },
  };
}

export function createMicrosoft({ productId, tenantId, clientId, clientSecret, clock = Date.now, fetcher = (...a) => fetch(...a) }) {
  const call = caller(fetcher);
  const signIn = (audience) => kept(clock, async () => {
    const got = await call(`https://login.microsoftonline.com/${encodeURIComponent(tenantId)}/oauth2/token`, {
      missing: [], method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'client_credentials', client_id: clientId, client_secret: clientSecret, resource: audience }).toString(),
    });
    return { token: got.access_token, seconds: Number(got.expires_in) };
  });
  const service = signIn('https://onestore.microsoft.com');
  const ticket = signIn('https://onestore.microsoft.com/b2b/keys/create/purchase');
  // A key lasts 90 days, or 30 for newer apps, and only a key that still works can be renewed. So it is renewed early.
  async function fresh(proof, key) {
    if (!key.exp || key.exp * 1000 - clock() > 76 * 86_400_000) return proof;
    try {
      const got = await call('https://purchase.mp.microsoft.com/v6.0/b2b/keys/renew', {
        method: 'POST', missing: [], headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ serviceTicket: await service(), key: proof }),
      });
      return typeof got.key === 'string' && got.key ? got.key : proof;
    } catch { return proof; } // The old one still works. It is tried again at the next look.
  }
  const OWNER = 'http://schemas.microsoft.com/marketplace/2015/08/claims/key/userId';
  return {
    // The app trades this for a key that says who bought. It can do nothing else.
    ticket,
    manageUrl: 'https://account.microsoft.com/services',
    async look({ proof, owner }) {
      const key = readSigned(proof);
      if (typeof proof !== 'string' || proof.length > 8000 || !key) return null;
      // Microsoft refuses a key that was changed, so after its answer the name inside it can be trusted.
      const items = [];
      let more;
      do {
        const answer = await call('https://purchase.mp.microsoft.com/v8.0/b2b/recurrences/query', {
          method: 'POST', missing: [404], headers: { authorization: `Bearer ${await service()}`, 'content-type': 'application/json' },
          body: JSON.stringify({ b2bKey: proof, ...(more && { continuationToken: more }) }),
        });
        if (!answer) return null;
        items.push(...(answer.items ?? []));
        more = answer.continuationToken;
      } while (more && items.length < 200);
      if (owner && key[OWNER] !== owner) throw new WrongOwner('another account');
      const mine = items.filter((i) => i.productId === productId)
        .sort((a, b) => Date.parse(b.expirationTime) - Date.parse(a.expirationTime));
      const best = mine[0];
      if (!best) return null;
      const grace = best.recurrenceState === 'InDunning' ? Date.parse(best.expirationTimeWithGrace ?? '') || 0 : 0;
      const until = Math.max(Date.parse(best.expirationTime) || 0, grace);
      const open = ['Active', 'InDunning', 'None'].includes(best.recurrenceState) && until > clock();
      return {
        externalId: best.id, proof: await fresh(proof, key),
        status: open ? best.recurrenceState === 'InDunning' ? 'problem' : 'active' : 'ended',
        renews: open && best.autoRenew === true,
        // Microsoft gives no order number and no amount. Every paid month has an end of its own.
        payment: open && best.recurrenceState !== 'InDunning' ? { id: `${best.id}:${best.expirationTime}` } : null,
        paidUntil: open ? until : Math.min(until, clock()),
        replaces: null, finish: null,
      };
    },
    // Microsoft sends no messages about this, so the server looks again by itself.
    hint: () => null,
  };
}

// Turns on whichever stores have been set up.
export function storesFrom(env) {
  const stores = {};
  const allowTests = env.STORE_TESTS === 'yes';
  if (env.GOOGLE_PACKAGE && env.GOOGLE_PRODUCT && env.GOOGLE_EMAIL && env.GOOGLE_KEY) {
    stores.google = createGoogle({ packageName: env.GOOGLE_PACKAGE, productId: env.GOOGLE_PRODUCT, email: env.GOOGLE_EMAIL, privateKey: env.GOOGLE_KEY, allowTests });
  }
  if (env.APPLE_BUNDLE && env.APPLE_PRODUCT && env.APPLE_ISSUER && env.APPLE_KEY_ID && env.APPLE_KEY) {
    stores.apple = createApple({ bundleId: env.APPLE_BUNDLE, productId: env.APPLE_PRODUCT, issuerId: env.APPLE_ISSUER, keyId: env.APPLE_KEY_ID, privateKey: env.APPLE_KEY, allowTests });
  }
  if (env.MICROSOFT_PRODUCT && env.MICROSOFT_TENANT && env.MICROSOFT_CLIENT && env.MICROSOFT_SECRET) {
    stores.microsoft = createMicrosoft({ productId: env.MICROSOFT_PRODUCT, tenantId: env.MICROSOFT_TENANT, clientId: env.MICROSOFT_CLIENT, clientSecret: env.MICROSOFT_SECRET });
  }
  return stores;
}
