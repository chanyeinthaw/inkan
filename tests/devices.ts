/**
 * Real devices in one vault: two computers with the `inkan` program, a Mac and an iPhone with the library that their apps
 * use, and a browser with the extension's WebAssembly. They reach each other through the relay, and the browser through
 * the Mac. `scripts/devices.sh` builds them and runs this.
 */
/* oxlint-disable no-await-in-loop, no-shadow -- One step comes after another, each with names of its own. */
import assert from 'node:assert/strict'
import { execFile, spawn } from 'node:child_process'
import { createHash, createPublicKey, randomBytes, verify } from 'node:crypto'
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import { registerHooks } from 'node:module'
import { createServer } from 'node:net'
import { tmpdir } from 'node:os'
import { createInterface } from 'node:readline'
import { keyOf, startRelay } from './miniflare.ts'

const root = `${import.meta.dirname}/..`
const program = `${root}/apps/cli/bin/inkan`
const home = await mkdtemp(`${tmpdir()}/inkan-devices-`)

/** Runs another program and answers what it printed. */
const tool = (name: string, ...args: ReadonlyArray<string>) =>
  new Promise<string>((done, fail) => {
    execFile(name, args, (error, out) => (error ? fail(error) : done(out.trim())))
  })

// ---- What the calls answer, as far as this looks at it ----

type Value = Readonly<{ name: string; value: string }>
interface Entry {
  readonly id: string
  readonly title: string
  readonly key: string
  readonly username: string
  readonly conflicts: ReadonlyArray<string>
  readonly is_unsent: boolean
  readonly fields: ReadonlyArray<{ name: string; open?: string; is_sealed: boolean }>
  readonly files: ReadonlyArray<{ id: string; name: string }>
}
interface Request {
  readonly id: string
  readonly command: string
  readonly want: string
  readonly titles: ReadonlyArray<string>
  readonly members: ReadonlyArray<string>
  readonly answered_at: number
  readonly told?: { title: string; lines: ReadonlyArray<string>; verb: string; is_grave: boolean }
}
interface Replies {
  'phrase.new': { words: ReadonlyArray<string> }
  'phrase.change': { keys: string }
  status: { stage: string; waiting: ReadonlyArray<string> }
  'vault.create': { keys: string }
  'vault.recover': { keys: string }
  'join.start': { fingerprint: string }
  'join.poll': { is_done: boolean; keys?: string }
  'join.link': { link: string }
  'join.waiting': {
    devices: ReadonlyArray<{ device: string; name: string; fingerprint: string }>
  }
  'join.approve': object
  'relay.use': object
  news: {
    count: number
    now?: {
      standing: {
        url: string
        is_connected: boolean
        there: ReadonlyArray<string>
        moving: object | null
      }
    }
  }
  entries: { entries: ReadonlyArray<Entry> }
  'entry.save': { id: string }
  'entry.read': { values: ReadonlyArray<Value> }
  request: Request
  'request.values': { values: ReadonlyArray<Value & { entry: string }> }
  'entry.history': {
    versions: ReadonlyArray<{ id: string; field: string; is_conflict: boolean }>
  }
  'entry.rollback': object
  'entry.agents': object
  'collection.set': object
  devices: { devices: ReadonlyArray<{ id: string; name: string; through?: string }> }
  'device.remove': object
  requests: { waiting: ReadonlyArray<Request>; sessions: ReadonlyArray<Request> }
  'request.answer': object
  'request.revoke': object
  'session.edit': object
  'session.create': { id: string }
  ask: { request: string }
  'generator.keep': object
  'otp.code': { code: string }
  'ask.poll': { state: string; values?: ReadonlyArray<Value> }
  activity: {
    items: ReadonlyArray<{ entry: string; device: string; how: string; command: string }>
  }
  health: { findings: ReadonlyArray<{ entry: string; kind: string }> }
  'passkey.allowed': { is_allowed: boolean }
  'passkey.make': { entry: string; id: string; auth_data: string; public_key: string }
  'passkey.use': { auth_data: string; signature: string; handle: string }
  'file.add': { file: string }
  'file.open': { path: string }
  'file.remove': object
  'entry.trash': object
  'entry.erase': object
  'backup.save': { entries: number }
  'backup.restore': { count: number }
}
type Call = <N extends keyof Replies>(name: N, input?: object) => Promise<Replies[N]>

// ---- Devices ----

/** An app's core in a process of its own, as on a Mac or iPhone. With a `port` others on its computer go through it. */
async function app(name: string, port?: number, isConnected = true) {
  const dir = `${home}/${name}`
  await mkdir(dir, { recursive: true })
  const child = spawn(`${root}/apps/core/bin/linux/driver`, { stdio: ['pipe', 'pipe', 'inherit'] })
  const waiting = new Map<string, (line: string) => void>()
  createInterface({ input: child.stdout }).on('line', line => {
    const at = line.indexOf('\t')
    waiting.get(line.slice(0, at))?.(line.slice(at + 1))
  })
  let last = 0
  const call: Call = (name, input = {}) =>
    new Promise((resolve, reject) => {
      const number = String(++last)
      waiting.set(number, line =>
        line.startsWith('0')
          ? resolve(JSON.parse(line.slice(1)))
          : reject(new Error(`${line.slice(1)} (${name})`)),
      )
      child.stdin.write(`${number}\t${name}\t${JSON.stringify({ ...input, dir })}\n`)
    })
  if (isConnected) child.stdin.write(`0\tfollow\t${JSON.stringify({ dir, port })}\n`)
  waiting.set('0', line => console.error(`The engine of ${name} ended: ${line}`))
  return { call, end: () => child.kill() }
}

/** The extension's own module, with memory in place of IndexedDB. */
async function browser() {
  registerHooks({
    resolve: (name, context, next) =>
      name.endsWith('/database.ts')
        ? { url: `file://${import.meta.dirname}/memory.ts`, shortCircuit: true }
        : next(name, context),
  })
  const module = await readFile(`${root}/apps/core/bin/wasm/inkan_core.wasm`)
  globalThis.fetch = async () =>
    new Response(module, { headers: { 'content-type': 'application/wasm' } })
  // Its log is kept there.
  Object.assign(globalThis, {
    chrome: { storage: { session: { get: async () => ({}), set: async () => {} } } },
  })
  const { makeRun } = await import('../apps/extension/src/core/module.ts')
  const { poke } = await import('../apps/extension/src/core/lines.ts')
  void makeRun()('follow', {}).then(({ text }) =>
    console.error(`The browser's engine ended: ${text}`),
  )
  const run = makeRun()
  const call: Call = async (name, input = {}) => {
    const reply = await run(name, { ...input })
    poke()
    if (reply.isRefused) throw new Error(reply.text)
    return JSON.parse(reply.text)
  }
  const download = (id: string, file: string, key: string) =>
    until('The file', async () => {
      const reply = await run('file.download', { id, file, key })
      poke()
      return reply.file
    })
  return { call, download }
}

