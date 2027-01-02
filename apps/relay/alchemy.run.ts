import * as Cloudflare from '@alchemy.run/cloudflare'
import * as Alchemy from 'alchemy'
import { Effect } from 'effect'
import Inkan from './src/inkan.ts'

export default Alchemy.Stack(
  'inkan-relay',
  { providers: Cloudflare.providers(), state: Cloudflare.state() },
  Effect.gen(function* () {
    const relay = yield* Inkan
    return { url: relay.url }
  }),
)
