/** The relay that somebody has on their own Cloudflare account. Its rooms have no limit, and it knows no accounts. */
import * as Cloudflare from '@alchemy.run/cloudflare'
import { Effect } from 'effect'
import { makeDoor } from './door.ts'

export default Cloudflare.Worker(
  'Relay',
  { main: import.meta.url, compatibility: { date: '2026-11-01' } },
  Effect.gen(function* () {
    return { fetch: yield* makeDoor }
  }),
)
