/**
 * Builds the relay into one file, `dist/relay.js`. Alchemy builds the same when it deploys. This one goes with a release,
 * so that the apps can put it on somebody's own Cloudflare account.
 */
import { mkdir, writeFile } from 'node:fs/promises'
import { WorkerBundle } from '@alchemy.run/cloudflare/Workers/Sources/Rolldown'
import { NodeServices } from '@effect/platform-node'
import { Context, Effect } from 'effect'

const here = import.meta.dirname

const files = await Effect.runPromise(
  Effect.gen(function* () {
    const bundler = yield* WorkerBundle
    const built = yield* bundler.build({
      id: 'Relay',
      main: `${here}/src/worker.ts`,
      compatibility: { date: '2026-11-01', flags: ['nodejs_compat'] },
      // Of the room the bundler takes only its name and kind.
      entry: {
        kind: 'effect',
        exports: {
          Room: {
            kind: 'durableObject',
            constructor: Effect.die('not run here'),
            services: Context.empty(),
          },
        },
      },
      stack: { name: 'inkan-relay', stage: 'own' },
      extraOptions: { output: { codeSplitting: false } },
    })
    return built.files
  }).pipe(Effect.provide(NodeServices.layer), Effect.scoped),
)
const code = files.filter(file => !file.path.endsWith('.map'))
if (code.length !== 1 || !code[0])
  throw new Error(`Expected one file, not ${code.map(file => file.path).join(', ')}`)
await mkdir(`${here}/dist`, { recursive: true })
await writeFile(`${here}/dist/relay.js`, code[0].content)
console.log(`dist/relay.js, ${Math.round(code[0].content.length / 1024)} KB`)
