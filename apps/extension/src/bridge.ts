/** The Mac app on this computer, which approves with Touch ID. Chrome starts its program for each message. */
import { Effect, Schema } from 'effect'
import { Request } from './core/core.ts'

const HOST = 'app.inkan.bridge'

/** As the app and the core know it. What is in it is checked by the core. */
const Signed = Schema.Struct({ text: Schema.String, sig: Schema.String })

const decodeRequest = Schema.decodeUnknownEffect(
  Schema.fromJsonString(Schema.Struct({ signed: Signed })),
)
const decodeReply = Schema.decodeUnknownEffect(Schema.Struct({ answer: Signed }))

/** The signed answer to a request. Fails without the app, and when its owner says no. */
export const approveHere = Effect.fn('approveHere')(function* (request: string) {
  // The request also has the secret that opens its answer, which stays here.
  const { signed } = yield* decodeRequest(request)
  const reply: unknown = yield* Effect.tryPromise(() =>
    chrome.runtime.sendNativeMessage(HOST, { signed }),
  )
  return (yield* decodeReply(reply)).answer
})

const decodeSessions = Schema.decodeUnknownEffect(
  Schema.Struct({ sessions: Schema.Array(Request) }),
)

export const manageSessions = Effect.fn('manageSessions')(function* (manage: typeof Signed.Type) {
  const reply: unknown = yield* Effect.tryPromise(() =>
    chrome.runtime.sendNativeMessage(HOST, { manage }),
  )
  return (yield* decodeSessions(reply)).sessions
})
