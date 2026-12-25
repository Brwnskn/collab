const enc = new TextEncoder();
const hex = (buffer) => [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, '0')).join('');

export async function hmac(secret, text) {
  const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await crypto.subtle.sign('HMAC', key, enc.encode(text)));
}

export const sha256 = async (text) => hex(await crypto.subtle.digest('SHA-256', enc.encode(text)));

export const randomToken = () => hex(crypto.getRandomValues(new Uint8Array(32)));

// Six digits, every value equally likely.
export function randomCode() {
  const limit = Math.floor(2 ** 32 / 1_000_000) * 1_000_000;
  const box = new Uint32Array(1);
  do crypto.getRandomValues(box); while (box[0] >= limit);
  return String(box[0] % 1_000_000).padStart(6, '0');
}

export function sameText(a, b) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
