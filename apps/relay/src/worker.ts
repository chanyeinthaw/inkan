/** The door: it checks passes before it wakes a room, so that a stranger costs as little as possible. */
import * as Cloudflare from '@alchemy.run/cloudflare'
import { Effect } from 'effect'
import { Headers, HttpServerRequest, HttpServerResponse } from 'effect/http'
import { isId } from './frames.ts'
import { isPass, keyOf } from './passes.ts'
import Room from './room.ts'
import { mostOf, PROTOCOL, secretOf } from './settings.ts'

export default Cloudflare.Worker(
  'Relay',
  { main: import.meta.url, compatibility: { date: '2026-11-01' } },
  Effect.gen(function* () {
    const rooms = yield* Room
    const secret = yield* secretOf
    const most = yield* mostOf
    return {
      fetch: Effect.gen(function* () {
        const request = yield* HttpServerRequest.HttpServerRequest
        const [, version, room = '', device = ''] = new URL(
          request.url,
          'https://relay',
        ).pathname.split('/')
        if (version !== 'v1' || !isId(room) || !isId(device))
          return HttpServerResponse.text('Inkan relay\n', { status: version === '' ? 200 : 404 })
        const [protocol, pass = ''] = (request.headers['sec-websocket-protocol'] ?? '')
          .split(',')
          .map(part => part.trim())
        if (request.headers['upgrade']?.toLowerCase() !== 'websocket' || protocol !== PROTOCOL)
          return HttpServerResponse.empty({ status: 426 })
        const key = yield* Effect.promise(() => keyOf(secret, room))
        if (!(yield* Effect.promise(() => isPass(key, device, pass))))
          return HttpServerResponse.empty({ status: 403 })
        return yield* rooms
          .getByName(room)
          .fetch(
            request.modify({ headers: Headers.set(request.headers, 'x-inkan-most', `${most}`) }),
          )
      }),
    }
  }),
)
