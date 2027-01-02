/** The device's log, notes, requests and files in IndexedDB. `core/log.blood` and `core/desk.blood` ask for these. */

/** One signed item. */
export interface Row {
  readonly id: string
  readonly text: string
  readonly sig: string
}

interface Kept extends Row {
  /** The order in which items came. */
  readonly place: number
  /** Whether another device has it. */
  readonly settled: boolean
}

interface Note {
  readonly key: string
  readonly value: string
}

const done = <T>(request: IDBRequest<T>) =>
  new Promise<T>((resolve, reject) => {
    request.addEventListener('success', () => resolve(request.result))
    request.addEventListener('error', () => reject(request.error ?? new Error('storage failed')))
  })

/** A request, something that was opened, or what the engine keeps for itself. */
export interface Paper {
  readonly kind: string
  readonly id: string
  readonly at: number
  /** Counts up with every change, and is never less than the time. */
  readonly rev: number
  readonly text: string
}

const open = () => {
  const request = indexedDB.open('inkan', 2)
  request.addEventListener('upgradeneeded', ({ oldVersion }) => {
    const { result } = request
    if (oldVersion < 1) {
      const log = result.createObjectStore('log', { keyPath: 'place', autoIncrement: true })
      log.createIndex('id', 'id', { unique: true })
      result.createObjectStore('notes', { keyPath: 'key' })
    }
    result.createObjectStore('desk', { keyPath: ['kind', 'id'] }).createIndex('rev', 'rev')
    result.createObjectStore('blobs')
  })
  return done(request)
}

let database: Promise<IDBDatabase> | undefined

type Name = 'log' | 'notes' | 'desk' | 'blobs'

/** Runs `work` in one transaction, which ends with all of its changes or none. `others` are more stores that it uses. */
async function within<T>(
  name: Name,
  mode: IDBTransactionMode,
  work: (store: IDBObjectStore) => Promise<T>,
  others: ReadonlyArray<Name> = [],
): Promise<T> {
  database ??= open()
  const transaction = (await database).transaction([name, ...others], mode)
  const ended = new Promise<void>((resolve, reject) => {
    transaction.addEventListener('complete', () => resolve())
    transaction.addEventListener('abort', () =>
      reject(transaction.error ?? new Error('storage failed')),
    )
  })
  const [result] = await Promise.all([work(transaction.objectStore(name)), ended])
  return result
}

const find = (store: IDBObjectStore, id: string): Promise<Kept | undefined> =>
  done(store.index('id').get(id))

/** In the order they came. */
export const rows = (): Promise<ReadonlyArray<Kept>> =>
  within('log', 'readonly', store => done(store.getAll()))

export const row = (id: string) => within('log', 'readonly', store => find(store, id))

/** The newest place, or 0. */
export const last = () =>
  within('log', 'readonly', async store => {
    const newest = await done(store.openKeyCursor(null, 'prev'))
    return typeof newest?.key === 'number' ? newest.key : 0
  })

export const unsent = async () => (await rows()).filter(kept => !kept.settled)

const add = (store: IDBObjectStore, added: ReadonlyArray<Row>) =>
  Promise.all(
    added.map(async ({ id, text, sig }) => {
      if (!(await find(store, id))) await done(store.add({ id, text, sig, settled: false }))
    }),
  )

/** Adds the rows that are not there. */
export const put = (added: ReadonlyArray<Row>) =>
  within('log', 'readwrite', async store => {
    await add(store, added)
  })

export const settle = (ids: ReadonlyArray<string>) =>
  within('log', 'readwrite', async store => {
    await Promise.all(
      ids.map(async id => {
        const kept = await find(store, id)
        if (kept && !kept.settled) await done(store.put({ ...kept, settled: true }))
      }),
    )
  })

/** Takes rows out and adds others, which get places that none had before. `forget` is a note to drop, or empty. */
export const swap = ({
  gone,
  rows: added,
  forget,
}: Readonly<{ gone: ReadonlyArray<string>; rows: ReadonlyArray<Row>; forget: string }>) =>
  within(
    'log',
    'readwrite',
    async store => {
      await Promise.all(
        gone.map(async id => {
          const place = await done(store.index('id').getKey(id))
          if (place !== undefined) await done(store.delete(place))
        }),
      )
      await add(store, added)
      if (forget) await done(store.transaction.objectStore('notes').delete(forget))
    },
    ['notes'],
  )

