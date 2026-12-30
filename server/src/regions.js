// Carl's plan for calls around the world, Dec 29, 2026: every region can have relays of its own.
// Cloudflare tells the server which of these seven continents someone is on, and a device can't fake it.
//
// A region without relays of its own uses Cloudflare's, which answer from the nearest place by themselves. Today that is
// every region. To open one, set REGION_RELAYS to, for example,
//   {"africa":{"stunUrls":["stun:..."],"turnUrls":["turn:..."],"allowAutoSelection":true}}
// and RELAY_SECRET to the secret those relays share with this server (coturn calls it static-auth-secret).
export const WORLD_REGIONS = {
  AF: 'africa', SA: 'southAmerica', NA: 'northAmerica', EU: 'europe', AS: 'asia', OC: 'oceania', AN: 'antarctica',
};

export function regionRelays(text) {
  if (!text) return {};
  const all = JSON.parse(text);
  for (const [region, { stunUrls = [], turnUrls = [], allowAutoSelection = true }] of Object.entries(all)) {
    if (!Object.values(WORLD_REGIONS).includes(region)) throw new Error(`REGION_RELAYS: ${region} is not a region.`);
    // Addresses under "example" belong to nobody. They are for papers, and a call would wait for them in vain.
    const wrong = [...stunUrls.filter((u) => !/^stuns?:[\w.-]+/.test(u)), ...turnUrls.filter((u) => !/^turns?:[\w.-]+/.test(u)),
      ...[...stunUrls, ...turnUrls].filter((u) => /\bexample(\.(com|net|org))?(?=[:?]|$)/.test(u))];
    if (wrong.length) throw new Error(`REGION_RELAYS: ${wrong[0]} is not a real address.`);
    all[region] = { stunUrls, turnUrls, allowAutoSelection };
  }
  return all;
}

// The region's own relays for someone on this continent, with a password that runs out. Empty when it has none.
export async function relaysFor(continent, relays, secret, seconds, now = Date.now()) {
  const own = relays[WORLD_REGIONS[continent]];
  if (!own?.allowAutoSelection) return [];
  const list = own.stunUrls.length ? [{ urls: own.stunUrls }] : [];
  if (own.turnUrls.length && secret) {
    const enc = new TextEncoder(), username = String(Math.floor(now / 1000) + seconds);
    const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-1' }, false, ['sign']);
    const seal = new Uint8Array(await crypto.subtle.sign('HMAC', key, enc.encode(username)));
    list.push({ urls: own.turnUrls, username, credential: btoa(String.fromCharCode(...seal)) });
  }
  return list;
}
