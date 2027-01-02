// Payment for the website and Linux. Stripe shows its own card form, so card numbers never reach us.
import { hmac, sameText } from './crypto.js';

// Money that has no smaller part, so Stripe's number is already the whole amount.
const WHOLE = new Set(['bif', 'clp', 'djf', 'gnf', 'jpy', 'kmf', 'krw', 'mga', 'pyg', 'rwf', 'vnd', 'vuv', 'xaf', 'xof', 'xpf']);

const VERSION = '2026-11-18.endive';

export function createStripe({ secretKey, webhookSecret, priceId, siteUrl, clock = Date.now, fetcher = (...a) => fetch(...a) }) {
  async function call(method, path, fields, idempotencyKey) {
    const response = await fetcher(`https://api.stripe.com/v1/${path}`, {
      method,
      headers: {
        authorization: `Bearer ${secretKey}`,
        'stripe-version': VERSION,
        ...(fields && { 'content-type': 'application/x-www-form-urlencoded' }),
        ...(idempotencyKey && { 'idempotency-key': idempotencyKey }),
      },
      body: fields && new URLSearchParams(fields).toString(),
      signal: AbortSignal.timeout(15_000),
    });
    if (!response.ok) throw new Error(`Stripe answered ${response.status}`);
    return response.json();
  }

  // Turns Stripe's answer into the few facts we keep.
  function facts(sub) {
    const ends = (sub.items?.data ?? []).map((item) => item.current_period_end ?? 0);
    const paid = sub.status === 'active';
    const over = ['canceled', 'incomplete_expired', 'unpaid', 'paused'].includes(sub.status);
    const bill = sub.latest_invoice;
    return {
      externalId: sub.id,
      accountId: sub.metadata?.account_id,
      customerId: typeof sub.customer === 'string' ? sub.customer : sub.customer?.id,
      status: paid ? 'active' : over ? 'ended' : 'problem',
      renews: paid && !sub.cancel_at_period_end && !sub.cancel_at,
      // Only a paid subscription moves the date. An unpaid renewal must not.
      paidUntil: paid ? Math.max(0, ...ends) * 1000 : null,
      // For the billing history. What was really paid, with tax.
      payment: bill?.status === 'paid' && bill.amount_paid > 0 ? {
        id: bill.id, at: (bill.status_transitions?.paid_at ?? bill.created) * 1000,
        millis: bill.amount_paid * (WHOLE.has(bill.currency) ? 1000 : 10), currency: bill.currency.toUpperCase(),
      } : null,
    };
  }

  return {
    async checkout(account, attempt, closes) {
      const session = await call('POST', 'checkout/sessions', {
        mode: 'subscription',
        'line_items[0][price]': priceId,
        'line_items[0][quantity]': '1',
        customer_email: account.email,
        'subscription_data[metadata][account_id]': account.id,
        expires_at: String(Math.floor(closes / 1000)),
        // Tax is added on top of the price.
        'automatic_tax[enabled]': 'true',
        billing_address_collection: 'required',
        // Asks the buyer's bank to confirm, where the bank supports it.
        'payment_method_options[card][request_three_d_secure]': 'any',
        success_url: `${siteUrl}/?paid=1`,
        cancel_url: `${siteUrl}/?paid=0`,
      }, attempt);
      return { id: session.id, url: session.url };
    },
    portal: async (customerId) =>
      (await call('POST', 'billing_portal/sessions', { customer: customerId, return_url: `${siteUrl}/` })).url,
    cancelNow: async (id) => facts(await call('DELETE', `subscriptions/${encodeURIComponent(id)}`)),
    look: async (id) => facts(await call('GET', `subscriptions/${encodeURIComponent(id)}?${new URLSearchParams({ 'expand[]': 'latest_invoice' })}`)),

    // Checks that a message really came from Stripe. Returns the event, or null.
    async readEvent(text, header) {
      const parts = (header ?? '').split(',').map((p) => p.split('='));
      const time = parts.find(([k]) => k === 't')?.[1];
      if (!time || !(Math.abs(clock() / 1000 - Number(time)) <= 300)) return null;
      const expected = await hmac(webhookSecret, `${time}.${text}`);
      if (!parts.some(([k, v]) => k === 'v1' && v && sameText(v, expected))) return null;
      try { return JSON.parse(text); } catch { return null; }
    },
  };
}

// Finds the subscription an event is about.
export function subscriptionIn(event) {
  const object = event.data?.object;
  if (event.type?.startsWith('customer.subscription.')) return object?.id;
  if (event.type === 'checkout.session.completed') return object?.subscription;
  if (event.type === 'invoice.paid' || event.type === 'invoice.payment_failed') {
    return object?.parent?.subscription_details?.subscription;
  }
  return null;
}
