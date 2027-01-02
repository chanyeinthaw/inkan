/**
 * Passes. The relay keeps one secret and no list: a room's key follows from the secret, and a device's pass from that
 * key. Whoever has a room's key can let devices in and shut them out.
 */
const encoder = new TextEncoder()

const importKey = (key: Uint8Array<ArrayBuffer>) =>
  crypto.subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify'])

export async function keyOf(secret: Uint8Array<ArrayBuffer>, room: string) {
  const key = await importKey(secret)
  return new Uint8Array(await crypto.subtle.sign('HMAC', key, encoder.encode(`room|${room}`)))
}

/** `verify` compares in the same time, whatever differs. */
const isMark = async (key: Uint8Array<ArrayBuffer>, text: string, mark: Uint8Array<ArrayBuffer>) =>
  crypto.subtle.verify('HMAC', await importKey(key), mark, encoder.encode(text))

export async function isPass(key: Uint8Array<ArrayBuffer>, device: string, pass: string) {
  if (!/^[\w-]{43}$/.test(pass)) return false
  return isMark(key, `pass|${device}`, Uint8Array.fromBase64(pass, { alphabet: 'base64url' }))
}

/** Whether somebody with the room's key wants this for a device: to shut it `out`, or to `free` its place. */
export const isProof = (
  key: Uint8Array<ArrayBuffer>,
  what: 'out' | 'free',
  device: string,
  proof: Uint8Array,
) => isMark(key, `${what}|${device}`, new Uint8Array(proof))
