/** Who is signed in. Clerk signs its tokens, and its public keys are fetched once and kept. */
import { Effect } from 'effect'
import type { HttpServerRequest } from 'effect/http'
import { createRemoteJWKSet, jwtVerify } from 'jose'
import { clerkUrlOf } from './settings.ts'

/** Answers a function that reads the Clerk user's id from a request, or null for anyone who is not signed in here. */
export const makeClerk = Effect.gen(function* () {
  const issuer = yield* clerkUrlOf
  const keys = createRemoteJWKSet(new URL(`${issuer}/.well-known/jwks.json`))
  return (request: HttpServerRequest.HttpServerRequest) => {
    const token = (request.headers['authorization'] ?? '').replace(/^Bearer /, '')
    return Effect.tryPromise(() =>
      jwtVerify(token, keys, { issuer, algorithms: ['RS256'], requiredClaims: ['sub', 'exp'] }),
    ).pipe(
      // `azp` is the page that the token was made for, which has to be one of this relay.
      Effect.map(({ payload }) =>
        URL.parse(String(payload['azp']))?.host === request.headers['host'] && payload.sub
          ? payload.sub
          : null,
      ),
      Effect.orElseSucceed(() => null),
    )
  }
})
