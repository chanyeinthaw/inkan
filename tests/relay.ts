/**
 * What every relay has to do, whoever wrote it: `node tests/relay.ts` runs it against Cloudflare's own runtime on this
 * computer, and `RELAY_URL` with `RELAY_SECRET` against one that is somewhere else.
 */
/* oxlint-disable no-await-in-loop -- One step comes after another. */
import assert from 'node:assert/strict'
import { createHash, generateKeyPairSync, randomBytes, sign } from 'node:crypto'
import { createServer } from 'node:http'
import { keyOf, mac, startRelay } from './miniflare.ts'

/** How many places a room of an account has. */
const MOST = 5

const newId = () => randomBytes(16).toString('hex')
const passOf = (room: string, id: string) => mac(keyOf(room), `pass|${id}`).toString('base64url')

const send = (to: string, data: string | Buffer) =>
  Buffer.concat([Buffer.from([1]), Buffer.from(to, 'hex'), Buffer.from(data)])
const shutOut = (room: string, id: string) =>
  Buffer.concat([Buffer.from([2]), Buffer.from(id, 'hex'), mac(keyOf(room), `out|${id}`)])

const free = (room: string, id: string) =>
  Buffer.concat([Buffer.from([4]), Buffer.from(id, 'hex'), mac(keyOf(room), `free|${id}`)])
/** What an iPhone with this fingerprint says of itself. */
const iphone = (id: string, mark: string) =>
  Buffer.concat([
    Buffer.from([3]),
    Buffer.from(id, 'hex'),
    Buffer.from([2]),
    Buffer.from(mark, 'hex'),
  ])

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
    case 6:
      return `places ${frame.readUInt32LE(1)} of ${frame.readUInt32LE(5)}`
    case 7:
      return `placed ${ids(1)}`
    default:
      return `unknown ${frame[0]}`
  }
}

/** Stands in for Clerk: it has the public key of what signs the tokens here. */
const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 })
const clerk = createServer((_, reply) => {
  const key = { ...publicKey.export({ format: 'jwk' }), kid: 'test', alg: 'RS256' }
  reply.setHeader('content-type', 'application/json').end(JSON.stringify({ keys: [key] }))
})
await new Promise<void>(resolve => clerk.listen(0, '127.0.0.1', resolve))
const address = clerk.address()
assert(address && typeof address === 'object')
const issuer = `http://127.0.0.1:${address.port}`

const { url, end } = await startRelay(issuer)

function tokenOf(user: string, changes: Record<string, unknown> = {}) {
  const now = Math.floor(Date.now() / 1000)
  const claims = { iss: issuer, sub: user, azp: url, iat: now, exp: now + 60, ...changes }
  const text = [{ alg: 'RS256', kid: 'test', typ: 'JWT' }, claims]
    .map(part => Buffer.from(JSON.stringify(part)).toString('base64url'))
    .join('.')
  return `${text}.${sign('sha256', Buffer.from(text), privateKey).toString('base64url')}`
}

/** What the sign-in page asks: the room of a vault and its key. */
async function claim(token: string, vault: string, replaces = false, origin = url) {
  const reply = await fetch(`${url}/claim`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, origin, 'content-type': 'application/json' },
    body: JSON.stringify({ vault: createHash('sha256').update(vault).digest('hex'), replaces }),
  })
  if (!reply.ok) return reply.status
  const got: { room: string; key: string } = await reply.json()
  return got
}

/** What the account's page asks. */
const asks = (token: string, path: string, body: object = {}) =>
  fetch(`${url}${path}`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, origin: url, 'content-type': 'application/json' },
    body: JSON.stringify(body),
  })

async function newRoom(user = newId(), vault = newId()) {
  const got = await claim(tokenOf(user), vault)
  assert(typeof got === 'object')
  return got.room
}

