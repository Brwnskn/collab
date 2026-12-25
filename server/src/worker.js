// Entry point on Cloudflare.
import { createApp } from './app.js';
import { loadConfig } from './config.js';
import { resendSender } from './email.js';
import { createStripe } from './stripe.js';

function build(env) {
  if (!env.RESEND_API_KEY || !env.EMAIL_FROM) throw new Error('RESEND_API_KEY and EMAIL_FROM must be set.');
  const hasStripe = env.STRIPE_SECRET_KEY && env.STRIPE_WEBHOOK_SECRET && env.STRIPE_PRICE_ID && env.SITE_URL;
  return createApp({
    db: env.DB,
    stripe: hasStripe ? createStripe({
      secretKey: env.STRIPE_SECRET_KEY, webhookSecret: env.STRIPE_WEBHOOK_SECRET,
      priceId: env.STRIPE_PRICE_ID, siteUrl: env.SITE_URL,
    }) : null,
    config: loadConfig(env),
    sendEmail: resendSender(env.RESEND_API_KEY, env.EMAIL_FROM),
    place: (request) => ({
      country: request.cf?.country,
      region: request.cf?.regionCode,
      network: request.headers.get('cf-connecting-ip') ?? 'unknown',
    }),
  });
}

export default {
  fetch: (request, env) => build(env).handle(request),
  scheduled: (event, env, context) => context.waitUntil(build(env).tidy()),
};
