/** The icons of websites. The vault's server finds them, so that no site learns who asks, and they stay on disk here. */
import { Clock, Context, Effect, Layer, Schema } from 'effect'
import { note } from './core/database.ts'
import { iconKey } from './wire.ts'

const WEEK_MS = 7 * 86_400_000
const DAY_MS = 86_400_000

/** `icon` is empty when the site has none. */
const Kept = Schema.Struct({ icon: Schema.String, until: Schema.Finite })
const decodeKept = Schema.decodeUnknownOption(Schema.Record(Schema.String, Kept))
const encodeAsk = Schema.encodeEffect(Schema.fromJsonString(Schema.Struct({ site: Schema.String })))
const decodeFound = Schema.decodeUnknownEffect(Schema.Struct({ png: Schema.String }))

export class Icons extends Context.Service<
  Icons,
  {
    /** What is here already. */
    readonly kept: (site: string) => string | undefined
    /** For a browser that is out of the vault. */
    readonly clear: Effect.Effect<void>
    /** Finds those that are not, a few at a time. */
    readonly find: (server: string, sites: ReadonlyArray<string>) => Effect.Effect<void>
  }
>()('@inkan/extension/icons') {
  static readonly layer = Layer.effect(
    this,
    Effect.gen(function* () {
      const all = yield* Effect.promise(() => chrome.storage.local.get(null))
      const icons = new Map<string, typeof Kept.Type>()
      for (const [key, value] of Object.entries(all)) {
        const kept = decodeKept({ [key]: value })
        if (key.startsWith(iconKey('')) && kept._tag === 'Some') {
          const [icon] = Object.values(kept.value)
          if (icon !== undefined) icons.set(key.slice(iconKey('').length), icon)
        }
      }

      /** Asks beside the core, which does one thing at a time and must not wait for a slow site. */
      const ask = Effect.fn('Icons.ask')(function* (server: string, site: string) {
        const token = yield* Effect.tryPromise(() => note('token'))
        // A sync leaves one.
        if (token === undefined) return
        const body = yield* encodeAsk({ site })
        const reply = yield* Effect.tryPromise(signal =>
          fetch(`${server}/api/icon`, {
            method: 'POST',
            headers: { authorization: `Bearer ${token.slice(token.indexOf(' ') + 1)}` },
            body,
            signal,
          }),
        )
        // Only that there is none is worth remembering.
        if (!reply.ok && reply.status !== 404) return
        const icon = reply.ok
          ? `data:image/png;base64,${(yield* decodeFound(yield* Effect.tryPromise(() => reply.json()))).png}`
          : ''
        const now = yield* Clock.currentTimeMillis
        const kept = { icon, until: now + (icon === '' ? DAY_MS : WEEK_MS) }
        icons.set(site, kept)
        yield* Effect.tryPromise(() => chrome.storage.local.set({ [iconKey(site)]: kept }))
      })

      return Icons.of({
        kept: site => icons.get(site)?.icon || undefined,
        clear: Effect.suspend(() => {
          const keys = [...icons.keys()].map(iconKey)
          icons.clear()
          return Effect.promise(() => chrome.storage.local.remove(keys))
        }),
        find: (server, sites) =>
          Effect.gen(function* () {
            const now = yield* Clock.currentTimeMillis
            const missing = new Set(sites.filter(site => (icons.get(site)?.until ?? 0) < now))
            yield* Effect.forEach(
              missing,
              site => ask(server, site).pipe(Effect.timeout('20 seconds'), Effect.ignore),
              { concurrency: 3, discard: true },
            )
          }),
      })
    }),
  )
}
