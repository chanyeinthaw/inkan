import { Config, Effect, Redacted } from 'effect'

/** 32 random bytes in base64url, from which all keys follow. Whoever has it can enter every room. */
export const secretOf = Config.Redacted('RELAY_SECRET').pipe(
  Effect.map(secret => Uint8Array.fromBase64(Redacted.value(secret), { alphabet: 'base64url' })),
)

/** What Clerk calls its Frontend API, such as `https://clerk.example.com`. It signs the tokens and has its script. */
export const clerkUrlOf = Config.String('CLERK_URL')
export const clerkKeyOf = Config.String('CLERK_PUBLISHABLE_KEY')

/**
 * What a device asks for and gets as the protocol of its WebSocket. Its pass is the second name that it asks for, because a
 * browser cannot send a header with a WebSocket.
 */
export const PROTOCOL = 'inkan'
