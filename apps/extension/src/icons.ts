/** The icons of websites that Chrome has from visits, so that no site is asked. They stay on disk here. */
import { Clock, Context, Effect, Layer, Schema } from 'effect'
import { iconKey } from './wire.ts'

const WEEK_MS = 7 * 86_400_000
const HOUR_MS = 3_600_000
/** A site that nobody has: Chrome gives its globe for it. */
const NOWHERE = 'inkan.invalid'

/** `icon` is empty when the site has none. */
const Kept = Schema.Struct({ icon: Schema.String, until: Schema.Finite })
const decodeKept = Schema.decodeUnknownOption(Schema.Record(Schema.String, Kept))

export const dataUrl = (content: Blob) =>
  new Promise<string>((resolve, reject) => {
    const reader = new FileReader()
    reader.addEventListener('load', () => resolve(String(reader.result)))
    reader.addEventListener('error', () => reject(new Error('The file cannot be read')))
    reader.readAsDataURL(content)
  })

const pictureOf = async (site: string) => {
  const url = new URL(chrome.runtime.getURL('/_favicon/'))
  url.searchParams.set('pageUrl', `https://${site}/`)
  url.searchParams.set('size', '64')
  return dataUrl(await (await fetch(url)).blob())
}

export class Icons extends Context.Service<
  Icons,
  {
    /** What is here already. */
    readonly kept: (site: string) => string | undefined
    /** For a browser that is out of the vault. */
    readonly clear: Effect.Effect<void>
    /** Looks for those that are not. */
    readonly find: (sites: ReadonlyArray<string>) => Effect.Effect<void>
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

      const look = Effect.fn('Icons.look')(function* (site: string, globe: string) {
        const found = yield* Effect.tryPromise(() => pictureOf(site))
        const icon = found === globe ? '' : found
        const now = yield* Clock.currentTimeMillis
        const kept = { icon, until: now + (icon === '' ? HOUR_MS : WEEK_MS) }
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
        find: sites =>
          Effect.gen(function* () {
            const now = yield* Clock.currentTimeMillis
            const missing = new Set(sites.filter(site => (icons.get(site)?.until ?? 0) < now))
            if (missing.size === 0) return
            const globe = yield* Effect.tryPromise(() => pictureOf(NOWHERE))
            yield* Effect.forEach(missing, site => look(site, globe), { discard: true })
          }).pipe(Effect.ignore),
      })
    }),
  )
}
