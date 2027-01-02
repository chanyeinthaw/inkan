/**
 * The background: it holds what may be used without asking again, asks for the rest, and answers pages and the popup.
 * A page is told only what belongs to the address that the browser gives for it.
 */
import { Clock, Effect, Option } from 'effect'
import { approveHere, manageSessions } from './bridge.ts'
import {
  type Device,
  type Request,
  type Answered,
  Core,
  CoreError,
  type Entry,
  type Past,
  type Status,
  type Value,
} from './core/core.ts'
import { Icons } from './icons.ts'
import { toText } from './page/channel.ts'
import { type Asking, EMPTY, type Offer, type Session, Store, type Target } from './store.ts'
import {
  type Filling,
  type Matches,
  type PageAsk,
  type PageOrder,
  type Passkeys,
  type PasskeyStep,
  passkeyNote,
  type PopupAsk,
  siteOf,
  type View,
} from './wire.ts'

/** How long the values of an approval for once wait for their use. */
const ONCE_MS = 60_000
const MAX_TRIES = 5

const SYSTEMS = new Map<string, string>([
  ['mac', 'Mac'],
  ['win', 'Windows'],
  ['linux', 'Linux'],
  ['cros', 'ChromeOS'],
])

/** What the vault calls this browser, such as `Chrome on Mac`. */
const browserName = Effect.promise(() => chrome.runtime.getPlatformInfo()).pipe(
  Effect.map(({ os }) => {
    const agent = navigator.userAgent
    const browser = agent.includes('Edg/') ? 'Edge' : agent.includes('OPR/') ? 'Opera' : 'Chrome'
    return `${browser} on ${SYSTEMS.get(os) ?? os}`
  }),
)

/** The origin of a website, or nothing for other pages. */
function website(address: string): string | undefined {
  const url = URL.canParse(address) ? new URL(address) : undefined
  return url !== undefined && /^https?:$/.test(url.protocol) ? url.origin : undefined
}

const hostOf = (origin: string) => new URL(origin).host.replace(/^www\./, '')

const has = (entry: Entry, name: string) => entry.fields.some(field => field.name === name)
const valueOf = (values: ReadonlyArray<Value>, name: string) =>
  values.find(value => value.name === name)?.value

/** Before the id of a passkey, in the name of its field. */
const PASSKEY = 'passkey:'

/** What the browser says of a page, which a passkey signs. */
const clientData = (type: 'webauthn.create' | 'webauthn.get', challenge: string, origin: string) =>
  new TextEncoder().encode(JSON.stringify({ type, challenge, origin, crossOrigin: false }))

/** Before the name of a field of the owner's own. */
const OWN = 'x:'

/** Whether the value of a field has to be opened. A linked one stands for another field. */
const isSecret = ({ is_sealed, open }: Entry['fields'][number]) =>
  is_sealed || open === 'linked:password'

/** What a field of the owner's own puts into a page. */
function ownValue(entry: Entry, values: ReadonlyArray<Value>, name: string) {
  const open = entry.fields.find(field => field.name === name)?.open ?? ''
  if (open === 'linked:username') return entry.username
  if (open === 'linked:password') return valueOf(values, 'password')
  return open.startsWith('boolean:') ? open.slice('boolean:'.length) : valueOf(values, name)
}

/** Tells one document something. It may be gone. */
const tell = (tab: number, documentId: string, order: PageOrder) =>
  Effect.tryPromise(() => chrome.tabs.sendMessage(tab, order, { documentId })).pipe(Effect.ignore)

export interface Sender {
  readonly tab: number
  readonly document: string
  readonly origin: string
}

type Found =
  | Readonly<{ is: 'values'; values: ReadonlyArray<Value> }>
  | Readonly<{ is: 'asking'; asking: Asking }>
  | Readonly<{ is: 'locked' }>

const toBase64 = (bytes: Uint8Array<ArrayBuffer>) =>
  new Promise<string>((resolve, reject) => {
    const reader = new FileReader()
    reader.addEventListener('load', () => resolve(String(reader.result).split(',')[1] ?? ''))
    reader.addEventListener('error', () => reject(new Error('The file cannot be read')))
    reader.readAsDataURL(new Blob([bytes]))
  })

/** An entry with the changes that everybody may see. */
function withOpen(entry: Entry, fields: ReadonlyArray<Value>): Entry {
  const now = new Map(fields.map(({ name, value }) => [name, value]))
  const lines = (name: string, old: ReadonlyArray<string>) =>
    now
      .get(name)
      ?.split('\n')
      .filter(line => line !== '') ?? old
  return {
    ...entry,
    title: now.get('title') ?? entry.title,
    key: now.get('key') ?? entry.key,
    username: now.get('username') ?? entry.username,
    hint: now.get('hint') ?? entry.hint,
    urls: lines('urls', entry.urls),
    tags: lines('tags', entry.tags),
    is_trashed: now.has('trashed') ? now.get('trashed') === '1' : entry.is_trashed,
  }
}

