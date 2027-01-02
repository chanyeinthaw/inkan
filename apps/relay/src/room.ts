/**
 * One room: who is there, and what goes to whom. It sleeps between messages, so what it has to remember of a connection
 * is with the connection. Of a vault it stores nothing, and of devices what `Place` has. `packages/relay/src/room.blood` has the same rules.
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
 * A device that has a place. `kind` and `mark`, its fingerprint in hex, are what it said of itself, for the owner to know it
 * by. `seenAt` is when it was there last.
 */
export type Place = Readonly<{
  id: string
  kind: (typeof Frames.KINDS)[number]
  mark: string
  seenAt: number
}>

/**
 * All that a room stores. `in` are those with a place, in a room with a limit: they keep it while they are away, until they
 * are shut out or the owner frees it. `most` is how many places there are, or 0 for any number, as on somebody's own relay. A closed
 * room belongs to nobody anymore.
 */
type Kept = Readonly<{
  in: ReadonlyArray<Place>
  out: ReadonlyArray<string>
  most: number
  isClosed: boolean
}>
const KEPT = 'room'
const NEW: Kept = { in: [], out: [], most: 0, isClosed: false }

const placeOf = (id: string): Place => ({ id, kind: '', mark: '', seenAt: Date.now() })
const idsOf = (places: ReadonlyArray<Place>) => places.map(place => place.id)
/** The places with `change` made to the one of a device. */
const changed = (
  places: ReadonlyArray<Place>,
  device: string,
  change: Partial<Place>,
): ReadonlyArray<Place> =>
  places.map(place => (place.id === device ? Object.assign({}, place, change) : place))
/** The first rooms stored only ids. */
type First = Omit<Kept, 'in'> & Readonly<{ in: ReadonlyArray<string | Place> }>

const refilled = (member: Member, now: number) =>
  Math.min(Frames.BURST * 1000, member.budget + Math.max(now - member.at, 0))

/** Devices ping every 30 s at least. One that did not for this long is gone, as an app that its iPhone put to sleep. */
const SILENT_MS = 75_000

const memberOf = (socket: Cloudflare.WebSocket) => socket.deserializeAttachment<Member>()

