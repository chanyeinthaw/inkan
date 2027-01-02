/** What one Clerk user has: a room for one vault. Its name is the user's id. */
import * as Cloudflare from '@alchemy.run/cloudflare'
import { Effect, Semaphore } from 'effect'
import Room from './room.ts'

/** How many places a room has, by the plan that its owner is on. */
const PLACES = { free: 5 } as const

/** `vault` is the hash of a vault's id. Only its devices know the id, so a stolen sign-in does not get the room's key. */
type Kept = Readonly<{ room: string; vault: string; plan: keyof typeof PLACES; createdAt: number }>

const KEPT = 'account'

export default class Account extends Cloudflare.DurableObject<Account>()(
  'Account',
  Effect.gen(function* () {
    const state = yield* Cloudflare.DurableObjectState
    const rooms = yield* Room
    // Two that claim at once would each open a room.
    const turn = yield* Semaphore.make(1)
    return Effect.succeed({
      /** The room of a vault, or null when the account has another vault, which it then `replaces` only when told to. */
      claim: Effect.fn(function* (vault: string, replaces: boolean) {
        const before = yield* state.storage.get<Kept>(KEPT)
        if (before?.vault === vault) return before.room
        if (before && !replaces) return null
        if (before) yield* rooms.getByName(before.room).close()
        const plan = before?.plan ?? 'free'
        const room = crypto.getRandomValues(new Uint8Array(16)).toHex()
        yield* rooms.getByName(room).open(PLACES[plan])
        yield* state.storage.put(KEPT, {
          room,
          vault,
          plan,
          createdAt: before?.createdAt ?? Date.now(),
        } satisfies Kept)
        return room
      }, turn.withPermits(1)),

      /** The devices that have a place in its room. */
      places: Effect.fn(function* () {
        const mine = yield* state.storage.get<Kept>(KEPT)
        return mine ? yield* rooms.getByName(mine.room).places() : { most: 0, in: [] }
      }),
      free: Effect.fn(function* (device: string) {
        const mine = yield* state.storage.get<Kept>(KEPT)
        if (mine) yield* rooms.getByName(mine.room).free(device)
      }),
    })
  }),
) {}