export const makeHub = Effect.gen(function* () {
  const core = yield* Core
  const store = yield* Store
  const icons = yield* Icons
  const scope = yield* Effect.scope
  let session = yield* store.session
  let status: Status = yield* core
    .call('status')
    .pipe(Effect.orElseSucceed((): Status => ({ stage: 'new', has_newer: false })))
  let entries: ReadonlyArray<Entry> = []
  let made: ReadonlyArray<Past> = []
  let trashed: ReadonlyArray<Entry> = []
  let devices: ReadonlyArray<Device> = []
  let requests: ReadonlyArray<Request> = []
  /** Matches by origin, until the vault changes. */
  let known = new Map<string, ReadonlyArray<string>>()
  let isListening = false
  let isOffline = false
  let getting: View['getting'] = null
  let isAskingMac = false
  /** What the last request to change something would write. */
  let changes:
    | Readonly<{ request: string; entry: string; fields: ReadonlyArray<Value> }>
    | undefined

  const keep = (part: Partial<Session>) =>
    Effect.suspend(() => {
      session = { ...session, ...part }
      return store.setSession(session)
    })

  const refresh = Effect.gen(function* () {
    status = yield* core.call('status')
    const all = status.stage === 'ready' ? (yield* core.call('entries')).entries : []
    entries = all.filter(entry => !entry.is_trashed)
    trashed = all.filter(entry => entry.is_trashed)
    devices = status.stage === 'ready' ? (yield* core.call('devices')).devices : []
    known = new Map()
    made = status.stage === 'ready' ? (yield* core.call('generator.history')).items : []
  })

  const findIcons = Effect.suspend(() =>
    status.stage === 'ready' && status.url !== undefined
      ? icons.find(
          status.url,
          entries.flatMap(entry => siteOf(entry.urls) ?? []),
        )
      : Effect.void,
  )

  /** Forgets everything that could open something. */
  const wipe = Effect.gen(function* () {
    getting = null
    yield* store.setPin(null)
    yield* icons.clear
    yield* keep(EMPTY)
  })

  const setOffline = (is: boolean) =>
    Effect.sync(() => {
      isOffline = is
    })

  /** Page after page, between which other calls have their turn. */
  const pages: Effect.Effect<void, CoreError> = core.call('sync').pipe(
    Effect.tap(() => setOffline(false)),
    Effect.flatMap(({ has_changed, has_more }) =>
      // What was sent does not wait anymore.
      (has_changed || entries.some(entry => entry.is_unsent) ? refresh : Effect.void).pipe(
        Effect.andThen(Effect.suspend(() => (has_more ? pages : Effect.void))),
      ),
    ),
  )
  const sync = pages.pipe(
    // A device that was removed learns it here.
    Effect.tapError(() =>
      setOffline(true).pipe(
        Effect.andThen(refresh),
        Effect.flatMap(() => (status.stage === 'removed' ? wipe : Effect.void)),
        Effect.ignore,
      ),
    ),
  )
  /** What was written is safe here, and is sent by the next sync otherwise. */
  const syncLater = Effect.suspend(() =>
    status.stage === 'ready' ? sync.pipe(Effect.ignore, Effect.forkIn(scope)) : Effect.void,
  )

  const find = (id: string) => [...entries, ...trashed].find(entry => entry.id === id)

  const matchesOf = Effect.fn('Hub.matchesOf')(function* (origin: string) {
    const kept = known.get(origin)
    if (kept !== undefined) return kept
    const found = (yield* core.call('match', { page: `${origin}/` })).entries
    known.set(origin, found)
    return found
  })

  // ---- Reading ----

  /** Whether an approval still counts. Without the server, its own end does. */
  const stillCounts = (request: string) =>
    core.call('ask.poll', { request }).pipe(
      Effect.map(answer => answer.state === 'approved'),
      Effect.orElseSucceed(() => true),
    )

  const dropGrants = (used: ReadonlySet<string>) =>
    keep({ grants: session.grants.filter(grant => !used.has(grant.request)) })

  const cached = Effect.fn('Hub.cached')(function* (entry: string, names: ReadonlyArray<string>) {
    const now = yield* Clock.currentTimeMillis
    const grant = session.grants.find(
      kept =>
        kept.entry === entry &&
        kept.until > now &&
        kept.values.some(({ name }) => names.includes(name)),
    )
    if (grant === undefined) return undefined
    if (!(yield* stillCounts(grant.request))) {
      yield* dropGrants(new Set([grant.request]))
      return undefined
    }
    return grant.values
  })

  /** Forgets approvals that were used, ended or revoked. */
  const tidy = Effect.gen(function* () {
    const now = yield* Clock.currentTimeMillis
    const gone = new Set<string>()
    for (const grant of session.grants) {
      if (grant.until <= now || !(yield* stillCounts(grant.request))) gone.add(grant.request)
    }
    if (gone.size > 0) yield* dropGrants(gone)
  })

  const begin = Effect.fn('Hub.begin')(function* (asking: Omit<Asking, 'state'>) {
    const started: Asking = { ...asking, state: 'waiting' }
    yield* keep({ asking: started })
    return started
  })

  /** Has the Mac app on this computer ask for Touch ID, if there is one. Otherwise other devices may still answer. */
  const approveOnMac = (asking: Asking, hasOthers: boolean) =>
    Effect.suspend(() => {
      // Its question still shows.
      if (isAskingMac) return Effect.void
      isAskingMac = true
      const { request } = asking
      return approveHere(request).pipe(
        Effect.flatMap(answer => core.call('ask.take', { request, answer })),
        Effect.catch(() => Effect.succeed<Answered>({ state: hasOthers ? 'waiting' : 'expired' })),
        Effect.flatMap(answer => settle(asking, answer)),
        Effect.ignore,
        Effect.ensuring(
          Effect.sync(() => {
            isAskingMac = false
          }),
        ),
        Effect.forkIn(scope),
      )
    })

  /**
   * The encrypted fields of an entry, from memory or by the PIN, or an approval that was asked for. The keys of its
   * files and its passkeys are not among them: each is asked for by itself.
   */
  const obtain = Effect.fn('Hub.obtain')(function* (
    entry: Entry,
    site: string,
    target: Target | null,
    isApproval: boolean,
    names = entry.fields
      .filter(({ name, is_sealed }) => is_sealed && !name.startsWith(PASSKEY))
      .map(({ name }) => name),
  ) {
    if (session.keys !== null) {
      const { values } = yield* core.call('entry.read', { id: entry.id, names, keys: session.keys })
      return { is: 'values', values } satisfies Found
    }
    const values = yield* cached(entry.id, names)
    if (values !== undefined) return { is: 'values', values } satisfies Found
    if (!isApproval && Option.isSome(yield* store.pin)) return { is: 'locked' } satisfies Found
    const old = session.asking
    const isSame = old?.entry === entry.id && old.names.some(name => names.includes(name))
    if (old?.state === 'waiting' && old.want === 'read' && isSame) {
      const asking = { ...old, target: target ?? old.target }
      yield* keep({ asking })
      yield* approveOnMac(asking, true)
      return { is: 'asking', asking } satisfies Found
    }
    const { request, link } = yield* core.call('ask', {
      id: entry.id,
      names,
      site,
      is_local: true,
    })
    const asking = yield* begin({
      want: 'read',
      entry: entry.id,
      names,
      title: entry.title,
      request,
      target,
      pin: '',
    })
    // Whoever answers first, this Mac or another device, ends it.
    yield* approveOnMac(asking, link !== '')
    return { is: 'asking', asking } satisfies Found
  })

  /** Approvals for once end with their first use. */
  const use = (entry: string) =>
    Effect.suspend(() => {
      const once = session.grants.filter(grant => grant.entry === entry)
      return once.length === 0 ? Effect.void : dropGrants(new Set(once.map(grant => grant.request)))
    })

  const codeOf = (address: string) =>
    core.call('otp.code', { address }).pipe(Effect.map(({ code }) => code))

  const deliver = Effect.fn('Hub.deliver')(function* (
    entry: Entry,
    values: ReadonlyArray<Value>,
    target: Target,
  ) {
    const password = target.password ? valueOf(values, 'password') : undefined
    const otp = target.code ? valueOf(values, 'otp') : undefined
    const code = otp === undefined ? undefined : yield* codeOf(otp)
    const own = target.own.flatMap(name => {
      const value = ownValue(entry, values, name)
      return value === undefined ? [] : [{ name: name.slice(OWN.length), value }]
    })
    yield* tell(target.tab, target.document, {
      order: 'fill',
      username: entry.username,
      own,
      ...(password === undefined ? undefined : { password }),
      ...(code === undefined ? undefined : { code }),
    })
    yield* use(entry.id)
  })

  // ---- Waiting for an answer ----

  const isCurrent = (asking: Asking) =>
    session.asking?.request === asking.request && session.asking.state === 'waiting'

  const end = (asking: Asking, state: Asking['state']) =>
    Effect.suspend(() =>
      session.asking?.request === asking.request
        ? keep({ asking: { ...session.asking, state, pin: '' } })
        : Effect.void,
    )

  /** Does what an answer allows, once. Another request may have taken its place meanwhile. */
  const settle = Effect.fn('Hub.settle')(function* (asking: Asking, answer: Answered) {
    if (answer.state === 'waiting' || !isCurrent(asking)) return
    const target = session.asking?.target ?? null
    if (answer.state === 'approved' && asking.want === 'read') {
      const now = yield* Clock.currentTimeMillis
      const grant = {
        entry: asking.entry,
        request: asking.request,
        values: answer.values ?? [],
        until: now + ONCE_MS,
      }
      if (!isCurrent(asking)) return
      yield* keep({
        grants: [...session.grants.filter(kept => kept.entry !== asking.entry), grant],
        asking: { ...asking, target, state: 'approved', pin: '' },
      })
      const entry = find(asking.entry)
      if (target !== null && entry !== undefined) yield* deliver(entry, grant.values, target)
      return
    }
    if (answer.state === 'approved' && changes?.request === asking.request) {
      // It shows at once. The written change comes with the next sync, which the meeting point tells of.
      const { entry: id, fields } = changes
      const all = [...entries, ...trashed].map(entry =>
        entry.id === id ? withOpen(entry, fields) : entry,
      )
      entries = all.filter(entry => !entry.is_trashed)
      trashed = all.filter(entry => entry.is_trashed)
      known = new Map()
    }
    yield* end(asking, answer.state === 'revoked' ? 'denied' : answer.state)
    if (target !== null && answer.state !== 'approved') {
      const message = answer.state === 'expired' ? 'Nobody answered' : 'Denied'
      yield* tell(target.tab, target.document, { order: 'refused', message })
    }
  })

  /** One look at the request that waits. */
  const poll = Effect.fn('Hub.poll')(function* (asking: Asking) {
    if (asking.want === 'vault') {
      const answer = yield* core.call('ask.vault.poll', { request: asking.request })
      if (answer.state === 'waiting') return
      if (answer.keys !== undefined && session.asking?.request === asking.request) {
        const { locked } = yield* core.call('pin.lock', { pin: asking.pin, keys: answer.keys })
        yield* store.setPin({ locked, tries: 0 })
        yield* keep({ keys: answer.keys, grants: [] })
      }
      return yield* end(asking, answer.state === 'revoked' ? 'denied' : answer.state)
    }
    yield* settle(asking, yield* core.call('ask.poll', { request: asking.request }))
  })

  const lookAtRequest = Effect.suspend(() =>
    session.asking?.state === 'waiting' ? poll(session.asking).pipe(Effect.ignore) : Effect.void,
  )

  /** Hears from a meeting point when something changed or a request was answered. Ends when it cannot be reached. */
  const listening = Effect.gen(function* () {
    while (status.stage === 'ready') {
      if (!(yield* core.hear)) continue
      yield* sync.pipe(Effect.ignore)
      yield* lookAtRequest
    }
  })
  const listen: Effect.Effect<void> = Effect.suspend(() => {
    if (isListening || status.stage !== 'ready') return Effect.void
    isListening = true
    return listening.pipe(
      Effect.ignore,
      // A connection also ends when the computer sleeps, so the sync says whether the server is there. What this browser wrote meanwhile goes first.
      Effect.andThen(Effect.sleep('5 seconds')),
      Effect.andThen(sync.pipe(Effect.ignore)),
      Effect.andThen(lookAtRequest),
      Effect.ensuring(
        Effect.sync(() => {
          isListening = false
        }),
      ),
      Effect.andThen(Effect.suspend(() => listen)),
      Effect.forkIn(scope),
      Effect.asVoid,
    )
  })

  // ---- Pages ----

  /** An entry, if it is a login for this very page. */
  const loginFor = Effect.fn('Hub.loginFor')(function* (origin: string, id: string) {
    const entry = (yield* matchesOf(origin)).includes(id) ? find(id) : undefined
    return entry ?? (yield* new CoreError({ message: 'This login is for another website' }))
  })

  const fill = Effect.fn('Hub.fill')(function* (
    sender: Sender,
    id: string,
    wants: Readonly<{ password: boolean; code: boolean; names: ReadonlyArray<string> }>,
    isApproval: boolean,
  ) {
    const entry = yield* loginFor(sender.origin, id)
    const target: Target = {
      tab: sender.tab,
      document: sender.document,
      password: wants.password && has(entry, 'password'),
      code: wants.code && has(entry, 'otp'),
      own: entry.fields
        .map(({ name }) => name)
        .filter(name => name.startsWith(OWN))
        .filter(name => wants.names.includes(name.slice(OWN.length).trim().toLowerCase())),
    }
    const needsSecret = entry.fields.some(
      field => target.own.includes(field.name) && isSecret(field),
    )
    // The name alone is no secret.
    if (!target.password && !target.code && !needsSecret) {
      yield* deliver(entry, [], target)
      return { state: 'filled' } satisfies Filling
    }
    const found = yield* obtain(entry, hostOf(sender.origin), target, isApproval)
    if (found.is === 'locked') return { state: 'locked' } satisfies Filling
    if (found.is === 'asking') {
      const { title } = found.asking
      return { state: 'asking', title } satisfies Filling
    }
    yield* deliver(entry, found.values, target)
    return { state: 'filled' } satisfies Filling
  })

  const offerOf = (sender: Sender) => session.offers.find(offer => offer.tab === sender.tab)
  const dropOffer = (tab: number) =>
    keep({ offers: session.offers.filter(offer => offer.tab !== tab) })

  /** Offers to save what was typed, once the page had time to go on, and again on the page that follows. */
  const showOffer = (offer: Offer) =>
    Effect.gen(function* () {
      for (const pause of ['1500 millis', '2 seconds', '3 seconds', '4 seconds'] as const) {
        yield* Effect.sleep(pause)
        if (!session.offers.includes(offer)) return
        yield* Effect.tryPromise(() =>
          chrome.tabs.sendMessage<PageOrder>(
            offer.tab,
            {
              order: 'offer',
              host: hostOf(offer.origin),
              username: offer.username,
              is_change: offer.entry !== '',
            },
            { frameId: 0 },
          ),
        ).pipe(Effect.ignore)
      }
    })

  const submitted = Effect.fn('Hub.submitted')(function* (
    sender: Sender,
    typed: Readonly<{ username: string; password: string; is_new: boolean }>,
  ) {
    const logins = (yield* matchesOf(sender.origin)).flatMap(id => find(id) ?? [])
    const same = logins.filter(login => login.username === typed.username || typed.username === '')
    const login = same.length === 1 ? same[0] : undefined
    if (login !== undefined || same.length > 1) {
      // Without the saved password at hand, only a form for a new one says that it changed.
      const values =
        login === undefined
          ? undefined
          : session.keys === null
            ? yield* cached(login.id, ['password'])
            : (yield* core.call('entry.read', {
                id: login.id,
                names: has(login, 'password') ? ['password'] : [],
                keys: session.keys,
              })).values
      const saved = values === undefined ? undefined : (valueOf(values, 'password') ?? '')
      if (login === undefined || (saved === undefined ? !typed.is_new : saved === typed.password)) {
        return
      }
    }
    const offer: Offer = {
      tab: sender.tab,
      origin: sender.origin,
      username: typed.username,
      password: typed.password,
      entry: login?.id ?? '',
    }
    yield* keep({ offers: [...session.offers.filter(old => old.tab !== offer.tab), offer] })
    yield* showOffer(offer).pipe(Effect.forkIn(scope))
  })

  const askChange = Effect.fn('Hub.askChange')(function* (
    entry: Entry,
    fields: ReadonlyArray<Value>,
    site: string,
  ) {
    const { request } = yield* core.call('ask.write', { id: entry.id, fields, site })
    changes = { request, entry: entry.id, fields }
    const asking = yield* begin({
      want: 'write',
      entry: entry.id,
      names: [],
      title: entry.title,
      request,
      target: null,
      pin: '',
    })
    yield* approveOnMac(asking, true)
  })

  const add = Effect.fn('Hub.add')(function* (fields: ReadonlyArray<Value>) {
    yield* core.call('entry.save', { fields })
    yield* refresh
    yield* syncLater
  })

  const saveOffer = Effect.fn('Hub.saveOffer')(function* (sender: Sender) {
    const offer = offerOf(sender)
    if (offer === undefined) return
    yield* dropOffer(sender.tab)
    const entry = find(offer.entry)
    const host = hostOf(offer.origin)
    if (entry !== undefined) {
      return yield* askChange(entry, [{ name: 'password', value: offer.password }], host)
    }
    yield* add([
      { name: 'kind', value: 'login' },
      { name: 'title', value: host },
      { name: 'username', value: offer.username },
      { name: 'urls', value: offer.origin },
      { name: 'password', value: offer.password },
    ])
  })

  const cancel = keep({ asking: null })

  // ---- Passkeys ----

  const passkeysOf = Effect.fn('Hub.passkeysOf')(function* (origin: string, rp: string) {
    const { is_allowed } = yield* core.call('passkey.allowed', { rp, origin })
    const passkeys = (is_allowed ? entries : []).flatMap(({ id, title, fields }) =>
      fields.flatMap(({ name, open }) => {
        const note = name.startsWith(PASSKEY) ? passkeyNote(open) : undefined
        return note?.rp === rp
          ? [{ entry: id, credential: name.slice(PASSKEY.length), title, user: note.user }]
          : []
      }),
    )
    // Only a device that approves may change a login. Another one makes a login for it.
    const canChange = devices.some(({ is_this, is_approver }) => is_this && is_approver)
    const logins = (is_allowed && canChange ? yield* matchesOf(origin) : [])
      .flatMap(id => find(id) ?? [])
      .map(({ id, title, username }) => ({ id, title, username }))
    return { is_allowed, passkeys, logins } satisfies Passkeys
  })

  const makePasskey = Effect.fn('Hub.makePasskey')(function* (
    sender: Sender,
    ask: Extract<PageAsk, { page: 'passkey.make' }>,
  ) {
    const { rp, title, user, handle, challenge, entry } = ask
    const { is_allowed, logins } = yield* passkeysOf(sender.origin, rp)
    if (!is_allowed || (entry !== '' && !logins.some(({ id }) => id === entry))) {
      return yield* new CoreError({ message: 'This page may not do that' })
    }
    const passkey = yield* core.call('passkey.make', {
      rp,
      title,
      user,
      handle,
      ...(entry === '' ? undefined : { entry }),
    })
    yield* refresh
    yield* syncLater
    return {
      state: 'done',
      done: {
        is: 'made',
        credential: passkey.id,
        client_data: toText(clientData('webauthn.create', challenge, sender.origin)),
        auth_data: passkey.auth_data,
        attestation: passkey.attestation,
        public_key: passkey.public_key,
      },
    } satisfies PasskeyStep
  })

  const usePasskey = Effect.fn('Hub.usePasskey')(function* (
    sender: Sender,
    ask: Extract<PageAsk, { page: 'passkey' }>,
  ) {
    const { rp, challenge, credential, is_approval, is_waiting } = ask
    const { passkeys } = yield* passkeysOf(sender.origin, rp)
    const isOurs = passkeys.some(one => one.entry === ask.entry && one.credential === credential)
    const entry = isOurs ? find(ask.entry) : undefined
    if (entry === undefined) {
      return yield* new CoreError({ message: 'This passkey is for another website' })
    }
    const field = `${PASSKEY}${credential}`
    const { asking } = session
    const isAsked = asking?.entry === entry.id && asking.names.includes(field)
    if (is_waiting && session.keys === null && asking?.state !== 'approved') {
      if (isAsked && asking.state === 'waiting') return { state: 'asking' } satisfies PasskeyStep
      return yield* new CoreError({
        message: isAsked && asking.state === 'expired' ? 'Nobody answered' : 'Denied',
      })
    }
    const found = yield* obtain(entry, hostOf(sender.origin), null, is_approval, [field])
    if (found.is !== 'values') return { state: found.is } satisfies PasskeyStep
    const secret = valueOf(found.values, field)
    if (secret === undefined) return yield* new CoreError({ message: 'The passkey is gone' })
    const data = clientData('webauthn.get', challenge, sender.origin)
    const hash = yield* Effect.promise(() => crypto.subtle.digest('SHA-256', data))
    const used = yield* core.call('passkey.use', {
      secret,
      rp,
      client_hash: toText(new Uint8Array(hash)),
    })
    yield* use(entry.id)
    return {
      state: 'done',
      done: { is: 'used', credential, client_data: toText(data), ...used },
    } satisfies PasskeyStep
  })

  const page = Effect.fn('Hub.page')(function* (sender: Sender, ask: PageAsk) {
    if (status.stage !== 'ready') return { matches: [] } satisfies Matches
    switch (ask.page) {
      case 'matches': {
        const ids = new Set(yield* matchesOf(sender.origin))
        const matches = entries
          .filter(entry => ids.has(entry.id))
          .toSorted((one, other) => one.title.localeCompare(other.title))
          .map(({ id, title, username, added_by, urls }) => {
            const site = siteOf(urls)
            const icon = site === undefined ? undefined : icons.kept(site)
            return { id, title, username, added_by, icon }
          })
        return { matches } satisfies Matches
      }
      case 'fill':
        return yield* fill(sender, ask.id, ask.wants, ask.is_approval)
      case 'cancel':
        return yield* session.asking?.target?.document === sender.document ? cancel : Effect.void
      case 'generate':
        return yield* core.call('generate', { length: 20, has_numbers: true, has_symbols: true })
      case 'open':
        return yield* Effect.tryPromise(() => chrome.action.openPopup()).pipe(Effect.ignore)
      case 'submitted':
        return yield* submitted(sender, ask)
      case 'save':
        return yield* saveOffer(sender)
      case 'dismiss':
        return yield* dropOffer(sender.tab)
      case 'passkeys':
        return yield* passkeysOf(sender.origin, ask.rp)
      case 'passkey.make':
        return yield* makePasskey(sender, ask)
      case 'passkey':
        return yield* usePasskey(sender, ask)
    }
  })

  // ---- The popup ----

  const unlock = Effect.fn('Hub.unlock')(function* (pin: string) {
    const kept = Option.getOrUndefined(yield* store.pin)
    if (kept === undefined) return
    // Counted first, so that ending the browser does not give another try.
    const tries = kept.tries + 1
    yield* store.setPin({ ...kept, tries })
    const { is_right, keys } = yield* core.call('pin.open', { pin, locked: kept.locked })
    if (is_right && keys !== undefined) {
      yield* store.setPin({ ...kept, tries: 0 })
      return yield* keep({ keys })
    }
    if (tries < MAX_TRIES) {
      const left = MAX_TRIES - tries
      return yield* new CoreError({
        message: `Wrong PIN, ${left} ${left === 1 ? 'try' : 'tries'} left`,
      })
    }
    yield* store.setPin(null)
    return yield* new CoreError({ message: 'Five wrong PINs. The PIN was turned off' })
  })

  const turnOnPin = Effect.fn('Hub.turnOnPin')(function* (pin: string) {
    if (!/^\d{6}$/.test(pin)) return yield* new CoreError({ message: 'A PIN has 6 digits' })
    const { request } = yield* core.call('ask.vault')
    yield* begin({
      want: 'vault',
      entry: '',
      names: [],
      title: 'PIN',
      request,
      target: null,
      pin,
    })
  })

  const join = Effect.fn('Hub.join')(function* (url: string) {
    const name = yield* browserName
    const joining = yield* core.call('join.start', { url, name, kind: 'extension' })
    yield* wipe
    yield* keep({ joining })
    yield* refresh
  })

  /** Takes the vault to its end, whether the popup is open or not. */
  const take = Effect.gen(function* () {
    while (getting !== null) {
      const { is_done, progress } = yield* core.call('join.poll')
      if (is_done) {
        getting = null
        yield* keep({ joining: null })
        yield* refresh
        yield* listen
      } else if (progress !== undefined) getting = { progress, is_stuck: false }
    }
  }).pipe(
    Effect.catch(() =>
      Effect.sync(() => {
        if (getting !== null) getting = { ...getting, is_stuck: true }
      }),
    ),
  )

  const look = Effect.gen(function* () {
    if (status.stage !== 'joining') return
    if (getting === null && status.is_let_in !== true) {
      const { is_done, progress } = yield* core.call('join.poll')
      if (is_done) {
        yield* keep({ joining: null })
        yield* refresh
        return yield* listen
      }
      if (progress === undefined) return
      getting = { progress, is_stuck: true }
    }
    // It goes on after a failure, or after Chrome ended the background.
    getting ??= { progress: { done: 0, total: 0 }, is_stuck: true }
    if (!getting.is_stuck) return
    getting = { ...getting, is_stuck: false }
    yield* take.pipe(Effect.forkIn(scope))
  })

  const read = Effect.fn('Hub.read')(function* (
    id: string,
    name: string,
    host: string,
    isApproval: boolean,
    isRaw: boolean,
  ) {
    const entry = find(id)
    if (entry === undefined) return null
    const found = yield* obtain(entry, host, null, isApproval)
    if (found.is !== 'values') return null
    const value = valueOf(found.values, name) ?? null
    yield* use(id)
    return name === 'otp' && value !== null && !isRaw ? yield* codeOf(value) : value
  })

  const download = Effect.fn('Hub.download')(function* (
    id: string,
    file: string,
    host: string,
    isApproval: boolean,
  ) {
    const entry = find(id)
    if (entry === undefined) return null
    const field = `file:${file}`
    const found = yield* obtain(entry, host, null, isApproval, [field])
    if (found.is !== 'values') return null
    const key = valueOf(found.values, field)
    if (key === undefined) return yield* new CoreError({ message: 'The file is gone' })
    const content = yield* core.download({ id, file, key })
    yield* use(id)
    return yield* Effect.promise(() => toBase64(content))
  })

  const forget = Effect.gen(function* () {
    yield* core.call('forget')
    yield* wipe
    yield* refresh
  })

  const answer = Effect.fn('Hub.answer')(function* (ask: PopupAsk, host: string) {
    switch (ask.ask) {
      case 'open':
        // What ended before is no news anymore.
        if (session.asking !== null && session.asking.state !== 'waiting') yield* cancel
        yield* look
        yield* syncLater
        yield* findIcons.pipe(Effect.forkIn(scope))
        return null
      case 'look':
        yield* look
        return null
      case 'join':
        yield* join(ask.url)
        return null
      case 'forget':
        yield* forget
        return null
      case 'cancel':
        yield* cancel
        return null
      case 'lock':
        yield* keep({ keys: null })
        return null
      case 'unpin':
        yield* store.setPin(null)
        yield* keep({ keys: null })
        return null
      case 'unlock':
        yield* unlock(ask.pin)
        return null
      case 'pin':
        yield* turnOnPin(ask.pin)
        return null
      case 'read':
        return yield* read(ask.id, ask.name, host, ask.is_approval, ask.is_raw)
      case 'file':
        return yield* download(ask.id, ask.file, host, ask.is_approval)
      case 'code': {
        const { code, seconds_left } = yield* core.call('otp.code', { address: ask.address })
        return `${code} ${seconds_left}`
      }
      case 'sync':
        yield* sync
        yield* refresh
        return null
      case 'end-session':
      case 'requests': {
        const ending = ask.ask === 'end-session' ? ask.id : ''
        const manage = yield* core.call('session.manage', { end: ending })
        const active = yield* manageSessions(manage).pipe(
          Effect.catch(() =>
            ending === ''
              ? Effect.succeed([])
              : Effect.fail(
                  new CoreError({ message: 'Could not end the session. Check Inkan on your Mac.' }),
                ),
          ),
        )
        const { waiting, past } = yield* core.call('requests')
        requests = [...waiting, ...active, ...past]
        return null
      }
      case 'generate': {
        const { ask: _, page: _page, ...options } = ask
        return (yield* core.call('generate', options)).password
      }
      case 'passphrase': {
        const { ask: _, page: _page, ...options } = ask
        return (yield* core.call('passphrase', options)).password
      }
      case 'keep':
        yield* core.call('generator.keep', { password: ask.password })
        made = (yield* core.call('generator.history')).items
        return null
      case 'clear':
        yield* core.call('generator.clear')
        made = []
        return null
      case 'reveal': {
        const { keys } = session
        if (keys === null) return null
        return (yield* core.call('generator.reveal', { id: ask.id, keys })).password
      }
      case 'add':
        yield* add(ask.fields)
        return null
      case 'change': {
        const entry = find(ask.id)
        if (entry !== undefined) yield* askChange(entry, ask.fields, host)
        return null
      }
    }
  })

  const popup = Effect.fn('Hub.popup')(function* (ask: PopupAsk) {
    const origin = website(ask.page)
    const host = origin === undefined ? '' : hostOf(origin)
    const done = yield* answer(ask, host).pipe(
      Effect.match({
        onSuccess: value => ({ value, error: null }),
        onFailure: ({ message }) => ({ value: null, error: message }),
      }),
    )
    const isPinSet = Option.isSome(yield* store.pin)
    const matches =
      origin === undefined || status.stage !== 'ready'
        ? []
        : yield* matchesOf(origin).pipe(Effect.orElseSucceed(() => []))
    const asking = session.asking
    return {
      ...done,
      stage: status.stage,
      name: status.name ?? '',
      server: status.url ?? '',
      host,
      joining: session.joining,
      getting,
      is_offline: isOffline,
      has_newer: status.has_newer,
      entries: [...entries, ...trashed],
      devices,
      requests,
      matches,
      made,
      pin: !isPinSet ? 'off' : session.keys === null ? 'locked' : 'open',
      asking:
        asking === null ? null : { want: asking.want, title: asking.title, state: asking.state },
    } satisfies View
  })

  // ---- The browser ----

  /** Fills the first login for a page, as if its menu was used. */
  const shortcut = Effect.fn('Hub.shortcut')(function* (tab: number, address: string) {
    const origin = website(address)
    if (origin === undefined || status.stage !== 'ready') return
    const ids = yield* matchesOf(origin)
    const [first] = entries
      .filter(entry => ids.includes(entry.id))
      .toSorted((one, other) => one.title.localeCompare(other.title))
    if (first === undefined) return
    yield* Effect.tryPromise(() =>
      chrome.tabs.sendMessage<PageOrder>(
        tab,
        { order: 'choose', id: first.id, is_approval: false },
        { frameId: 0 },
      ),
    )
  })

  /** Shows on the extension's icon how many logins there are for a page. */
  const count = Effect.fn('Hub.count')(function* (tabId: number, address: string) {
    const origin = website(address)
    const found =
      origin === undefined || status.stage !== 'ready' ? 0 : (yield* matchesOf(origin)).length
    yield* Effect.tryPromise(() =>
      chrome.action.setBadgeText({ tabId, text: found === 0 ? '' : String(found) }),
    )
  })

  // ---- Now and then ----

  const tick = Effect.gen(function* () {
    if (status.stage !== 'ready') return
    yield* listen
    yield* tidy
    yield* lookAtRequest
  })

  yield* refresh.pipe(Effect.ignore)
  yield* syncLater
  yield* listen
  return {
    page,
    popup,
    tick,
    sync: syncLater,
    lock: keep({ keys: null }),
    closed: dropOffer,
    shortcut,
    count,
  }
})

export type Hub = Effect.Success<typeof makeHub>