/** A device's connection, and what came over it. */
function device(room: string, id: string, pass = passOf(room, id)) {
  const socket = new WebSocket(`${url.replace('http', 'ws')}/v1/${room}/${id}`, ['inkan', pass])
  socket.binaryType = 'arraybuffer'
  const heard: Array<string> = []
  const places: Array<string> = []
  const placed: Array<string> = []
  let why = 0
  const closed = new Promise<number>(resolve => {
    socket.addEventListener('close', ({ code }) => resolve((why = code)))
  })
  socket.addEventListener('message', ({ data }) => {
    const said = typeof data === 'string' ? data : words(Buffer.from(data))
    if (said.startsWith('places')) places.push(said)
    else if (said.startsWith('placed')) placed.push(said)
    else heard.push(said)
  })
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
    places,
    placed,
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

  step('a browser says ping and hears pong', async () => {
    const a = device(newId(), newId())
    await a.next('there')
    a.socket.send('ping')
    await a.next('pong')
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

  step('a device keeps its place until it is shut out', async () => {
    if (process.env.RELAY_URL) return
    const room = await newRoom()
    const all = []
    for (let i = 0; i < MOST; i++) {
      const one = device(room, newId())
      await one.next(['there', ...all.map(other => other.id).toSorted()].join(' '))
      all.push(one)
    }
    const [first, second] = all
    assert(first && second)
    first.socket.close()
    await second.next(`left ${first.id}`)
    // Away is not gone.
    assert.equal(await device(room, newId()).closed, 4005)
    second.send(shutOut(room, first.id))
    const late = device(room, newId())
    await second.next(`came ${late.id}`)
    await quiet()
    assert.deepEqual(
      second.places,
      [2, 3, 4, 5, 4, 5].map(taken => `places ${taken} of ${MOST}`),
    )
  })

  step('the owner sees who has a place, and frees one', async () => {
    if (process.env.RELAY_URL) return
    const user = newId()
    const room = await newRoom(user)
    const all = async () => {
      const reply = await asks(tokenOf(user), '/places')
      const said: {
        most: number
        in: Array<{ id: string; kind: string; mark: string; seenAt: number; isOnline: boolean }>
      } = await reply.json()
      assert.equal(said.most, MOST)
      return said.in
    }
    assert.deepEqual(await all(), [])
    const [a, b] = [device(room, newId()), device(room, newId())]
    await a.next(`came ${b.id}`).catch(() => b.next(`came ${a.id}`))
    await quiet()
    b.send(iphone(b.id, 'd9d45686'))
    // It says nothing of another one.
    b.send(iphone(a.id, '00000000'))
    await quiet()
    const of = async (id: string) => (await all()).find(one => one.id === id)
    const phone = await of(b.id)
    assert.deepEqual([phone?.kind, phone?.mark, phone?.isOnline], ['iphone', 'd9d45686', true])
    assert.equal((await of(a.id))?.kind, '')
    // One that is there keeps its place.
    a.send(free(room, b.id))
    await asks(tokenOf(user), '/free', { device: b.id })
    await quiet()
    assert.equal((await all()).length, 2)
    b.socket.close()
    await a.next(`left ${b.id}`)
    const before = await of(b.id)
    assert(before && !before.isOnline && Date.now() - before.seenAt < 5000)

    // Another account's page cannot do it, and nobody can without signing in.
    await asks(tokenOf(newId()), '/free', { device: b.id })
    assert.equal((await asks('x', '/free', { device: b.id })).status, 401)
    assert.equal((await asks('x', '/places')).status, 401)
    assert.equal((await asks(tokenOf(user), '/free', { device: 'x' })).status, 400)
    assert.equal((await all()).length, 2)
    assert.equal((await asks(tokenOf(user), '/free', { device: b.id })).status, 204)
    assert.deepEqual(
      (await all()).map(one => one.id),
      [a.id],
    )

    // It may come back, and an approver in the room can do the same.
    const again = device(room, b.id)
    await again.next(`there ${a.id}`)
    again.socket.close()
    await a.next(`left ${b.id}`)
    a.send(free(room, b.id))
    await quiet()
    assert.equal(a.placed.at(-1), `placed ${a.id}`)
    // The proof for one is not the proof for the other.
    a.send(Buffer.concat([Buffer.from([2]), free(room, b.id).subarray(1)]))
    assert.equal(await a.closed, 4009)
  })

  step('an account has one room, for one vault', async () => {
    if (process.env.RELAY_URL) return
    const [user, vault, other] = [newId(), newId(), newId()]
    const first = await claim(tokenOf(user), vault)
    assert(typeof first === 'object')
    assert.equal(first.key, keyOf(first.room).toString('base64url'))
    // The first answer may not have reached the app.
    assert.deepEqual(await claim(tokenOf(user), vault), first)
    assert.notDeepEqual(await claim(tokenOf(newId()), vault), first)

    const a = device(first.room, newId())
    await a.next('there')
    assert.equal(await claim(tokenOf(user), other), 409)
    const second = await claim(tokenOf(user), other, true)
    assert(typeof second === 'object' && second.room !== first.room)
    assert.deepEqual(await Promise.all([a.closed, device(first.room, a.id).closed]), [4001, 4001])
    await device(second.room, a.id).next('there')
    const third = newId()
    const all = await Promise.all([1, 2, 3, 4].map(() => claim(tokenOf(user), third, true)))
    for (const one of all) assert.deepEqual(one, all[0])
  })

  step('only what Clerk signed for this page is an account', async () => {
    if (process.env.RELAY_URL) return
    const user = newId()
    const good = tokenOf(user)
    const forged = `${good.split('.').slice(0, 2).join('.')}.${Buffer.alloc(256).toString('base64url')}`
    const all = ['', 'x', forged]
    all.push(tokenOf(user, { exp: Math.floor(Date.now() / 1000) - 60 }))
    all.push(tokenOf(user, { iss: 'https://clerk.example.com' }))
    all.push(tokenOf(user, { azp: 'https://example.com' }))
    all.push(tokenOf(user, { azp: undefined }))
    for (const token of all) assert.equal(await claim(token, newId()), 401)
    const other = 'https://example.com'
    assert.equal(await claim(tokenOf(user, { azp: other }), newId(), false, other), 401)
  })

  step('a device that is shut out stays out', async () => {
    const [room, id] = [newId(), newId()]
    const a = device(room, newId())
    await a.next('there')
    const b = device(room, id)
    await a.next(`came ${id}`)
    await b.next(`there ${a.id}`)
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
    // Also when it ends by itself and comes back.
    const c = device(room, newId())
    await b.next(`came ${c.id}`)
    for (let i = 0; i < 500; i++) c.send(send(b.id, `${i}`))
    await b.next(`${c.id} says 499`)
    c.socket.close()
    await b.next(`left ${c.id}`)
    const again = device(room, c.id)
    await again.next(`there ${b.id}`)
    for (let i = 0; i < 200; i++) again.send(send(b.id, 'more'))
    assert.equal(await again.closed, 4008)
  })
  await Promise.all(steps)
} finally {
  clerk.close()
  await end()
}
process.exit(0)
