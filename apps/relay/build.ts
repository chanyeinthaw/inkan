/**
 * Builds the relays, each into one file. Alchemy builds the same when it deploys. `dist/relay.js` goes with a release, so that
 * the apps can put it on somebody's own Cloudflare account, and `dist/inkan.js` is for `tests/relay.ts`.
 */
import { mkdir, writeFile } from 'node:fs/promises'
import { WorkerBundle } from '@alchemy.run/cloudflare/Workers/Sources/Rolldown'
import { NodeServices } from '@effect/platform-node'
import { Context, Effect } from 'effect'

const here = import.meta.dirname
// Of an object the bundler takes only its name and kind.
const object = {
  kind: 'durableObject',
  constructor: Effect.die('not run here'),
  services: Context.empty(),
} as const

const build = Effect.fn(function* (
  id: string,
  main: string,
  exports: Record<string, typeof object>,
  to: string,
) {
  const bundler = yield* WorkerBundle
  const { files } = yield* bundler.build({
    id,
    main: `${here}/src/${main}`,
    compatibility: { date: '2026-11-01', flags: ['nodejs_compat'] },
    entry: { kind: 'effect', exports },
    stack: { name: 'inkan-relay', stage: 'own' },
    extraOptions: { output: { codeSplitting: false } },
  })
  const code = files.filter(file => !file.path.endsWith('.map'))
  if (code.length !== 1 || !code[0])
    return yield* Effect.die(`Expected one file, not ${code.map(file => file.path).join(', ')}`)
  const { content } = code[0]
  yield* Effect.promise(() => writeFile(`${here}/dist/${to}`, content))
  console.log(`dist/${to}, ${Math.round(content.length / 1024)} KB`)
})

await mkdir(`${here}/dist`, { recursive: true })
await Effect.runPromise(
  Effect.all([
    build('Relay', 'worker.ts', { Room: object }, 'relay.js'),
    build('Inkan', 'inkan.ts', { Room: object, Account: object }, 'inkan.js'),
  ]).pipe(Effect.provide(NodeServices.layer), Effect.scoped),
)
