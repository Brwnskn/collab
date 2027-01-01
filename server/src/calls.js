// Video calls between people. The server only introduces them to each other: it passes on who is there and how to reach them.
// Picture and sound go straight from device to device, locked, and never through here. Nothing about a call is stored or logged.
import { hmac, randomToken, sameText } from './crypto.js';
import { regionRelays, relaysFor } from './regions.js';

// Everyone sends to everyone. With more than four people the app sends smaller pictures, and with more than eight a phone would run out of breath.
export const MOST = 8;
const HOURS = 12;
const LARGEST = 64_000; // Letters. A description of one connection has a few thousand.

// An invitation holds its own end and a seal, so there is nothing to store and nobody can make one up.
export async function invite(secret, now = Date.now()) {
  const room = randomToken().slice(0, 32), end = now + HOURS * 3_600_000;
  return { call: `${room}.${end}.${(await hmac(secret, `call:${room}:${end}`)).slice(0, 32)}`, until: end };
}
export async function roomOf(secret, call, now = Date.now()) {
  const [, room, end, seal] = /^([0-9a-f]{32})\.(\d{13})\.([0-9a-f]{32})$/.exec(call ?? '') ?? [];
  if (!room || Number(end) <= now) return null;
  return sameText(seal, (await hmac(secret, `call:${room}:${end}`)).slice(0, 32)) ? room : null;
}

// The addresses that help two devices find each other. Without the relay's settings there is only the free finder,
// and people behind a strict office wall may not get through. The key stays here; a device only gets a password that runs out.
// The region's own relays come first, and Cloudflare's stay behind them, so a call still gets through when a relay is down.
export function finder({ TURN_KEY_ID: id, TURN_KEY: key, REGION_RELAYS: relays, RELAY_SECRET: secret } = {}, ask = fetch) {
  const regions = regionRelays(relays);
  const free = [{ urls: ['stun:stun.cloudflare.com:3478'] }];
  const cloudflare = async () => {
    if (!id || !key) return free;
    try {
      const r = await ask(`https://rtc.live.cloudflare.com/v1/turn/keys/${id}/credentials/generate-ice-servers`, {
        method: 'POST',
        headers: { authorization: `Bearer ${key}`, 'content-type': 'application/json' },
        body: JSON.stringify({ ttl: HOURS * 3600 }),
        signal: AbortSignal.timeout(5000),
      });
      const { iceServers } = r.ok ? await r.json() : {};
      const list = [iceServers ?? []].flat();
      return list.length ? list : free;
    } catch { return free; }
  };
  return async (continent) => [...await relaysFor(continent, regions, secret, HOURS * 3600), ...await cloudflare()];
}

// One call. It knows nothing about the network: each person is { send(text), close(code) }.
export class Room {
  #people = new Map();
  get size() { return this.#people.size; }

  // Returns the person's number in this call, or null when it is full.
  enter(person, iceServers) {
    if (this.#people.size >= MOST) return null;
    const id = randomToken().slice(0, 12);
    // The one who comes in calls the others, so two never call each other at the same moment.
    person.send(JSON.stringify({ kind: 'welcome', you: id, people: [...this.#people.keys()], iceServers }));
    this.#tell({ kind: 'came', who: id });
    this.#people.set(id, { ...person, sent: 0, since: Date.now() });
    return id;
  }

  // Someone who was already in the call when the room fell asleep.
  back(id, person) { this.#people.set(id, { ...person, sent: 0, since: Date.now() }); }

  leave(id) {
    if (this.#people.delete(id)) this.#tell({ kind: 'left', who: id });
  }

  // Passes one message on. The sender's name is written here, so nobody can speak for someone else,
  // and only these two kinds go through, so nobody can give another device orders.
  pass(id, text) {
    const me = this.#people.get(id);
    if (!me) return;
    if (Date.now() - me.since > 60_000) Object.assign(me, { sent: 0, since: Date.now() });
    if (typeof text !== 'string' || text.length > LARGEST || ++me.sent > 600) return me.close(1008);
    let m;
    try { m = JSON.parse(text); } catch { return me.close(1003); }
    const to = this.#people.get(m?.to);
    if (m?.kind === 'sdp' && ['offer', 'answer'].includes(m.type) && typeof m.sdp === 'string') {
      to?.send(JSON.stringify({ kind: 'sdp', type: m.type, sdp: m.sdp, from: id, to: m.to }));
    } else if (m?.kind === 'ice' && typeof m.candidate === 'string') {
      to?.send(JSON.stringify({ kind: 'ice', candidate: m.candidate, sdpMid: m.sdpMid, sdpMLineIndex: m.sdpMLineIndex, from: id, to: m.to }));
    }
  }

  #tell(message) {
    const text = JSON.stringify(message);
    for (const p of this.#people.values()) p.send(text);
  }
}
