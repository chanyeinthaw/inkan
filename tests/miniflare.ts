/** The relay that Cloudflare gets, in Cloudflare's own runtime on this computer. */
import { createHmac, randomBytes } from 'node:crypto'
import { readFile } from 'node:fs/promises'

export const secret = process.env.RELAY_SECRET ?? randomBytes(32).toString('base64url')

/** Somebody's own relay, or the one of Inkan, whose accounts are signed in by `clerk`. */
export async function startRelay(clerk?: string) {
  const program = clerk ? 'inkan.js' : 'relay.js'
  const objects = clerk ? ['Room', 'Account'] : ['Room']
  const { Miniflare } = await import('../apps/relay/node_modules/miniflare/dist/src/index.js')
  const local = new Miniflare({
    workers: [
      {
        config: {
          name: 'relay',
          compatibilityDate: '2026-11-01',
          compatibilityFlags: ['nodejs_compat'],
          manifest: {
            mainModule: program,
            modulesRoot: `${import.meta.dirname}/../apps/relay/dist`,
            modules: {
              [program]: {
                type: 'esm',
                contents: await readFile(
                  `${import.meta.dirname}/../apps/relay/dist/${program}`,
                  'utf8',
                ),
              },
            },
          },
          env: {
            RELAY_SECRET: { type: 'text', value: secret },
            CLERK_URL: { type: 'text', value: clerk ?? '' },
            CLERK_PUBLISHABLE_KEY: { type: 'text', value: 'pk_test_none' },
            ...Object.fromEntries(
              objects.map(name => [
                name,
                { type: 'durable-object', worker: 'relay', exportName: name },
              ]),
            ),
          },
          exports: Object.fromEntries(
            objects.map(name => [name, { type: 'durable-object', storage: 'sqlite' }]),
          ),
        },
      },
    ],
  })
  return { url: (await local.ready).origin, end: () => local.dispose() }
}

export const mac = (key: string | Buffer, text: string) =>
  createHmac('sha256', key).update(text).digest()
/** What makes the passes of a room, which only its vault's approvers have. */
export const keyOf = (room: string) => mac(Buffer.from(secret, 'base64url'), `room|${room}`)
