/** The relay that Inkan runs: the same rooms, and accounts that each have one. */
import * as Cloudflare from '@alchemy.run/cloudflare'
import { Effect, Schema } from 'effect'
import { HttpServerRequest, HttpServerResponse } from 'effect/http'
import Account from './account.ts'
import { makeClerk } from './clerk.ts'
import { makeDoor } from './door.ts'
import { makeAccountPages } from './pages.ts'
import { keyOf } from './passes.ts'
import { secretOf } from './settings.ts'

/** What the page asks for: `vault` is the hash of the vault's id. */
const Claim = Schema.Struct({
  vault: Schema.String.check(Schema.isPattern(/^[0-9a-f]{64}$/)),
  replaces: Schema.Boolean,
})

const Free = Schema.Struct({ device: Schema.String.check(Schema.isPattern(/^[0-9a-f]{32}$/)) })

const wrong = () => Effect.succeed(HttpServerResponse.empty({ status: 400 }))

export default Cloudflare.Worker(
  'Inkan',
  {
    main: import.meta.url,
    compatibility: { date: '2026-11-01' },
    domain: 'relay.inkan.satslab.xyz',
    workersDev: false,
  },
  Effect.gen(function* () {
    const accounts = yield* Account
    const door = yield* makeDoor
    const userOf = yield* makeClerk
    const pages = yield* makeAccountPages
    const secret = yield* secretOf

    const claim = Effect.gen(function* () {
      const request = yield* HttpServerRequest.HttpServerRequest
      const user = yield* userOf(request)
      if (user === null) return HttpServerResponse.empty({ status: 401 })
      const { vault, replaces } = yield* HttpServerRequest.schemaBodyJson(Claim)
      const room = yield* accounts.getByName(user).claim(vault, replaces)
      if (room === null) return HttpServerResponse.empty({ status: 409 })
      const key = yield* Effect.promise(() => keyOf(secret, room))
      return HttpServerResponse.jsonUnsafe(
        { room, key: key.toBase64({ alphabet: 'base64url', omitPadding: true }) },
        { headers: { 'cache-control': 'no-store' } },
      )
    })

    /** What the account's page asks: who has a place, or to free the one of a device. */
    const places = Effect.gen(function* () {
      const user = yield* userOf(yield* HttpServerRequest.HttpServerRequest)
      if (user === null) return HttpServerResponse.empty({ status: 401 })
      const all = yield* accounts.getByName(user).places()
      return HttpServerResponse.jsonUnsafe(all, { headers: { 'cache-control': 'no-store' } })
    })
    const free = Effect.gen(function* () {
      const user = yield* userOf(yield* HttpServerRequest.HttpServerRequest)
      if (user === null) return HttpServerResponse.empty({ status: 401 })
      const { device } = yield* HttpServerRequest.schemaBodyJson(Free)
      yield* accounts.getByName(user).free(device)
      return HttpServerResponse.empty({ status: 204 })
    })

    const isWrong = { SchemaError: wrong, HttpServerError: wrong }
    const asks: Record<string, typeof places> = {
      '/claim': claim.pipe(Effect.catchTags(isWrong)),
      '/places': places,
      '/free': free.pipe(Effect.catchTags(isWrong)),
    }

    return {
      fetch: Effect.gen(function* () {
        const request = yield* HttpServerRequest.HttpServerRequest
        const { pathname } = new URL(request.url, 'https://relay')
        if (pathname === '/connect') return pages.connect
        if (pathname === '/account') return pages.account
        const asked = request.method === 'POST' ? asks[pathname] : undefined
        if (asked) return yield* asked
        return yield* door
      }),
    }
  }),
)
