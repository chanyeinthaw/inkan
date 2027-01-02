/**
 * One room: who is there, and what goes to whom. It sleeps between messages, so what it has to remember of a connection
 * is with the connection. Of a vault it stores nothing, and of devices only their random ids. `packages/relay/src/room.blood` has the same rules.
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

/**
 * All that a room stores. `in` are the devices that have a place, in a room with a limit: they keep it while they are away,
 * until they are shut out. `most` is how many places there are, or 0 for any number, as on somebody's own relay. A closed
 * room belongs to nobody anymore.
 */
type Kept = Readonly<{
  in: ReadonlyArray<string>
  out: ReadonlyArray<string>
  most: number
  isClosed: boolean
}>
const KEPT = 'room'
const NEW: Kept = { in: [], out: [], most: 0, isClosed: false }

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

      let known: Kept | undefined
      /** Read once each time that the room wakes, and only when somebody comes or is shut out. */
      const kept = Effect.gen(function* () {
        return (known ??= (yield* state.storage.get<Kept>(KEPT)) ?? NEW)
      })
      const keep = Effect.fn(function* (change: Partial<Kept>) {
        known = { ...(yield* kept), ...change }
        yield* state.storage.put(KEPT, known)
      })

      /** Tells everyone how many places are taken. */
      const tellPlaces = Effect.gen(function* () {
        const { in: inside, most } = yield* kept
        if (most === 0) return
        for (const socket of yield* state.getWebSockets())
          if (memberOf(socket)) yield* socket.send(Frames.places(inside.length, most))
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
        /** Gives the room to an account, with so many places. */
        open: Effect.fn(function* (most: number) {
          yield* keep({ most })
          yield* tellPlaces
        }),
        close: Effect.fn(function* () {
          yield* keep({ isClosed: true })
          for (const socket of yield* state.getWebSockets()) yield* end(socket, Frames.Why.badPass)
        }),

        fetch: Effect.gen(function* () {
          const request = yield* HttpServerRequest.HttpServerRequest
          const [, , room = '', device = ''] = new URL(request.url, 'https://relay').pathname.split(
            '/',
          )
          const { in: inside, out, most, isClosed } = yield* kept
          const now = Date.now()
          const before = yield* state.getWebSockets(device)
          const there = yield* others(device)
          const [upgraded, socket] = yield* Cloudflare.upgrade({ tags: [device] })
          const response = HttpServerResponse.setHeader(
            upgraded,
            'sec-websocket-protocol',
            PROTOCOL,
          )
          const isNew = most > 0 && !inside.includes(device)
          const refused = isClosed
            ? Frames.Why.badPass
            : out.includes(device)
              ? Frames.Why.shutOut
              : isNew && inside.length >= most
                ? Frames.Why.full
                : null
          if (refused !== null) {
            yield* socket.close(refused, '')
            return response
          }
          if (isNew) yield* keep({ in: [...inside, device] })
          let budget = Frames.BURST * 1000
          const old = before.flatMap(other => memberOf(other) ?? [])[0]
          if (old) {
            // Coming back is no way around the limit.
            budget = refilled(old, now)
            for (const other of before) {
              other.serializeAttachment(null)
              yield* other.close(Frames.Why.replaced, '')
            }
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
          if (isNew) yield* tellPlaces
          else if (most > 0) yield* socket.send(Frames.places(inside.length, most))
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
          const { in: inside, out } = yield* kept
          if (!out.includes(said.device))
            yield* keep({
              in: inside.filter(device => device !== said.device),
              out: [...out, said.device],
            })
          for (const other of yield* state.getWebSockets(said.device))
            yield* end(other, Frames.Why.shutOut)
          if (inside.includes(said.device)) yield* tellPlaces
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
