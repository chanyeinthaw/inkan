import * as Cloudflare from '@alchemy.run/cloudflare'
import * as Alchemy from 'alchemy'
import { Effect } from 'effect'
import Relay from './src/worker.ts'

export default Alchemy.Stack(
  'inkan-relay',
  { providers: Cloudflare.providers(), state: Cloudflare.state() },
  Effect.gen(function* () {
    const relay = yield* Relay
    return { url: relay.url }
  }),
)