export default class Room extends Cloudflare.DurableObject<Room>()(
  'Room',
  Effect.gen(function* () {
    const state = yield* Cloudflare.DurableObjectState
    const secret = yield* Effect.orDie(secretOf)
    return Effect.sync(() => {
      // A browser cannot ping by itself. Cloudflare answers this without waking the room.
      state.raw.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'))

      /** Devices that left since the room woke, for what they have left to send when they come back. */
      const gone = new Map<string, Member>()

      let known: Kept | undefined
      /** Read once each time that the room wakes, and only when somebody comes or is shut out. */
      const kept = Effect.gen(function* () {
        if (known) return known
        const stored = (yield* state.storage.get<First>(KEPT)) ?? NEW
        return (known = {
          ...stored,
          in: stored.in.map(one => (typeof one === 'string' ? placeOf(one) : one)),
        })
      })
      const keep = Effect.fn(function* (change: Partial<Kept>) {
        known = { ...(yield* kept), ...change }
        yield* state.storage.put(KEPT, known)
      })

      /** Tells everyone which places are taken. */
      const tellPlaces = Effect.gen(function* () {
        const { in: inside, most } = yield* kept
        if (most === 0) return
        for (const socket of yield* state.getWebSockets())
          if (memberOf(socket)) {
            yield* socket.send(Frames.places(inside.length, most))
            yield* socket.send(Frames.placed(idsOf(inside)))
          }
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
      const end = Effect.fn(function* (
        socket: Cloudflare.WebSocket,
        why: number,
        seenAt = Date.now(),
      ) {
        const member = memberOf(socket)
        socket.serializeAttachment(null)
        yield* socket.close(why, '')
        if (!member) return
        gone.set(member.device, member)
        for (const other of yield* others(member.device))
          yield* other.socket.send(Frames.left(member.device))
        const { in: inside } = yield* kept
        if (inside.some(place => place.id === member.device))
          yield* keep({ in: changed(inside, member.device, { seenAt }) })
      })

      /**
       * Ends the connections, or those of one device, from which nothing came for too long. Nobody tells a room that
       * sleeps, so it looks when somebody comes or sends something there.
       */
      const sweep = Effect.fn(function* (device?: string) {
        for (const socket of yield* state.getWebSockets(device)) {
          const member = memberOf(socket)
          const pinged = yield* state.getWebSocketAutoResponseTimestamp(socket.ws)
          if (!member) continue
          const heardAt = Math.max(pinged?.getTime() ?? 0, member.at)
          if (Date.now() - heardAt > SILENT_MS) yield* end(socket, Frames.Why.silent, heardAt)
        }
      })

      /** Takes the place of a device that is not there. It may come back while there is one. */
      const free = Effect.fn(function* (device: string) {
        yield* sweep(device)
        const { in: inside } = yield* kept
        const isThere = (yield* state.getWebSockets(device)).some(memberOf)
        if (isThere || !inside.some(place => place.id === device)) return
        yield* keep({ in: inside.filter(place => place.id !== device) })
        yield* tellPlaces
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
        /** For the account's page. */
        places: Effect.fn(function* () {
          yield* sweep()
          const { in: inside, most } = yield* kept
          const there = new Set(
            (yield* state.getWebSockets()).flatMap(s => memberOf(s)?.device ?? []),
          )
          return {
            most,
            in: inside.map(place => Object.assign({ isOnline: there.has(place.id) }, place)),
          }
        }),
        free,

        fetch: Effect.gen(function* () {
          const request = yield* HttpServerRequest.HttpServerRequest
          const [, , room = '', device = ''] = new URL(request.url, 'https://relay').pathname.split(
            '/',
          )
          yield* sweep()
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
          const isNew = most > 0 && !idsOf(inside).includes(device)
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
          if (isNew) yield* keep({ in: [...inside, placeOf(device)] })
          // Coming back is no way around the limit.
          const old = before.flatMap(other => memberOf(other) ?? [])[0] ?? gone.get(device)
          gone.delete(device)
          const budget = old ? refilled(old, now) : Frames.BURST * 1000
          for (const other of before) {
            other.serializeAttachment(null)
            yield* other.close(Frames.Why.replaced, '')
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
          else if (most > 0) {
            yield* socket.send(Frames.places(inside.length, most))
            yield* socket.send(Frames.placed(idsOf(inside)))
          }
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
            yield* sweep(said.to)
            for (const to of yield* state.getWebSockets(said.to))
              if (memberOf(to)) yield* to.send(Frames.from(member.device, said.data))
            return
          }
          if (said.kind === 'about') {
            const { device, is: kind, mark } = said
            const { in: inside } = yield* kept
            const mine = inside.find(place => place.id === device)
            if (device !== member.device || !mine) return
            if (mine.kind === kind && mine.mark === mark) return
            return yield* keep({ in: changed(inside, device, { kind, mark }) })
          }
          const key = yield* Effect.promise(() => keyOf(secret, member.room))
          const what = said.kind === 'free' ? 'free' : 'out'
          if (!(yield* Effect.promise(() => isProof(key, what, said.device, said.proof))))
            return yield* end(socket, Frames.Why.badFrame)
          if (said.kind === 'free') return yield* free(said.device)
          const { in: inside, out } = yield* kept
          if (!out.includes(said.device))
            yield* keep({
              in: inside.filter(place => place.id !== said.device),
              out: [...out, said.device],
            })
          for (const other of yield* state.getWebSockets(said.device))
            yield* end(other, Frames.Why.shutOut)
          if (idsOf(inside).includes(said.device)) yield* tellPlaces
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