const environment = (name: string, extra = {}) => {
  const { INKAN_SESSION: _, ...rest } = process.env
  return {
    ...rest,
    INKAN_HOME: `${home}/${name}`,
    INKAN_NAME: name,
    INKAN_NO_UPDATE: '1',
    ...extra,
  }
}

interface Ran {
  readonly code: number
  readonly out: string
  readonly err: string
}

/** Runs `inkan` on a computer. `INKAN_SESSION` and a text for its input are in `options`. */
function inkan(
  name: string,
  args: ReadonlyArray<string>,
  options: Readonly<{ input?: string; session?: string }> = {},
): Promise<Ran> {
  const env = environment(name, options.session ? { INKAN_SESSION: options.session } : {})
  return new Promise(resolve => {
    const child = execFile(program, [...args], { env, timeout: 30_000 }, (error, out, err) =>
      resolve({ code: typeof error?.code === 'number' ? error.code : error ? 1 : 0, out, err }),
    )
    child.stdin?.end(options.input ?? '')
  })
}

/** Takes a link on a computer, and answers once it is in the vault. */
function join(name: string, link: string) {
  return inkan(name, ['join', link]).then(({ code, err }) => assert.equal(code, 0, err))
}

const freePort = () =>
  new Promise<number>(resolve => {
    const server = createServer().listen(0, '127.0.0.1', () => {
      const address = server.address()
      server.close(() => resolve(typeof address === 'object' && address ? address.port : 0))
    })
  })

// ---- Steps ----

/** As many new entries, for `inkan insert --json`. */
const manyRows = (count: number, name: string) =>
  JSON.stringify(
    Array.from({ length: count }, (_, i) => ({ name: `${name}/${i}`, values: { value: 'v' } })),
  )

/** An entry as KeePass exports it. */
const keepassEntry = (title: string, password: string) =>
  `<Entry>${Object.entries({ Title: title, Password: password })
    .map(([key, value]) => `<String><Key>${key}</Key><Value>${value}</Value></String>`)
    .join('')}</Entry>`

const started = Date.now()
async function step(name: string, work: () => Promise<void>) {
  await work()
  console.log(`ok  ${((Date.now() - started) / 1000).toFixed(1).padStart(5)} s  ${name}`)
}

const until = async <T>(what: string, look: () => Promise<T | undefined>): Promise<T> => {
  for (let tries = 0; tries < 150; tries++) {
    const found = await look()
    if (found !== undefined) return found
    await new Promise(resolve => setTimeout(resolve, 100))
  }
  throw new Error(`${what} did not come`)
}

const refused = async (what: Promise<unknown>, why?: RegExp) => {
  const error = await what.then(
    () => undefined,
    (error: unknown) => error,
  )
  assert(error instanceof Error, 'this was allowed')
  if (why) assert.match(error.message, why)
}

/** A new room of a relay, as an app makes it. */
const newRoom = (url: string) => {
  const room = randomBytes(16).toString('hex')
  return { url, room, key: keyOf(room).toString('base64') }
}

