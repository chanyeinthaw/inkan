/**
 * One room: who is there, and what goes to whom. It sleeps between messages, so what it has to remember of a connection
 * is with the connection. Of a vault it stores nothing. `packages/relay/src/room.blood` has the same rules.
 */
import * as Cloudflare from '@alchemy.run/cloudflare'
import { Effect, Schema } from 'effect'
import { HttpServerRequest, HttpServerResponse } from 'effect/http'
import * as Frames from './frames.ts'
import { isProof, keyOf } from './passes.ts'
import { PROTOCOL, secretOf } from './settings.ts'

/** A connection of a device. `budget` is in thousandths of a frame, as of `at`. */
const Member = Schema.Struct({
  device: Schema.String,
  room: Schema.String,
  budget: Schema.Finite,
  at: Schema.Finite,
  wasTold: Schema.Boolean,
})
type Member = typeof Member.Type

/** The devices that were shut out, which is all that a room stores. */
const OUT = 'out'

const refilled = (member: Member, now: number) =>
  Math.min(Frames.BURST * 1000, member.budget + Math.max(now - member.at, 0))

const memberOf = (socket: Cloudflare.WebSocket) => socket.deserializeAttachment<Member>()

export default class Room extends Cloudflare.DurableObject<Room>()(
  'Room',
  Effect.gen(function* () {
    const state = yield* Cloudflare.DurableObjectState
    const secret = yield* Effect.orDie(secretOf)
    return Effect.sync(() => {
      // A browser cannot ping by itself. Cloudflare answers this without waking the room.
      state.raw.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'))

      const isOut = Effect.fn(function* (device: string) {
        return ((yield* state.storage.get<ReadonlyArray<string>>(OUT)) ?? []).includes(device)
      })

      /** Everyone else who is there. */
      const others = Effect.fn(function* (device: string) {
        const all = yield* state.getWebSockets()
        return all.flatMap(socket => {
          const member = memberOf(socket)
          return member && member.device !== device ? [{ socket, member }] : []
        })
      })

      /** Takes a device out and tells the others. What it was is forgotten first, so that its end is told once. */
      const end = Effect.fn(function* (socket: Cloudflare.WebSocket, why: number) {
        const member = memberOf(socket)
        socket.serializeAttachment(null)
        yield* socket.close(why, '')
        if (!member) return
        for (const other of yield* others(member.device))
          yield* other.socket.send(Frames.left(member.device))
      })

      return {
        fetch: Effect.gen(function* () {
          const request = yield* HttpServerRequest.HttpServerRequest
          const [, , room = '', device = ''] = new URL(request.url, 'https://relay').pathname.split(
            '/',
          )
          const most = Number(request.headers['x-inkan-most'] ?? 0)
          const now = Date.now()
          const before = yield* state.getWebSockets(device)
          const there = yield* others(device)
          const [upgraded, socket] = yield* Cloudflare.upgrade({ tags: [device] })
          const response = HttpServerResponse.setHeader(
            upgraded,
            'sec-websocket-protocol',
            PROTOCOL,
          )
          if (yield* isOut(device)) {
            yield* socket.close(Frames.Why.shutOut, '')
            return response
          }
          let budget = Frames.BURST * 1000
          const old = before.flatMap(other => memberOf(other) ?? [])[0]
          if (old) {
            // Coming back is no way around the limit.
            budget = refilled(old, now)
            for (const other of before) {
              other.serializeAttachment(null)
              yield* other.close(Frames.Why.replaced, '')
            }
          } else if (most > 0 && there.length >= most) {
            yield* socket.close(Frames.Why.full, '')
            return response
          }
          socket.serializeAttachment({
            device,
            room,
            budget,
            at: now,
            wasTold: false,
          } satisfies Member)
          yield* socket.send(Frames.there(there.map(other => other.member.device)))
          // The others hear it also of one that takes its own place, because what was on its way to it is lost.
          for (const other of there) yield* other.socket.send(Frames.came(device))
          return response
        }),

        webSocketMessage: Effect.fn(function* (
          socket: Cloudflare.WebSocket,
          message: string | ArrayBuffer,
        ) {
          const member = memberOf(socket)
          if (!member) return
          if (typeof message === 'string' || message.byteLength > Frames.MOST_BYTES)
            return yield* end(socket, Frames.Why.badFrame)
          const now = Date.now()
          const budget = refilled(member, now) - 1000
          if (budget < -Frames.GRACE * 1000) return yield* end(socket, Frames.Why.tooFast)
          if (budget < 0 && !member.wasTold) yield* socket.send(Frames.slow(Frames.SLOW_MS))
          socket.serializeAttachment({
            ...member,
            budget,
            at: now,
            wasTold: budget < 0,
          } satisfies Member)

          const said = Frames.read(new Uint8Array(message))
          if (!said) return yield* end(socket, Frames.Why.badFrame)
          if (said.kind === 'send') {
            if (said.to === member.device) return
            for (const to of yield* state.getWebSockets(said.to))
              if (memberOf(to)) yield* to.send(Frames.from(member.device, said.data))
            return
          }
          const key = yield* Effect.promise(() => keyOf(secret, member.room))
          if (!(yield* Effect.promise(() => isProof(key, said.device, said.proof))))
            return yield* end(socket, Frames.Why.badFrame)
          const out = (yield* state.storage.get<ReadonlyArray<string>>(OUT)) ?? []
          if (!out.includes(said.device)) yield* state.storage.put(OUT, [...out, said.device])
          for (const other of yield* state.getWebSockets(said.device))
            yield* end(other, Frames.Why.shutOut)
        }),

        webSocketClose: Effect.fn(function* (socket: Cloudflare.WebSocket) {
          yield* end(socket, 1000)
        }),
        webSocketError: Effect.fn(function* (socket: Cloudflare.WebSocket) {
          yield* end(socket, 1011)
        }),
      }
    })
  }),
) {}
