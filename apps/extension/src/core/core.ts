/** The calls of docs/core.md, typed. */
import { Context, Effect, Layer, Option, Queue, Schema, Semaphore, Stream } from 'effect'
import { log } from './log.ts'
import { poke } from './lines.ts'
import { type Input, makeRun, onNews } from './module.ts'

/** `message` is for people. */
export class CoreError extends Schema.TaggedError<CoreError>()('CoreError', {
  message: Schema.String,
}) {}

/** `kind` is for a field of one's own: `text`, `hidden` or `boolean`. */
export const Value = Schema.Struct({
  name: Schema.String,
  value: Schema.String,
  kind: Schema.optional(Schema.String),
})
export type Value = typeof Value.Type

export const Entry = Schema.Struct({
  id: Schema.String,
  kind: Schema.String,
  title: Schema.String,
  /** The path that commands use. */
  key: Schema.String,
  username: Schema.String,
  hint: Schema.String,
  urls: Schema.Array(Schema.String),
  tags: Schema.Array(Schema.String),
  agents: Schema.String,
  collections: Schema.Array(
    Schema.Struct({ name: Schema.String, devices: Schema.Array(Schema.String) }),
  ),
  changed_at: Schema.Finite,
  files: Schema.Array(
    Schema.Struct({ id: Schema.String, name: Schema.String, size: Schema.Finite }),
  ),
  /** Who added it, while the owner has not changed it: it may imitate another login. */
  added_by: Schema.optional(Schema.String),
  is_trashed: Schema.Boolean,
  /** Whether only this browser has its latest changes. */
  is_unsent: Schema.Boolean,
  fields: Schema.Array(
    Schema.Struct({
      name: Schema.String,
      open: Schema.optional(Schema.String),
      is_sealed: Schema.Boolean,
    }),
  ),
})
export type Entry = typeof Entry.Type

export const Past = Schema.Struct({ id: Schema.String, at: Schema.Finite })
export type Past = typeof Past.Type

export const Device = Schema.Struct({
  id: Schema.String,
  name: Schema.String,
  kind: Schema.Literals(['mac', 'iphone', 'cli', 'extension']),
  fingerprint: Schema.String,
  is_approver: Schema.Boolean,
  is_this: Schema.Boolean,
  /** The device on the same computer that connects it. */
  through: Schema.optional(Schema.String),
})
export type Device = typeof Device.Type

/** Something that was asked of the owner, by this browser or, if it may approve, by any device. */
export const Request = Schema.Struct({
  id: Schema.String,
  device: Schema.String,
  at: Schema.Finite,
  command: Schema.String,
  want: Schema.Literals(['read', 'write', 'act', 'vault', 'session', 'expand']),
  titles: Schema.Array(Schema.String),
  state: Schema.Literals(['waiting', 'approved', 'denied', 'revoked', 'expired']),
  until: Schema.optional(Schema.Finite),
  answered_at: Schema.optional(Schema.Finite),
})
export type Request = typeof Request.Type

/** How much of the vault is here. */
export const Progress = Schema.Struct({ done: Schema.Finite, total: Schema.Finite })
export type Progress = typeof Progress.Type

export const Status = Schema.Struct({
  stage: Schema.Literals(['new', 'joining', 'ready', 'removed']),
  name: Schema.optional(Schema.String),
  /** The relay of the vault. */
  relay: Schema.optional(Schema.String),
  /** Whether the vault holds something that only a newer version can read. */
  has_newer: Schema.Boolean,
})
export type Status = typeof Status.Type

/** What the engine tells. `items` and `letters` change whenever the vault did, or requests and answers. */
const News = Schema.Struct({
  items: Schema.Finite,
  letters: Schema.Finite,
  standing: Schema.Struct({
    /** The relay, or this computer's address when another app here connects this browser. */
    url: Schema.String,
    is_connected: Schema.Boolean,
    /** The devices that are there now. */
    there: Schema.Array(Schema.String),
  }),
})
export type News = typeof News.Type
const decodeNews = Schema.decodeUnknownOption(Schema.fromJsonString(News))

const Nothing = Schema.Struct({})
const Asked = Schema.Struct({ request: Schema.String })
const state = Schema.Literals(['waiting', 'approved', 'denied', 'revoked', 'expired'])

const Answered = Schema.Struct({
  state,
  values: Schema.optional(Schema.Array(Value)),
})
export type Answered = typeof Answered.Type

