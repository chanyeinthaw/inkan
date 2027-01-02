/** The relay that Inkan runs: the same rooms, and accounts that each have one. */
import * as Cloudflare from '@alchemy.run/cloudflare'
import { Effect, Schema } from 'effect'
import { HttpServerRequest, HttpServerResponse } from 'effect/http'
import Account from './account.ts'
import { makeClerk } from './clerk.ts'
import { makeDoor } from './door.ts'
import { makeConnectPage } from './pages.ts'
import { keyOf } from './passes.ts'
import { secretOf } from './settings.ts'

/** What the page asks for: `vault` is the hash of the vault's id. */
const Claim = Schema.Struct({
  vault: Schema.String.check(Schema.isPattern(/^[0-9a-f]{64}$/)),
  replaces: Schema.Boolean,
})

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
    const connectPage = yield* makeConnectPage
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
    }).pipe(
      Effect.catchTags({
        SchemaError: () => Effect.succeed(HttpServerResponse.empty({ status: 400 })),
        HttpServerError: () => Effect.succeed(HttpServerResponse.empty({ status: 400 })),
      }),
    )

    return {
      fetch: Effect.gen(function* () {
        const request = yield* HttpServerRequest.HttpServerRequest
        const { pathname } = new URL(request.url, 'https://relay')
        if (pathname === '/connect') return connectPage
        if (pathname === '/claim' && request.method === 'POST') return yield* claim
        return yield* door
      }),
    }
  }),
)
