/** What the background remembers beside the vault. Chrome ends it whenever it is idle. */
import { Context, Effect, Layer, Option, Schema } from 'effect'
import { Value } from './core/core.ts'
import { AskingState } from './wire.ts'

/** The exact document that asked, so that nothing is filled after it went elsewhere. */
const Target = Schema.Struct({
  tab: Schema.Finite,
  document: Schema.String,
  password: Schema.Boolean,
  code: Schema.Boolean,
  /** Which of the login's own fields the page has. */
  own: Schema.Array(Schema.String),
})
export type Target = typeof Target.Type

/** Values that an approval lets this browser use. */
const Grant = Schema.Struct({
  entry: Schema.String,
  request: Schema.String,
  values: Schema.Array(Value),
  /** Milliseconds since 1970. */
  until: Schema.Finite,
  /** Approved for once: gone after its first use. */
  isOnce: Schema.Boolean,
})
export type Grant = typeof Grant.Type

const Asking = Schema.Struct({
  want: Schema.Literals(['read', 'write', 'vault']),
  entry: Schema.String,
  /** The fields that a `read` is for. */
  names: Schema.Array(Schema.String),
  title: Schema.String,
  hours: Schema.Finite,
  request: Schema.String,
  state: AskingState,
  target: Schema.NullOr(Target),
  /** The PIN that will protect the vault's secret. */
  pin: Schema.String,
})
export type Asking = typeof Asking.Type

/** A login that someone typed into a page, which may be saved. */
const Offer = Schema.Struct({
  tab: Schema.Finite,
  origin: Schema.String,
  username: Schema.String,
  password: Schema.String,
  /** The login it would change, or empty for a new one. */
  entry: Schema.String,
})
export type Offer = typeof Offer.Type

/** Only in memory, and only for the extension's own pages: gone when the browser ends. */
const Session = Schema.Struct({
  /** The vault's secret, while a PIN is set and was entered. */
  keys: Schema.NullOr(Schema.String),
  grants: Schema.Array(Grant),
  asking: Schema.NullOr(Asking),
  offers: Schema.Array(Offer),
  joining: Schema.NullOr(Schema.Struct({ link: Schema.String, fingerprint: Schema.String })),
})
export type Session = typeof Session.Type

export const EMPTY: Session = { keys: null, grants: [], asking: null, offers: [], joining: null }

/** On disk: the vault's secret, encrypted under the PIN, and how many wrong PINs there were. */
const Pin = Schema.Struct({ locked: Schema.String, tries: Schema.Finite })
export type Pin = typeof Pin.Type

const decodeSession = Schema.decodeUnknownOption(Session)
const decodePin = Schema.decodeUnknownOption(Pin)

export class Store extends Context.Service<
  Store,
  {
    readonly session: Effect.Effect<Session>
    readonly setSession: (session: Session) => Effect.Effect<void>
    readonly pin: Effect.Effect<Option.Option<Pin>>
    readonly setPin: (pin: Pin | null) => Effect.Effect<void>
  }
>()('@inkan/extension/store') {
  static readonly layer = Layer.succeed(this, {
    session: Effect.promise(() => chrome.storage.session.get('session')).pipe(
      Effect.map(({ session }) => Option.getOrElse(decodeSession(session), () => EMPTY)),
    ),
    setSession: session => Effect.promise(() => chrome.storage.session.set({ session })),
    pin: Effect.promise(() => chrome.storage.local.get('pin')).pipe(
      Effect.map(({ pin }) => decodePin(pin)),
    ),
    setPin: pin =>
      Effect.promise(() =>
        pin === null ? chrome.storage.local.remove('pin') : chrome.storage.local.set({ pin }),
      ),
  })
}
