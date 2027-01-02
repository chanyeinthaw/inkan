/**
 * What every relay has to do, whoever wrote it: `node tests/relay.ts` runs it against Cloudflare's own runtime on this
 * computer, and `RELAY_URL` with `RELAY_SECRET` against one that is somewhere else.
 */
/* oxlint-disable no-await-in-loop -- One step comes after another. */
import assert from 'node:assert/strict'
import { createHmac, randomBytes } from 'node:crypto'
import { readFile } from 'node:fs/promises'

const secret = process.env.RELAY_SECRET ?? randomBytes(32).toString('base64url')
const MOST = 3

/** The relay in Cloudflare's runtime, unless one is given. */
async function start() {
  if (process.env.RELAY_URL) return { url: process.env.RELAY_URL, end: async () => {} }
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
            RELAY_MOST_DEVICES: { type: 'text', value: `${MOST}` },
            Room: { type: 'durable-object', worker: 'relay', exportName: 'Room' },
          },
          exports: { Room: { type: 'durable-object', storage: 'sqlite' } },
        },
      },
    ],
  })
  return { url: (await local.ready).origin, end: () => local.dispose() }
}

const mac = (key: string | Buffer, text: string) => createHmac('sha256', key).update(text).digest()
const newId = () => randomBytes(16).toString('hex')
const keyOf = (room: string) => mac(Buffer.from(secret, 'base64url'), `room|${room}`)
const passOf = (room: string, id: string) => mac(keyOf(room), `pass|${id}`).toString('base64url')

const send = (to: string, data: string | Buffer) =>
  Buffer.concat([Buffer.from([1]), Buffer.from(to, 'hex'), Buffer.from(data)])
const shutOut = (room: string, id: string) =>
  Buffer.concat([Buffer.from([2]), Buffer.from(id, 'hex'), mac(keyOf(room), `out|${id}`)])

/** A frame as the words of it. */
function words(frame: Buffer): string {
  const ids = (from: number) =>
    (frame.subarray(from).toString('hex').match(/.{32}/g) ?? []).toSorted().join(' ')
  switch (frame[0]) {
    case 1:
      return `${frame.subarray(1, 17).toString('hex')} says ${frame.subarray(17).toString()}`
    case 2:
      return `there ${ids(1)}`.trim()
    case 3:
      return `came ${ids(1)}`
    case 4:
      return `left ${ids(1)}`
    case 5:
      return `slow ${frame.readUInt32LE(1)}`
    default:
      return `unknown ${frame[0]}`
  }
}

const { url, end } = await start()

/** A device's connection, and what came over it. */
function device(room: string, id: string, pass = passOf(room, id)) {
  const socket = new WebSocket(`${url.replace('http', 'ws')}/v1/${room}/${id}`, ['inkan', pass])
  socket.binaryType = 'arraybuffer'
  const heard: Array<string> = []
  let why = 0
  const closed = new Promise<number>(resolve => {
    socket.addEventListener('close', ({ code }) => resolve((why = code)))
  })
  socket.addEventListener('message', ({ data }) => heard.push(words(Buffer.from(data))))
  socket.addEventListener('error', () => {})
  const next = async (what: string) => {
    for (let tries = 0; tries < 200; tries++) {
      const at = heard.indexOf(what)
      if (at >= 0) return void heard.splice(0, at + 1)
      await new Promise(resolve => setTimeout(resolve, 20))
    }
    assert.fail(`${what} did not come, but ${JSON.stringify(heard)}, closed ${why}`)
  }
  return {
    id,
    socket,
    heard,
    next,
    closed,
    send: (frame: Buffer) => socket.send(new Uint8Array(frame)),
  }
}

const quiet = () => new Promise(resolve => setTimeout(resolve, 250))

const started = Date.now()
const steps: Array<Promise<void>> = []
/** Each has its own rooms, so they all run at once. */
function step(name: string, work: () => Promise<void>) {
  steps.push(run(name, work))
}
async function run(name: string, work: () => Promise<void>) {
  await work()
  console.log(`ok  ${((Date.now() - started) / 1000).toFixed(1).padStart(5)} s  ${name}`)
}

