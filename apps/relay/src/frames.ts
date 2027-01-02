/** What devices and the relay say to each other. `packages/relay/src/frames.blood` describes it and does the same. */

export const MOST_BYTES = 1024 * 1024
/** A device sends this many frames at full speed, and then one a second. */
export const BURST = 500
/** How many more it may send after it was told to wait, for what was on its way. */
export const GRACE = 100
/** For how long it is told to wait. */
export const SLOW_MS = 10_000

/** Why a relay ends a connection. */
export const Why = {
  replaced: 4000,
  badPass: 4001,
  shutOut: 4003,
  full: 4005,
  tooFast: 4008,
  badFrame: 4009,
  silent: 4010,
} as const

const SEND = 1
const SHUT_OUT = 2
const ABOUT = 3
const FREE = 4

export const KINDS = ['', 'mac', 'iphone', 'cli', 'extension'] as const

export type FromDevice =
  | Readonly<{ kind: 'send'; to: string; data: Uint8Array }>
  | Readonly<{ kind: 'shutOut' | 'free'; device: string; proof: Uint8Array }>
  | Readonly<{ kind: 'about'; device: string; is: (typeof KINDS)[number]; mark: string }>

const hex = (bytes: Uint8Array) => bytes.toHex()
const idOf = (id: string) => Uint8Array.fromHex(id)

export const isId = (text: string) => /^[0-9a-f]{32}$/.test(text)

/** None for anything that no device sends. */
export function read(said: Uint8Array): FromDevice | null {
  if (said.length < 17) return null
  const device = hex(said.subarray(1, 17))
  const rest = said.subarray(17)
  if (said[0] === SEND) return { kind: 'send', to: device, data: rest }
  if (said[0] === SHUT_OUT && rest.length === 32) return { kind: 'shutOut', device, proof: rest }
  if (said[0] === FREE && rest.length === 32) return { kind: 'free', device, proof: rest }
  if (said[0] === ABOUT && rest.length === 5)
    return { kind: 'about', device, is: KINDS[rest[0] ?? 0] ?? '', mark: hex(rest.subarray(1)) }
  return null
}

function frame(kind: number, ...parts: ReadonlyArray<Uint8Array>) {
  const out = new Uint8Array(1 + parts.reduce((size, part) => size + part.length, 0))
  out[0] = kind
  let at = 1
  for (const part of parts) {
    out.set(part, at)
    at += part.length
  }
  return out
}

export const from = (device: string, data: Uint8Array) => frame(1, idOf(device), data)
export const there = (devices: ReadonlyArray<string>) => frame(2, ...devices.map(idOf))
export const came = (device: string) => frame(3, idOf(device))
export const left = (device: string) => frame(4, idOf(device))
const numbers = (kind: number, ...all: ReadonlyArray<number>) =>
  frame(kind, new Uint8Array(Uint32Array.from(all).buffer))
export const slow = (ms: number) => numbers(5, ms)
export const places = (taken: number, most: number) => numbers(6, taken, most)
export const placed = (devices: ReadonlyArray<string>) => frame(7, ...devices.map(idOf))