const relay = await startRelay()
const door = await freePort()
try {
  const [phone, mac, chrome] = [await app('iphone'), await app('mac', door), await browser()]
  let phrase = ''
  let keys = ''
  let macKeys = ''

  const standing = async (device: { call: Call }) => (await device.call('news')).now?.standing
  const online = async (device: { call: Call }, count: number) =>
    until(`${count} devices online`, async () => {
      const now = await standing(device)
      return now?.is_connected && now.there.length === count ? true : undefined
    })
  /** Waits until all have the same and nothing is only on one of them. */
  const all = async (...more: ReadonlyArray<{ call: Call }>) => {
    await until('Everything is on all devices', async () => {
      for (const name of computers) {
        const { code, out } = await inkan(name, ['status', '--json'])
        if (code !== 0 || JSON.parse(out).unsent.length > 0) return undefined
      }
      const seen = new Set<string>()
      for (const device of [phone, mac, ...browsers, ...more]) {
        const { entries } = await device.call('entries')
        if (entries.some(({ is_unsent }) => is_unsent)) return undefined
        seen.add(JSON.stringify(entries.toSorted((a, b) => a.id.localeCompare(b.id))))
      }
      return seen.size === 1 ? true : undefined
    })
  }
  const computers: Array<string> = []
  let browsers: ReadonlyArray<{ call: Call }> = []
  const entryOf = async (device: { call: Call }, key: string) => {
    const { entries } = await device.call('entries')
    const entry = entries.find(entry => entry.key === key || entry.title === key)
    assert(entry, `${key} is missing`)
    return entry
  }
  const readOn = async (device: { call: Call }, keys: string, key: string, name = 'value') => {
    const { id } = await entryOf(device, key)
    return (await device.call('entry.read', { id, names: [name], keys })).values[0]?.value
  }
  const deviceId = async (name: string) => {
    const found = (await phone.call('devices')).devices.find(device => device.name === name)
    assert(found)
    return found.id
  }
  const waiting = () => until('A request', async () => (await phone.call('requests')).waiting.at(0))
  const approve = async (id: string, more: object = {}) =>
    phone.call('request.answer', { id, is_approved: true, hours: 0, keys, ...more })
  const guest = (device: { call: Call }) =>
    until('A new device', async () => (await device.call('join.waiting')).devices.at(0))

  await step('the iPhone makes the vault, and a Mac and two computers join', async () => {
    phrase = (await phone.call('phrase.new')).words.join(' ')
    const about = { phrase, name: 'iPhone', kind: 'iphone' }
    await refused(phone.call('vault.create', { ...about, phrase: 'a b c' }))
    keys = (await phone.call('vault.create', about)).keys
    // It is a whole vault before there is any relay.
    await phone.call('entry.save', {
      fields: [
        { name: 'kind', value: 'secret' },
        { name: 'title', value: 'Alone' },
        { name: 'value', value: 'x' },
      ],
    })
    await refused(phone.call('join.link'), /Connect your devices/)
    await phone.call('relay.use', { ...newRoom(relay.url), keys })
    await online(phone, 0)

    const { link } = await phone.call('join.link')
    assert(link.startsWith(`${relay.url}/i/`))
    const { fingerprint } = await mac.call('join.start', { link, name: 'Mac', kind: 'mac' })
    const who = await guest(phone)
    assert.deepEqual([who.name, who.fingerprint], ['Mac', fingerprint])
    await phone.call('join.approve', { device: who.device, can_approve: true, keys })
    macKeys = await until('The Mac', async () => (await mac.call('join.poll')).keys)

    for (const name of ['silicon', 'laptop']) {
      const { link } = await phone.call('join.link')
      const joined = join(name, link)
      await phone.call('join.approve', {
        device: (await guest(phone)).device,
        can_approve: false,
        keys,
      })
      await joined
      computers.push(name)
    }
    await refused(
      chrome.call('join.start', { link: 'https://example.com', name: 'x', kind: 'extension' }),
      /not an Inkan link/,
    )
  })

  await step('a browser joins through the Mac app', async () => {
    const { link } = await mac.call('join.link', { is_here: true })
    assert(link.startsWith(`http://127.0.0.1:${door}/`))
    await chrome.call('join.start', { link, name: 'Chrome', kind: 'extension' })
    const { device } = await guest(mac)
    // It has no vault yet, and says so.
    const secret = Buffer.alloc(96).toString('base64')
    await refused(chrome.call('entry.read', { id: 'x', names: [], keys: secret }), /vault yet/)
    await refused(chrome.call('generator.keep', { password: 'x' }), /vault yet/)
    await mac.call('join.approve', { device, can_approve: false, keys: macKeys })
    await until('The browser', async () => (await chrome.call('join.poll')).is_done || undefined)
    browsers = [chrome]
    await all()
    const { devices } = await phone.call('devices')
    const through = devices.find(({ name }) => name === 'Chrome')?.through
    assert.equal(through, devices.find(({ name }) => name === 'Mac')?.id)
  })

  await step('what one device adds is on all of them', async () => {
    const add = (name: string, key: string, input: string) =>
      inkan(name, ['insert', key], { input }).then(({ code }) => assert.equal(code, 0))
    await add('silicon', 'demo/server', 'from-silicon')
    await add('laptop', 'demo/laptop', 'from-laptop')
    await chrome.call('entry.save', {
      fields: Object.entries({
        kind: 'login',
        title: 'Shop',
        urls: 'shop.example.com',
        username: 'mika',
        password: 'from-chrome',
      }).map(([name, value]) => ({ name, value })),
    })
    await all()
    for (const [device, own] of [
      [phone, keys],
      [mac, macKeys],
    ] as const) {
      assert.equal(await readOn(device, own, 'demo/server'), 'from-silicon')
      assert.equal(await readOn(device, own, 'demo/laptop'), 'from-laptop')
      assert.equal(await readOn(device, own, 'Shop', 'password'), 'from-chrome')
    }
    assert.match((await inkan('laptop', ['ls'])).out, /Shop[\s\S]*demo\/server/)
  })

  await step('two changes at the same time are a conflict until one is kept', async () => {
    const { id } = await entryOf(phone, 'demo/server')
    const change = (value: string) => ({ id, fields: [{ name: 'value', value }] })
    await phone.call('entry.save', change('phone-wrote'))
    await mac.call('entry.save', change('mac-wrote'))
    await all()
    for (const device of [phone, mac, chrome]) {
      assert.deepEqual((await entryOf(device, 'demo/server')).conflicts, ['value'])
    }
    const { versions } = await mac.call('entry.history', { id })
    for (const { id: version } of versions.filter(version => version.is_conflict)) {
      const input = { id, names: ['value'], version, keys: macKeys }
      const [value] = (await mac.call('entry.read', input)).values
      if (value?.value === 'mac-wrote') {
        await mac.call('entry.rollback', { id, field: 'value', version })
      }
    }
    await all()
    for (const device of [phone, mac, chrome]) {
      assert.deepEqual((await entryOf(device, 'demo/server')).conflicts, [])
    }
    assert.equal(await readOn(phone, keys, 'demo/server'), 'mac-wrote')
  })

  await step('a laptop and a browser read only what the owner allows', async () => {
    const show = inkan('laptop', ['show', 'demo/server'])
    await approve((await waiting()).id)
    assert.equal((await show).out, 'mac-wrote\n')

    const again = inkan('laptop', ['show', 'demo/server'])
    await phone.call('request.answer', { id: (await waiting()).id, is_approved: false, hours: 0 })
    assert.match((await again).err, /Denied by iPhone/)

    const { id } = await entryOf(chrome, 'Shop')
    const ask = { id, names: ['password'], site: 'shop.example.com' }
    const { request } = await chrome.call('ask', ask)
    assert.equal((await chrome.call('ask.poll', { request })).state, 'waiting')
    await approve((await waiting()).id)
    const values = await until(
      'The answer',
      async () => (await chrome.call('ask.poll', { request })).values,
    )
    assert.deepEqual(values, [{ name: 'password', value: 'from-chrome' }])
  })

  await step('a session gives what was chosen, until it ends', async () => {
    const start = inkan('laptop', ['session', 'start', 'Deploy', 'demo/server', 'demo/laptop'])
    const asked = await waiting()
    const { id: server } = await entryOf(phone, 'demo/server')
    await approve(asked.id, { hours: 1, members: [server] })
    const session = (await start).out.trim()
    const show = (key: string) => inkan('laptop', ['show', key], { session })
    assert.equal((await show('demo/server')).out, 'mac-wrote\n')
    assert.match((await show('demo/laptop')).err, /not in this session/)
    assert.match((await inkan('silicon', ['show', 'demo/server'], { session })).err, /another/)

    // A new value is asked for, and only that.
    const fields = [{ name: 'value', value: 'new-value' }]
    await phone.call('entry.save', { id: server, fields })
    await all()
    const after = show('demo/server')
    const more = await waiting()
    assert.equal(more.want, 'expand')
    await approve(more.id)
    assert.equal((await after).out, 'new-value\n')

    const env = ['env', 'X=demo/server', '--', 'sh', '-c', 'echo "got $X"; exit 3']
    const ran = await inkan('laptop', env, { session })
    assert.deepEqual([ran.code, ran.out], [3, 'got <hidden by inkan>\n'])

    await phone.call('request.revoke', { id: asked.id })
    assert.match((await show('demo/server')).err, /ended|memory/)
  })

  await step('a collection reads without asking, and not once it is gone', async () => {
    const set = async (members: ReadonlyArray<string>, names: ReadonlyArray<string>) => {
      const devices = await Promise.all(names.map(deviceId))
      await phone.call('collection.set', { name: 'Deploy', members, devices, keys })
      await all()
    }
    const { id } = await entryOf(phone, 'demo/laptop')
    await set([id], ['laptop'])
    assert.equal((await inkan('laptop', ['show', 'demo/laptop'])).out, 'from-laptop\n')
    const names = async (...more: ReadonlyArray<string>) => {
      const line = [
        'env',
        '--collection',
        'Deploy',
        ...more,
        '--',
        'sh',
        '-c',
        'env | grep from-laptop',
      ]
      return (await inkan('laptop', line)).out
    }
    assert.equal(await names(), 'DEMO_LAPTOP=<hidden by inkan>\n')
    assert.equal(await names('MINE=demo/laptop'), 'MINE=<hidden by inkan>\n')
    await set([], [])
    const show = inkan('laptop', ['show', 'demo/laptop'])
    await phone.call('request.answer', { id: (await waiting()).id, is_approved: false, hours: 0 })
    assert.equal((await show).code, 1)
  })

  await step('a secret has several values, and a pipe takes one of them', async () => {
    const input = [
      '# A comment',
      'export PGUSER=mika',
      `PGPASSWORD='it has "quotes" and $HOME'`,
      'KEY="two',
      'lines\\t$"',
      'EMPTY=',
    ].join('\n')
    const added = await inkan('laptop', ['insert', 'demo/postgres', '--env'], { input })
    assert.equal(added.code, 0, added.err)
    await all()
    const { id } = await entryOf(phone, 'demo/postgres')
    const names = ['part:PGUSER', 'part:PGPASSWORD', 'part:KEY']
    const { values } = await phone.call('entry.read', { id, names, keys })
    assert.deepEqual(
      values.map(({ value }) => value),
      ['mika', 'it has "quotes" and $HOME', 'two\nlines\t$'],
    )

    assert.match(
      (await inkan('laptop', ['show', 'demo/postgres'])).err,
      /has 3 values: PGUSER, PGPASSWORD, KEY\./,
    )
    const one = inkan('laptop', ['show', 'demo/postgres:PGUSER'])
    await approve((await waiting()).id)
    assert.equal((await one).out, 'mika\n')
    const file = inkan('laptop', ['show', 'demo/postgres', '--env'])
    await approve((await waiting()).id)
    const again = await inkan('laptop', ['insert', 'demo/copy', '--env'], {
      input: (await file).out,
    })
    assert.equal(again.code, 0, again.err)
    await all()
    const copy = await entryOf(phone, 'demo/copy')
    const read = await phone.call('entry.read', { id: copy.id, names, keys })
    assert.deepEqual(read.values, values)

    const more = inkan('laptop', ['insert', 'demo/postgres:PGHOST'], { input: 'db' })
    await approve((await waiting()).id)
    assert.equal((await more).code, 0)
    const line = ['env', 'demo/postgres', '--', 'sh', '-c', 'echo "$PGUSER@$PGHOST" | wc -c']
    const ran = inkan('laptop', line)
    await approve((await waiting()).id)
    assert.equal((await ran).out.trim(), '8')
  })

  await step('an SSH key comes back as a file that ssh takes', async () => {
    const path = `${home}/ssh-key`
    await tool('ssh-keygen', '-q', '-t', 'ed25519', '-N', '', '-C', '', '-f', path)
    const input = await readFile(path, 'utf8')
    const added = await inkan('laptop', ['insert', 'demo/ssh'], { input })
    assert.equal(added.code, 0, added.err)
    const file = inkan('laptop', [
      'env',
      'demo/ssh',
      '--file',
      '--',
      'sh',
      '-c',
      'ssh-keygen -y -f "$DEMO_SSH"',
    ])
    await approve((await waiting()).id)
    assert.equal((await file).out.trim(), (await readFile(`${path}.pub`, 'utf8')).trim())
    const sum = inkan('laptop', ['env', 'demo/ssh', '--stdin', '--', 'sha256sum'])
    await approve((await waiting()).id)
    assert.equal((await sum).out.split(' ')[0], createHash('sha256').update(input).digest('hex'))
  })

  await step('a key file says what it is without approval', async () => {
    const files = { ssh: `${home}/ssh-key`, rsa: `${home}/rsa.pem`, web: `${home}/web.pem` }
    await tool('openssl', 'genrsa', '-out', files.rsa, '2048')
    const subject = ['-subj', '/CN=example.com', '-days', '90']
    await tool('openssl', 'req', '-x509', '-key', files.rsa, ...subject, '-out', files.web)
    const about: Record<string, { about: string; fingerprint: string; until?: number }> = {}
    for (const [name, path] of Object.entries(files)) {
      const input = await readFile(path, 'utf8')
      const added = await inkan('laptop', ['insert', `keys/${name}`, '--kind', 'key'], { input })
      assert.equal(added.code, 0, added.err)
      about[name] = JSON.parse((await inkan('laptop', ['info', `keys/${name}`, '--json'])).out).key
    }
    assert.equal(about.ssh?.about, 'SSH, Ed25519')
    assert.equal(about.ssh?.fingerprint, (await tool('ssh-keygen', '-lf', files.ssh)).split(' ')[1])
    assert.equal(about.rsa?.about, 'PEM, RSA 2048')
    assert.equal(about.rsa?.fingerprint, (await tool('ssh-keygen', '-lf', files.rsa)).split(' ')[1])
    assert.equal(about.web?.about, 'Certificate')
    const [sum, end] = (
      await tool(
        'openssl',
        'x509',
        '-in',
        files.web,
        '-noout',
        '-fingerprint',
        '-sha256',
        '-enddate',
      )
    ).split('\n')
    assert.equal(about.web?.fingerprint, sum?.split('=')[1])
    assert.equal(about.web?.until, Date.parse(end?.split('=')[1] ?? ''))
  })

  await step('a passkey made in the browser signs in from the phone', async () => {
    const may = async (rp: string, origin: string) =>
      (await chrome.call('passkey.allowed', { rp, origin })).is_allowed
    assert(await may('example.com', 'https://login.example.com'))
    assert(!(await may('example.com', 'https://example.com.evil.test')))
    assert(!(await may('co.uk', 'https://shop.co.uk')))
    assert(!(await may('example.com', 'http://example.com')))

    const handle = randomBytes(16).toString('base64url')
    const about = { rp: 'example.com', title: 'Example', user: 'mika', handle }
    const made = await chrome.call('passkey.make', about)
    await all()
    const entry = await entryOf(phone, 'Example')
    const field = `passkey:${made.id}`
    const note = entry.fields.find(({ name }) => name === field)?.open ?? ''
    assert.deepEqual(JSON.parse(note), { rp: 'example.com', user: 'mika' })

    const secret = await readOn(phone, keys, 'Example', field)
    const hash = createHash('sha256').update('what the browser says').digest()
    const use = { secret, rp: 'example.com', client_hash: hash.toString('base64url') }
    const used = await phone.call('passkey.use', use)
    assert.equal(used.handle, handle)
    const spki = Buffer.from(made.public_key, 'base64url')
    const key = createPublicKey({ key: spki, format: 'der', type: 'spki' })
    const data = Buffer.from(used.auth_data, 'base64url')
    const signature = Buffer.from(used.signature, 'base64url')
    assert(verify('sha256', Buffer.concat([data, hash]), key, signature))
    assert.deepEqual(data.subarray(0, 32), createHash('sha256').update('example.com').digest())

    // No command gets one.
    assert.equal((await inkan('laptop', ['show', 'Example'])).code, 1)
  })

  await step('a file goes from the phone to the Mac and the browser', async () => {
    const { id } = await entryOf(phone, 'Shop')
    const content = randomBytes(300_000)
    await writeFile(`${home}/codes.bin`, content)
    const add = { id, path: `${home}/codes.bin`, name: 'codes.bin' }
    const { file } = await phone.call('file.add', add)
    await all()
    const { path } = await until('The file', () =>
      mac.call('file.open', { id, file, keys: macKeys }).catch(() => undefined),
    )
    assert.deepEqual(await readFile(path), content)
    const { request } = await chrome.call('ask', {
      id,
      names: [`file:${file}`],
      site: '',
    })
    await approve((await waiting()).id)
    const [key] = await until(
      'The key',
      async () => (await chrome.call('ask.poll', { request })).values,
    )
    const got = await chrome.download(id, file, key?.value ?? '')
    assert.deepEqual(Buffer.from(got ?? []), content)
  })

  await step('a backup has removed files too, and brings back only what is gone', async () => {
    const solo = await app('solo', undefined, false)
    const words = (await solo.call('phrase.new')).words.join(' ')
    const about = { phrase: words, name: 'Solo', kind: 'iphone' }
    const { keys: own } = await solo.call('vault.create', about)
    const note = (value: string) =>
      solo.call('entry.save', {
        fields: Object.entries({ kind: 'note', title: 'Note', value }).map(([name, value]) => ({
          name,
          value,
        })),
      })
    await note('one')
    const other = await note('other')
    await writeFile(`${home}/plan.txt`, 'the plan')
    const { file } = await solo.call('file.add', {
      id: other.id,
      path: `${home}/plan.txt`,
      name: 'plan.txt',
    })
    await solo.call('file.remove', { id: other.id, file })
    const path = `${home}/solo.inkan`
    await solo.call('backup.save', { path })

    const textOf = async (id: string) =>
      (await solo.call('entry.read', { id, names: ['value'], keys: own })).values[0]?.value
    const texts = async () =>
      (
        await Promise.all((await solo.call('entries')).entries.map(({ id }) => textOf(id)))
      ).toSorted()
    // Also what came back before.
    for (const gone of ['one', 'other', 'other', 'one', 'other']) {
      const { entries } = await solo.call('entries')
      const found = await Promise.all(
        entries.map(async ({ id }) => ({ id, text: await textOf(id) })),
      )
      const id = found.find(({ text }) => text === gone)?.id
      await solo.call('entry.trash', { id })
      await solo.call('entry.erase', { id })
      assert.equal((await solo.call('backup.restore', { path, keys: own })).count, 1)
      assert.equal((await solo.call('backup.restore', { path, keys: own })).count, 0)
      assert.deepEqual(await texts(), ['one', 'other'])
    }
    solo.end()

    const again = await app('solo-again', undefined, false)
    const { keys: mine } = await again.call('vault.recover', { ...about, path })
    const { versions } = await again.call('entry.history', { id: other.id })
    const field = `file:${file}`
    const version = versions.findLast(version => version.field === field)?.id
    await again.call('entry.rollback', { id: other.id, field, version })
    const opened = await again.call('file.open', { id: other.id, file, keys: mine })
    assert.equal(await readFile(opened.path, 'utf8'), 'the plan')
    again.end()
  })

  await step('the owner sees who opened what, and a laptop only itself', async () => {
    await all()
    const { items } = await mac.call('activity')
    const seen = new Set(items.map(({ device, how }) => `${device} ${how}`))
    for (const one of [
      'laptop once',
      'laptop session',
      'laptop unattended',
      'Chrome once',
      'iPhone owner',
    ]) {
      assert(seen.has(one), `${one} is missing of ${[...seen].join(', ')}`)
    }
    assert(items.some(({ command }) => command.startsWith('sh -c')))
    const { id } = await entryOf(mac, 'demo/laptop')
    const about = (await mac.call('activity', { entry: id })).items
    assert(about.length > 0 && about.every(item => item.entry === id))
    const own = (await chrome.call('activity')).items
    assert(own.length > 0 && own.every(({ device }) => device === 'Chrome'))
    assert.match((await inkan('laptop', ['activity'])).out, /demo\/server {2}session/)
  })

  await step('the Mac finds weak and reused passwords', async () => {
    for (const [title, password] of [
      ['One', 'password1'],
      ['Two', 'kV9!mZq2#Lw8$Rt5'],
      ['Three', 'kV9!mZq2#Lw8$Rt5'],
    ] as const) {
      const fields = Object.entries({ kind: 'login', title, password })
      await mac.call('entry.save', { fields: fields.map(([name, value]) => ({ name, value })) })
    }
    const { findings } = await mac.call('health', { keys: macKeys })
    const kinds = async (title: string) => {
      const { id } = await entryOf(mac, title)
      return findings.filter(({ entry }) => entry === id).map(({ kind }) => kind)
    }
    assert.deepEqual(await kinds('One'), ['weak', 'no_code'])
    assert.deepEqual(await kinds('Two'), ['reused', 'no_code'])
    assert.deepEqual(await kinds('Example'), [])
  })

  await step('one approval renames several entries, and values stay', async () => {
    for (const key of ['names/one', 'names/two']) {
      assert.equal((await inkan('laptop', ['insert', key], { input: `of ${key}` })).code, 0)
    }
    const refuses = async (edits: object[], why: RegExp) =>
      assert.match(
        (await inkan('laptop', ['edit', '--json'], { input: JSON.stringify(edits) })).err,
        why,
      )
    await refuses([{ name: 'names/one', rename: 'names/two' }], /taken/)
    await refuses([{ name: 'names/one', rename: 'a:b' }], /has no = or :/)

    const input = JSON.stringify([
      { name: 'names/one', title: 'One Name', tags: ['a', 'b'] },
      { name: 'names/two', rename: 'names/second', hint: 'The second' },
    ])
    const editing = inkan('laptop', ['edit', '--json'], { input })
    const { id } = await waiting()
    const { values } = await phone.call('request.values', { id, keys })
    assert.deepEqual(
      values.map(({ name, value }) => [name, value]),
      [
        ['title', 'One Name'],
        ['tags', 'a\nb'],
        ['key', 'names/second'],
        ['hint', 'The second'],
      ],
    )
    await approve(id)
    assert.equal((await editing).code, 0)
    const one = JSON.parse((await inkan('laptop', ['info', 'names/one', '--json'])).out)
    assert.deepEqual([one.title, one.tags], ['One Name', ['a', 'b']])

    const clearing = inkan('laptop', ['edit', 'names/second', '--hint', '', '--title', 'Second'])
    await approve((await waiting()).id)
    assert.equal((await clearing).code, 0)
    const two = JSON.parse((await inkan('laptop', ['info', 'names/second', '--json'])).out)
    assert.deepEqual([two.title, two.hint], ['Second', undefined])
    const listed = (await inkan('laptop', ['ls', '--json'])).out
    assert.match(
      (await inkan('laptop', ['edit', '--json'], { input: listed })).err,
      /Nothing to change/,
    )

    const reading = inkan('laptop', ['show', 'names/second'])
    await approve((await waiting()).id)
    assert.equal((await reading).out, 'of names/two\n')
  })

  await step('one approval puts several entries in the trash', async () => {
    for (const key of ['demo/old', 'demo/older']) {
      assert.equal((await inkan('laptop', ['insert', key], { input: 'x' })).code, 0)
    }
    const removing = inkan('laptop', ['rm', 'demo/old', 'demo/older'])
    await approve((await waiting()).id)
    assert.equal((await removing).code, 0)
    const left = (await inkan('laptop', ['ls'])).out
    assert.doesNotMatch(left, /demo\/old/)
    assert.match(left, /demo\/server/)
  })

  /** Runs a command that the owner approves, and answers what the owner read. */
  const allowed = async (args: ReadonlyArray<string>, input = '', hours = 0) => {
    const running = inkan('laptop', args, { input })
    const asked = await waiting()
    await approve(asked.id, { hours })
    const ran = await running
    assert.equal(ran.code, 0, ran.err)
    return { ...ran, told: asked.told }
  }
  const json = async (...args: ReadonlyArray<string>) => {
    const ran = await inkan('laptop', [...args, '--json'])
    assert.equal(ran.code, 0, ran.err)
    return JSON.parse(ran.out)
  }

  await step('wrong JSON is refused with all that is wrong, and nothing is saved', async () => {
    const says = async (command: string, input: string, ...whys: ReadonlyArray<RegExp>) => {
      const ran = await inkan('laptop', [command, '--json'], { input })
      assert.equal(ran.code, 1)
      for (const why of whys) assert.match(ran.err, why)
    }
    await says('edit', '[{"name": "a",\n ]', /line 2, column 2: this is not valid JSON/)
    await says('edit', '{"name": "a"}', /expected a list of objects, found an object/)
    const wrong = [{ name: 'demo/server', titel: 'x', tags: 'a' }, { title: 1 }, 'x']
    await says(
      'edit',
      JSON.stringify(wrong),
      /\[0\]\.titel: unknown field\. Did you mean title\?/,
      /\[0\]\.tags: expected a list of texts, found a text/,
      /\[1\]\.name: is missing/,
      /\[1\]\.title: expected a text, found a number/,
      /\[2\]: expected an object, found a text/,
      /5 problems\. Nothing was changed/,
      /A full example:/,
    )
    const good = { name: 'json/good', values: { value: 'x' } }
    await says('insert', JSON.stringify([good, { name: 'json/bad' }]), /\[1\]\.values: is missing/)
    assert.doesNotMatch((await inkan('laptop', ['ls'])).out, /json\//)
  })

  await step('a list of entries is saved at once, with fields of their own', async () => {
    const rows = [
      {
        name: 'json/aws',
        title: 'AWS',
        tags: ['a'],
        values: { KEY_ID: 'id', SECRET: 'two\nlines' },
      },
      {
        name: 'json/site',
        urls: ['example.org'],
        values: { password: 'pw', 'Backup email': 'b@c' },
      },
    ]
    const added = await inkan('laptop', ['insert', '--json'], { input: JSON.stringify(rows) })
    assert.equal(added.code, 0, added.err)
    await all()
    assert.equal(await readOn(phone, keys, 'json/aws', 'part:SECRET'), 'two\nlines')
    assert.equal(await readOn(phone, keys, 'json/site', 'x:Backup email'), 'b@c')
    await allowed(['insert', 'json/site:Shown', '--visible'], 'seen')
    const shown = await allowed(['show', 'json/site:Shown'])
    assert.equal(shown.out, 'seen\n')
    await allowed(['edit', 'json/site', '--remove', 'Shown'])
    assert.deepEqual(
      (await json('info', 'json/site')).fields.map(({ name }: { name: string }) => name),
      ['password', 'Backup email'],
    )
    const made = await inkan('laptop', ['generate', 'json/words', '--words', '5'])
    assert.equal(made.code, 0, made.err)
    await all()
    assert.match((await readOn(phone, keys, 'json/words')) ?? '', /^(\w+-){4}\w+$/)
  })

  await step('a computer adds 100 entries in a day, and asks for more', async () => {
    const asks = inkan('laptop', ['insert', '--json'], { input: manyRows(101, 'no') })
    const asked = await waiting()
    assert.equal(asked.told?.title, 'Add 101 entries')
    await phone.call('request.answer', { id: asked.id, is_approved: false, hours: 0 })
    assert.notEqual((await asks).code, 0)
    assert.doesNotMatch((await inkan('laptop', ['ls'])).out, /no\//)
    await allowed(['insert', '--json'], manyRows(101, 'many'))
    assert.match((await inkan('laptop', ['ls'])).out, /many\/100/)
    assert.equal((await allowed(['insert', 'many/more'], 'v')).told?.title, 'Add 1 entry')
  })

  await step('a value of 1 MB reaches the others, and so does a request to change it', async () => {
    const [first, second] = ['a'.repeat(1_000_000), 'b'.repeat(1_000_000)]
    const added = await inkan('silicon', ['insert', 'big/one'], { input: first })
    assert.equal(added.code, 0, added.err)
    await all()
    assert.equal(await readOn(phone, keys, 'big/one'), first)
    await allowed(['insert', 'big/one'], second)
    await all()
    assert.equal(await readOn(phone, keys, 'big/one'), second)
  })

  await step('the trash, older versions and files work from the command line', async () => {
    const back = await allowed(['trash', 'restore', 'demo/old'])
    assert.match(back.err, /demo\/old is back/)
    const gone = await allowed(['trash', 'erase', 'demo/older'])
    assert.equal(gone.told?.is_grave, true)
    assert.deepEqual(gone.told?.lines, ['demo/older'])
    assert.deepEqual(await json('trash'), [])

    await allowed(['insert', 'demo/old'], 'y')
    const versions = await json('history', 'demo/old:value')
    assert.equal(versions.length, 2)
    await allowed(['rollback', 'demo/old:value', versions[1].id.slice(0, 12)])
    assert.equal((await allowed(['show', 'demo/old'])).out, 'x\n')

    const content = randomBytes(5000)
    await writeFile(`${home}/cert.pem`, content)
    await allowed(['file', 'add', 'demo/old', `${home}/cert.pem`])
    assert.equal((await json('file', 'list', 'demo/old'))[0].name, 'cert.pem')
    await allowed(['file', 'get', 'demo/old:cert.pem', '--out', `${home}/got.pem`])
    assert.deepEqual(await readFile(`${home}/got.pem`), content)
    await allowed(['file', 'rm', 'demo/old:cert.pem'])
    assert.deepEqual(await json('file', 'list', 'demo/old'), [])

    const health = await allowed(['health', '--json'])
    const one = JSON.parse(health.out).find(({ name }: { name: string }) => name === 'One')
    assert(one.problems.includes('weak'))
    assert.doesNotMatch(health.out, /password1/)
  })

  await step('a code is given without the secret that makes it', async () => {
    const otp = 'otpauth://totp/Bank:mika?secret=JBSWY3DPEHPK3PXP'
    const fields = Object.entries({
      kind: 'login',
      title: 'Bank',
      username: 'mika',
      password: 'x',
      otp,
    })
    await phone.call('entry.save', { fields: fields.map(([name, value]) => ({ name, value })) })
    await all()
    const now = async () => (await phone.call('otp.code', { address: otp })).code
    const running = inkan('laptop', ['otp', 'bank'])
    const asked = await waiting()
    assert.equal(asked.want, 'code')
    await approve(asked.id)
    const code = (await running).out.trim()
    assert.match(code, /^\d{6}$/)
    assert.equal(code, await now())

    // A code that was given is not given again.
    const again = inkan('laptop', ['otp', 'bank'])
    const next = await waiting()
    assert.notEqual(next.id, asked.id)
    await phone.call('request.answer', { id: next.id, is_approved: false, hours: 0 })
    assert.match((await again).err, /Denied/)

    // Nobody is there in a session that has the secret, so the computer makes the code.
    const session = (await allowed(['session', 'start', 'Sign in', 'bank:otp'], '', 1)).out.trim()
    const made = await inkan('laptop', ['otp', 'bank'], { session })
    assert.equal(made.out.trim(), await now(), made.err)
    await inkan('laptop', ['session', 'end'], { session })

    // Another session has only the password, and the owner is asked for the code alone.
    const other = (await allowed(['session', 'start', 'Sign in', 'bank'], '', 1)).out.trim()
    const extra = inkan('laptop', ['otp', 'bank'], { session: other })
    const single = await waiting()
    assert.equal(single.want, 'code')
    await approve(single.id)
    assert.match((await extra).out, /^\d{6}\n$/)
    await inkan('laptop', ['session', 'end'], { session: other })
  })

  await step(
    'nothing of a secret is left behind or shown, also when a program is ended',
    async () => {
      assert.equal(
        (await inkan('silicon', ['insert', 'demo/run'], { input: 'review-café-123' })).code,
        0,
      )
      await all()
      const shown = await allowed(['show', 'demo/run', '--env'])
      assert.match(shown.out, /^DEMO_RUN='review-café-123'/)
      const slow =
        'printf "%.8s" "$X"; sleep 0.5; printf "%s\\n" "${X#????????}"; printf "$ "; sleep 0.5'
      const ran = await allowed(['env', 'X=demo/run', '--', 'sh', '-c', slow])
      assert.equal(ran.out, '<hidden by inkan>\n$ ')

      const ended = inkan('laptop', [
        'env',
        'X=demo/run',
        '--file',
        '--',
        'sh',
        '-c',
        'echo "$X"; kill $PPID; sleep 20',
      ])
      await approve((await waiting()).id)
      const { code, out } = await ended
      assert.equal(code, 143)
      await refused(readFile(out.trim()), /ENOENT/)

      const file = `${home}/keepass.xml`
      const both = [
        keepassEntry('Odd', 'a&#xD;b&#233;&amp;lt;'),
        keepassEntry('Blank', '   '),
      ].join('')
      await writeFile(
        file,
        `<?xml version="1.0"?><KeePassFile><Root><Group><Name>R</Name>${both}</Group></Root></KeePassFile>`,
      )
      const taken = await inkan('silicon', ['import', file, '--yes'])
      assert.equal(taken.code, 0, taken.err)
      await until('The import', () =>
        entryOf(phone, 'Blank').then(
          () => true,
          () => undefined,
        ),
      )
      assert.equal(await readOn(phone, keys, 'Odd', 'password'), 'a\rbé&lt;')
      assert.equal(await readOn(phone, keys, 'Blank', 'password'), '   ')
    },
  )

  await step('collections, unattended reads and longer sessions are asked for', async () => {
    const added = await allowed(['collection', 'add', 'Ship', 'demo/old', 'demo/server'])
    assert.equal(added.told?.title, 'Add to Ship')
    const allow = await allowed(['unattended', 'allow', '--collection', 'Ship'])
    assert.equal(allow.told?.is_grave, true)
    assert.equal((await inkan('laptop', ['show', 'demo/old'])).out, 'x\n')
    assert.deepEqual(await json('unattended'), [{ device: 'laptop', collection: 'Ship' }])
    await allowed(['unattended', 'end', '--collection', 'Ship'])
    assert.deepEqual(await json('unattended'), [])
    await allowed(['collection', 'rm', 'Ship'])
    assert.deepEqual(await json('collection'), [])

    const session = (await allowed(['session', 'start', 'Long', 'demo/old'], '', 1)).out.trim()
    const extending = inkan('laptop', ['session', 'extend', '--for', '5h'], { session })
    await approve((await waiting()).id)
    assert.match((await extending).err, /Long · 5 h left/)
    await inkan('laptop', ['session', 'end'], { session })

    await allowed(['device', 'remove', 'Chrome'])
    assert.doesNotMatch((await inkan('laptop', ['devices'])).out, /Chrome/)
  })

  const save = (device: { call: Call }, title: string) =>
    device.call('entry.save', {
      fields: Object.entries({ kind: 'secret', title, key: title, value: title }).map(
        ([name, value]) => ({ name, value }),
      ),
    })

  const shown = async (device: { call: Call }) =>
    (await device.call('requests')).sessions.find(({ command }) => command === 'Apart')

  await step(
    'of two changes to a session that were made apart, the one that gives less counts',
    async () => {
      browsers = []
      const session = (await allowed(['session', 'start', 'Apart', 'demo/old', 'bank'], '', 1)).out
      const before = await until('The session', () => shown(mac))
      assert(before.members.length === 2)
      const change = { id: before.id, revision: before.answered_at }
      mac.end()
      await online(phone, 2)
      const away = await app('mac', undefined, false)
      const { id: old } = await entryOf(phone, 'demo/old')
      await away.call('session.edit', { ...change, members: [old], hours: 0, keys: macKeys })
      away.end()
      // The phone is later, and does not know that the Mac took one away.
      await phone.call('session.edit', { ...change, members: before.members, hours: 2, keys })
      const back = await app('mac', door)
      await until('Both have the same', async () => {
        const [one, other] = [await shown(phone), await shown(back)]
        return one?.members.join() === old && other?.members.join() === old ? true : undefined
      })
      await inkan('laptop', ['session', 'end'], { session: session.trim() })
      back.end()
    },
  )

  await step('all follow the owner to another relay, also one that was away', async () => {
    const other = await startRelay()
    try {
      await online(phone, 2)
      await phone.call('relay.use', { ...newRoom(other.url), keys })
      // It stays on the old one for the Mac, which is not there.
      await until('The move', async () => (await standing(phone))?.moving ?? undefined)
      await save(phone, 'moving')
      const back = await app('mac', door)
      await until(
        'The Mac has it',
        async () =>
          (await back.call('entries')).entries.some(({ title }) => title === 'moving') || undefined,
      )
      await until('All are there', async () => {
        const now = await standing(phone)
        return now?.url === other.url && now.moving === null && now.there.length === 3
          ? true
          : undefined
      })
      await relay.end()
      await save(back, 'after the move')
      await until(
        'The iPhone has it',
        async () =>
          (await phone.call('entries')).entries.some(({ title }) => title === 'after the move') ||
          undefined,
      )
      await after(back)
    } finally {
      await other.end()
    }
  })

  /** What comes after the move, while the other relay is there. */
  async function after(mac: Awaited<ReturnType<typeof app>>) {
    await step('a new phrase reaches every device, and the old words stop working', async () => {
      // Nobody types anything on the Mac, whose keys go on working.
      const words = (await phone.call('phrase.new')).words.join(' ')
      assert.equal((await phone.call('phrase.change', { phrase: words, keys })).keys, keys)
      await until(
        'Every device has the phrase',
        async () => (await phone.call('status')).waiting.length === 0 || undefined,
      )
      assert.equal(await readOn(mac, macKeys, 'demo/server'), 'new-value')
      await save(mac, 'new-phrase')
      await until('The iPhone has it', () =>
        readOn(phone, keys, 'new-phrase').catch(() => undefined),
      )

      const path = `${home}/backup`
      await phone.call('backup.save', { path })
      const late = await app('late')
      const about = { path, name: 'Late', kind: 'iphone' }
      await refused(late.call('vault.recover', { ...about, phrase }), /does not open/)
      late.end()
      phrase = words
    })

    await step('a removed laptop learns nothing new', async () => {
      await phone.call('device.remove', { id: await deviceId('laptop'), keys })
      await until(
        'The laptop is out',
        async () => /removed/.test((await inkan('laptop', ['ls'])).err) || undefined,
      )
      await save(mac, 'After')
      await until('The iPhone has it', () => readOn(phone, keys, 'After').catch(() => undefined))
      assert.doesNotMatch((await inkan('laptop', ['ls'])).out, /After/)
    })

    await step('with no approver left, a backup and the phrase bring all of it back', async () => {
      phone.end()
      mac.end()
      const added = await inkan('silicon', ['insert', 'demo/late'], { input: 'late' })
      assert.equal(added.code, 0, added.err)
      const fresh = await app('fresh')
      const about = { path: `${home}/backup`, phrase, name: 'Fresh', kind: 'iphone' }
      const { keys: own } = await fresh.call('vault.recover', about)
      assert.equal(await readOn(fresh, own, 'demo/server'), 'new-value')
      assert.equal(await readOn(fresh, own, 'Shop', 'password'), 'from-chrome')
      // Silicon has never heard of it, and gives it what is newer than the backup.
      await until('What silicon has', () =>
        readOn(fresh, own, 'demo/late').then(
          text => text === 'late' || undefined,
          () => undefined,
        ),
      )
      fresh.end()
    })
  }

  phone.end()
  mac.end()
} finally {
  await relay.end()
  await rm(home, { recursive: true, force: true })
}
// The browser's engine would keep this waiting.
process.exit()
