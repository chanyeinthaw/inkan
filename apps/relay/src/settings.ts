import { Config, Effect, Redacted } from 'effect'

/** 32 random bytes in base64url, from which all keys follow. Whoever has it can enter every room. */
export const secretOf = Config.Redacted('RELAY_SECRET').pipe(
  Effect.map(secret => Uint8Array.fromBase64(Redacted.value(secret), { alphabet: 'base64url' })),
)

/** How many devices may be in a room at once, or 0 for any number. */
export const mostOf = Config.Int('RELAY_MOST_DEVICES').pipe(Config.withDefault(0))

/**
 * What a device asks for and gets as the protocol of its WebSocket. Its pass is the second name that it asks for, because a
 * browser cannot send a header with a WebSocket.
 */
export const PROTOCOL = 'inkan'