try {
  step('devices of a room hear of each other, and get what is for them', async () => {
    const room = newId()
    const a = device(room, newId())
    await a.next('there')
    const b = device(room, newId())
    await b.next(`there ${a.id}`)
    await a.next(`came ${b.id}`)
    a.send(send(b.id, 'hello'))
    b.send(send(a.id, 'hi'))
    await b.next(`${a.id} says hello`)
    await a.next(`${b.id} says hi`)
    a.send(send(newId(), 'nobody'))
    a.send(send(a.id, 'myself'))
    b.socket.close()
    await a.next(`left ${b.id}`)
    assert.deepEqual(a.heard, [])
  })

  step('another room hears nothing', async () => {
    const [one, other, id] = [newId(), newId(), newId()]
    const a = device(one, newId())
    await a.next('there')
    const b = device(other, id)
    await b.next('there')
    a.send(send(id, 'hello'))
    await quiet()
    assert.deepEqual([a.heard, b.heard], [[], []])
  })

  step('only the right pass opens a room', async () => {
    const [room, id] = [newId(), newId()]
    for (const pass of ['', 'x', passOf(room, newId()), passOf(newId(), id)]) {
      const stranger = device(room, id, pass || 'none')
      assert.notEqual(await stranger.closed, 1000)
      assert.deepEqual(stranger.heard, [])
    }
    for (const path of ['/', '/v1', '/v1/x/y', '/v2/a'])
      assert((await fetch(url + path)).status < 500)
  })

  step('what is large arrives whole, and what is too large ends the connection', async () => {
    const room = newId()
    const a = device(room, newId())
    await a.next('there')
    const b = device(room, newId())
    await b.next(`there ${a.id}`)
    const text = 'x'.repeat(1024 * 1024 - 17)
    a.send(send(b.id, text))
    await b.next(`${a.id} says ${text}`)
    a.send(send(b.id, `${text}x`))
    assert.equal(await a.closed, 4009)
    await b.next(`left ${a.id}`)
  })

  step('a device that comes again takes its own place', async () => {
    const [room, id] = [newId(), newId()]
    const a = device(room, newId())
    await a.next('there')
    const before = device(room, id)
    await a.next(`came ${id}`)
    const after = device(room, id)
    await after.next(`there ${a.id}`)
    assert.equal(await before.closed, 4000)
    await a.next(`came ${id}`)
    await quiet()
    a.send(send(id, 'hello'))
    await after.next(`${a.id} says hello`)
    assert.deepEqual(a.heard, [])
  })

  step('a room has an end to how many are in it', async () => {
    if (process.env.RELAY_URL) return
    const room = newId()
    const all = []
    for (let i = 0; i < MOST; i++) {
      const one = device(room, newId())
      await one.next(
        `there ${all
          .map(other => other.id)
          .toSorted()
          .join(' ')}`.trim(),
      )
      all.push(one)
    }
    assert.equal(await device(room, newId()).closed, 4005)
    all[0]?.socket.close()
    await all[1]?.next(`left ${all[0]?.id}`)
    const late = device(room, newId())
    await all[1]?.next(`came ${late.id}`)
  })

  step('a device that is shut out stays out', async () => {
    const [room, id] = [newId(), newId()]
    const a = device(room, newId())
    await a.next('there')
    const b = device(room, id)
    await a.next(`came ${id}`)
    const wrong = shutOut(newId(), a.id)
    b.send(wrong)
    assert.equal(await b.closed, 4009)
    await a.next(`left ${id}`)
    const again = device(room, id)
    await a.next(`came ${id}`)
    a.send(shutOut(room, id))
    await a.next(`left ${id}`)
    // Node says that a connection is closed only when the runtime ends it, 10 s later, so both wait at once.
    assert.deepEqual(await Promise.all([again.closed, device(room, id).closed]), [4003, 4003])
    await quiet()
    assert.deepEqual(a.heard, [])
  })

  step('one that sends too fast is told to wait, and then ended', async () => {
    const room = newId()
    const a = device(room, newId())
    await a.next('there')
    const b = device(room, newId())
    await b.next(`there ${a.id}`)
    for (let i = 0; i < 520; i++) a.send(send(b.id, `${i}`))
    await a.next('slow 10000')
    await b.next(`${a.id} says 519`)
    for (let i = 0; i < 200; i++) a.send(send(b.id, 'more'))
    assert.equal(await a.closed, 4008)
    await b.next(`left ${a.id}`)
  })
  await Promise.all(steps)
} finally {
  await end()
}
process.exit(0)
