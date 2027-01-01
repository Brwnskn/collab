// Entry point on Cloudflare.
import { createApp } from './app.js';
import { loadConfig } from './config.js';
import { resendSender } from './email.js';
import { createStripe } from './stripe.js';
import { createBackups } from './backup.js';
import { storesFrom } from './stores.js';
import { MOST, Room, finder } from './calls.js';

function build(env) {
  if (!env.RESEND_API_KEY || !env.EMAIL_FROM) throw new Error('RESEND_API_KEY and EMAIL_FROM must be set.');
  const hasStripe = env.STRIPE_SECRET_KEY && env.STRIPE_WEBHOOK_SECRET && env.STRIPE_PRICE_ID && env.SITE_URL;
  return createApp({
    db: env.DB,
    stripe: hasStripe ? createStripe({
      secretKey: env.STRIPE_SECRET_KEY, webhookSecret: env.STRIPE_WEBHOOK_SECRET,
      priceId: env.STRIPE_PRICE_ID, siteUrl: env.SITE_URL,
    }) : null,
    stores: storesFrom(env),
    // No AIs, whatever is in the settings. Everybody brings a key of their own.
    ais: {},
    backups: env.BACKUPS && env.BACKUP_KEY ? createBackups({ db: env.DB, box: env.BACKUPS, secret: env.BACKUP_KEY }) : null,
    iceServers: finder(env),
    config: loadConfig(env, { live: true }),
    sendEmail: resendSender(env.RESEND_API_KEY, env.EMAIL_FROM),
    place: (request) => ({
      country: request.cf?.country,
      region: request.cf?.regionCode,
      continent: request.cf?.continent,
      network: request.headers.get('cf-connecting-ip') ?? 'unknown',
    }),
  });
}

export default {
  fetch: async (request, env) => {
    const app = build(env);
    if (new URL(request.url).pathname !== '/v1/call' || request.headers.get('upgrade') !== 'websocket') return app.handle(request);
    const { room, iceServers, problem } = await app.joinCall(request);
    if (problem) return problem;
    const door = new Request('https://call/', { headers: { upgrade: 'websocket', 'x-ice': JSON.stringify(iceServers) } });
    return env.CALLS.get(env.CALLS.idFromName(room)).fetch(door);
  },
  scheduled: (event, env, context) => {
    const app = build(env);
    const work = { '17 8 * * *': app.backUp, '47 * * * *': async () => { await app.unused(); }, '7 * * * *': app.recheck }[event.cron] ?? app.tidy;
    context.waitUntil(work());
  },
};

// One of these exists for each call, for as long as someone is in it. It sleeps while nobody says anything, so a long call costs next to nothing.
// It keeps no names and no messages. Each connection carries only its own number in the call.
export class CallRoom {
  constructor(ctx) {
    this.ctx = ctx;
    this.room = new Room();
    for (const ws of ctx.getWebSockets()) this.room.back(ws.deserializeAttachment(), this.#person(ws));
  }

  #person(ws) {
    return {
      send: (text) => { try { ws.send(text); } catch { /* Already gone. */ } },
      close: (code) => { try { ws.close(code); } catch { /* Already gone. */ } },
    };
  }

  fetch(request) {
    if (this.room.size >= MOST) return new Response('{"error":"call_full"}', { status: 409, headers: { 'content-type': 'application/json' } });
    const [theirs, ours] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(ours);
    ours.serializeAttachment(this.room.enter(this.#person(ours), JSON.parse(request.headers.get('x-ice'))));
    return new Response(null, { status: 101, webSocket: theirs });
  }

  webSocketMessage(ws, message) { this.room.pass(ws.deserializeAttachment(), message); }
  webSocketClose(ws) {
    this.#person(ws).close(1000);
    this.room.leave(ws.deserializeAttachment());
  }
  webSocketError(ws) { this.room.leave(ws.deserializeAttachment()); }
}
