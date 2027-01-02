/** The Mac app on this computer, which connects this browser to the vault. Chrome starts its program for each message. */
import { Effect, Schema } from 'effect'
import { CoreError, Request } from './core/core.ts'

const HOST = 'app.inkan.bridge'

const ask = (message: object) =>
  Effect.tryPromise({
    try: (): Promise<unknown> => chrome.runtime.sendNativeMessage(HOST, message),
    catch: () => new CoreError({ message: 'Open Inkan on this Mac' }),
  })

const decodeLink = Schema.decodeUnknownEffect(Schema.Struct({ link: Schema.String }))

/** A link into the vault of the Mac app. */
export const linkHere = ask({ join: true }).pipe(
  Effect.flatMap(reply => decodeLink(reply)),
  Effect.map(({ link }) => link),
)

const decodeSessions = Schema.decodeUnknownEffect(
  Schema.Struct({ sessions: Schema.Array(Request) }),
)

/** All sessions of the vault, of which a browser itself only gets its own. The core signs what is asked. */
export const manageSessions = (manage: Readonly<{ text: string; sig: string }>) =>
  ask({ manage }).pipe(
    Effect.flatMap(reply => decodeSessions(reply)),
    Effect.map(({ sessions }) => sessions),
  )
