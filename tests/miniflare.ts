/** The relay that Cloudflare gets, in Cloudflare's own runtime on this computer. */
import { createHmac, randomBytes } from 'node:crypto'
import { readFile } from 'node:fs/promises'

export const secret = process.env.RELAY_SECRET ?? randomBytes(32).toString('base64url')

/** How many devices a room takes, or 0 for any number. */
export async function startRelay(most: number) {
  const { Miniflare } = await import('../apps/relay/node_modules/miniflare/dist/src/index.js')
  const local = new Miniflare({
    workers: [
      {
        config: {
          name: 'relay',
          compatibilityDate: '2026-11-01',
          compatibilityFlags: ['nodejs_compat'],
          manifest: {
            mainModule: 'relay.js',
            modulesRoot: `${import.meta.dirname}/../apps/relay/dist`,
            modules: {
              'relay.js': {
                type: 'esm',
                contents: await readFile(
                  `${import.meta.dirname}/../apps/relay/dist/relay.js`,
                  'utf8',
                ),
              },
            },
          },
          env: {
            RELAY_SECRET: { type: 'text', value: secret },
            RELAY_MOST_DEVICES: { type: 'text', value: `${most}` },
            Room: { type: 'durable-object', worker: 'relay', exportName: 'Room' },
          },
          exports: { Room: { type: 'durable-object', storage: 'sqlite' } },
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