const replies = {
  status: Status,
  forget: Nothing,
  'join.start': Schema.Struct({ fingerprint: Schema.String }),
  'join.poll': Schema.Struct({
    is_done: Schema.Boolean,
    /** Once an approver let this browser in, until it has all of the vault. */
    progress: Schema.optional(Progress),
  }),
  entries: Schema.Struct({ entries: Schema.Array(Entry) }),
  devices: Schema.Struct({ devices: Schema.Array(Device) }),
  'session.manage': Schema.Struct({ text: Schema.String, sig: Schema.String }),
  requests: Schema.Struct({
    waiting: Schema.Array(Request),
    sessions: Schema.Array(Request),
    past: Schema.Array(Request),
  }),
  'entry.save': Schema.Struct({ id: Schema.String }),
  'passkey.allowed': Schema.Struct({ is_allowed: Schema.Boolean }),
  'passkey.make': Schema.Struct({
    entry: Schema.String,
    id: Schema.String,
    auth_data: Schema.String,
    attestation: Schema.String,
    public_key: Schema.String,
  }),
  'passkey.use': Schema.Struct({
    auth_data: Schema.String,
    signature: Schema.String,
    handle: Schema.String,
  }),
  'entry.read': Schema.Struct({ values: Schema.Array(Value) }),
  match: Schema.Struct({ entries: Schema.Array(Schema.String) }),
  generate: Schema.Struct({ password: Schema.String }),
  passphrase: Schema.Struct({ password: Schema.String }),
  'generator.keep': Nothing,
  'generator.history': Schema.Struct({ items: Schema.Array(Past) }),
  'generator.reveal': Schema.Struct({ password: Schema.String }),
  'generator.clear': Nothing,
  'otp.code': Schema.Struct({ code: Schema.String, seconds_left: Schema.Finite }),
  ask: Asked,
  'ask.write': Asked,
  'ask.vault': Asked,
  'ask.poll': Answered,
  'ask.vault.poll': Schema.Struct({ state, keys: Schema.optional(Schema.String) }),
  'pin.lock': Schema.Struct({ locked: Schema.String }),
  'pin.open': Schema.Struct({ is_right: Schema.Boolean, keys: Schema.optional(Schema.String) }),
} as const

type Replies = typeof replies

/** Half a minute. */
const DOWNLOAD_TRIES = 60

export class Core extends Context.Service<
  Core,
  {
    readonly call: <Name extends keyof Replies>(
      name: Name,
      input?: Input,
    ) => Effect.Effect<Replies[Name]['Type'], CoreError>
    /** The content of a file, whose key is the value of its field. It goes on beside all calls. */
    readonly download: (
      file: Readonly<{ id: string; file: string; key: string }>,
    ) => Effect.Effect<Uint8Array<ArrayBuffer>, CoreError>
    /** Keeps the vault alike with the other devices while it runs, beside all calls. Each news says how things are now. */
    readonly follow: Stream.Stream<News>
  }
>()('@inkan/extension/core/core') {
  static readonly layer = Layer.effect(
    this,
    Effect.gen(function* () {
      /** A module does one call at a time. */
      const turn = yield* Semaphore.make(1)
      const run = makeRun()
      const call = <Name extends keyof Replies>(name: Name, input: Input = {}) =>
        Effect.tryPromise({
          try: () => run(name, input),
          catch: () => new CoreError({ message: 'Something went wrong. Try again' }),
        }).pipe(
          // The engine looks at once at what was written.
          Effect.tap(() => Effect.sync(poke)),
          turn.withPermit,
          Effect.flatMap(reply =>
            reply.isRefused
              ? Effect.sync(() => log('WARN', `${name} failed: ${reply.text}`)).pipe(
                  Effect.andThen(new CoreError({ message: reply.text })),
                )
              : Schema.decodeEffect(Schema.fromJsonString(replies[name]))(reply.text).pipe(
                  Effect.mapError(() => new CoreError({ message: 'The core has another version' })),
                ),
          ),
        )

      const follow = Stream.unwrap(
        Effect.gen(function* () {
          const news = yield* Queue.sliding<News>(1)
          onNews(text => {
            for (const now of Option.toArray(decodeNews(text))) Queue.offerUnsafe(news, now)
          })
          // It only ends when something broke.
          const engine = Effect.tryPromise(() => makeRun()('follow', {})).pipe(
            Effect.match({
              onSuccess: ({ text }) => log('WARN', `The engine ended: ${text}`),
              onFailure: ({ cause }) => log('WARN', `The engine ended: ${String(cause)}`),
            }),
            Effect.andThen(Effect.sleep('5 seconds')),
            Effect.forever,
          )
          yield* Effect.forkScoped(engine)
          return Stream.fromQueue(news)
        }),
      )

      const download = Effect.fn('Core.download')(function* (
        file: Readonly<{ id: string; file: string; key: string }>,
      ) {
        // A module of its own, whose memory goes with it.
        const fetchFile = makeRun()
        for (let tries = 0; tries < DOWNLOAD_TRIES; tries++) {
          if (tries > 0) yield* Effect.sleep('500 millis')
          const reply = yield* Effect.tryPromise({
            try: () => fetchFile('file.download', file),
            catch: () => new CoreError({ message: 'Something went wrong. Try again' }),
          })
          if (reply.isRefused) return yield* new CoreError({ message: reply.text })
          if (reply.file !== undefined) return reply.file
          // It is on its way from another device.
          yield* Effect.sync(poke)
        }
        return yield* new CoreError({ message: 'No device online has this file' })
      })
      return Core.of({ call, download, follow })
    }),
  )
}
