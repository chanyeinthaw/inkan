/** The way to a room: it checks passes before it wakes one, so that a stranger costs as little as possible. */
import { Effect } from 'effect'
import { HttpServerRequest, HttpServerResponse } from 'effect/http'
import { isId } from './frames.ts'
import { invitePage } from './pages.ts'
import { isPass, keyOf } from './passes.ts'
import Room from './room.ts'
import { PROTOCOL, secretOf } from './settings.ts'

/** Answers `/v1/<room>/<device>`, where a device connects, and `/i/<room>/<device>`, a link that a browser opened. */
export const makeDoor = Effect.gen(function* () {
  const rooms = yield* Room
  const secret = yield* secretOf
  return Effect.gen(function* () {
    const request = yield* HttpServerRequest.HttpServerRequest
    const { pathname } = new URL(request.url, 'https://relay')
    if (pathname === '/') return HttpServerResponse.text('Inkan relay\n')
    const [, place, room = '', device = ''] = pathname.split('/')
    if (!isId(room) || !isId(device)) return HttpServerResponse.empty({ status: 404 })
    if (place === 'i') return invitePage
    if (place !== 'v1') return HttpServerResponse.empty({ status: 404 })
    const [protocol, pass = ''] = (request.headers['sec-websocket-protocol'] ?? '')
      .split(',')
      .map(part => part.trim())
    if (request.headers['upgrade']?.toLowerCase() !== 'websocket' || protocol !== PROTOCOL)
      return HttpServerResponse.empty({ status: 426 })
    const key = yield* Effect.promise(() => keyOf(secret, room))
    if (!(yield* Effect.promise(() => isPass(key, device, pass))))
      return HttpServerResponse.empty({ status: 403 })
    return yield* rooms.getByName(room).fetch(request)
  })
})