export const note = async (key: string): Promise<string | undefined> => {
  const found: Note | undefined = await within('notes', 'readonly', store => done(store.get(key)))
  return found?.value
}

export const setNote = (changed: Note) =>
  within('notes', 'readwrite', async store => {
    await done(store.put(changed))
  })

// ---- Requests ----

/** All of a kind whose id starts with `start`. */
const allOf = (kind: string, start = '') =>
  IDBKeyRange.bound([kind, start], [kind, `${start}\uffff`])

const write = async (store: IDBObjectStore, { kind, id, at, text }: Omit<Paper, 'rev'>) => {
  const newest = await done(store.index('rev').openKeyCursor(null, 'prev'))
  const rev = Math.max(Date.now(), typeof newest?.key === 'number' ? newest.key + 1 : 0)
  await done(store.put({ kind, id, at, rev, text } satisfies Paper))
}

export const putPaper = (changed: Omit<Paper, 'rev'>) =>
  within('desk', 'readwrite', store => write(store, changed))

/** What was there when a paper was read, which is nothing for a new one. */
export type PaperSwap = Omit<Paper, 'rev'> & { readonly before?: string | null | undefined }

/** Puts a paper only while `before` is what is there. Answers whether it was. */
export const swapPaper = ({ before, ...changed }: PaperSwap) =>
  within('desk', 'readwrite', async store => {
    const found: Paper | undefined = await done(store.get([changed.kind, changed.id]))
    const isSame = (found?.text ?? null) === (before ?? null)
    if (isSame) await write(store, changed)
    return isSame
  })

export const paper = async ({ kind, id }: Pick<Paper, 'kind' | 'id'>) => {
  const found: Paper | undefined = await within('desk', 'readonly', store =>
    done(store.get([kind, id])),
  )
  return found?.text
}

/** The latest first. */
export async function papers({
  kind,
  start,
  before = Infinity,
  limit = Infinity,
}: Readonly<{ kind: string; start: string; before?: number; limit?: number }>) {
  const found: ReadonlyArray<Paper> = await within('desk', 'readonly', store =>
    done(store.getAll(allOf(kind, start))),
  )
  return found
    .filter(({ at }) => at < before)
    .toSorted((one, other) => other.at - one.at)
    .slice(0, limit)
    .map(({ text }) => text)
}

/** Requests and what was opened, which go to other devices, in the order of their changes. */
export async function changedPapers({ rev, limit }: Readonly<{ rev: number; limit: number }>) {
  const found: ReadonlyArray<Paper> = await within('desk', 'readonly', store =>
    done(store.index('rev').getAll(IDBKeyRange.lowerBound(rev, true))),
  )
  return found.filter(({ kind }) => kind === 'request' || kind === 'seen').slice(0, limit)
}

export const removePaper = ({ kind, id }: Pick<Paper, 'kind' | 'id'>) =>
  within('desk', 'readwrite', async store => {
    await done(store.delete([kind, id]))
  })

export const sweepPapers = ({ kind, at }: Pick<Paper, 'kind' | 'at'>) =>
  within('desk', 'readwrite', async store => {
    const all: ReadonlyArray<Paper> = await done(store.getAll(allOf(kind)))
    await Promise.all(
      all.filter(old => old.at < at).map(async old => done(store.delete([old.kind, old.id]))),
    )
  })

// ---- Files ----

export const blob = (id: string): Promise<Uint8Array<ArrayBuffer> | undefined> =>
  within('blobs', 'readonly', store => done(store.get(id)))

export const putBlob = (id: string, bytes: Uint8Array<ArrayBuffer>) =>
  within('blobs', 'readwrite', async store => {
    await done(store.put(bytes, id))
  })

export const clearBlobs = () =>
  within('blobs', 'readwrite', async store => {
    await done(store.clear())
  })
