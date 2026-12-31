/** The device's log and notes in IndexedDB. `core/log.blood` asks for these. */

/** One signed item. `seq` is the primary's number for it, or 0. */
export interface Row {
  readonly seq: number
  readonly id: string
  readonly text: string
  readonly sig: string
}

interface Kept extends Row {
  /** The order in which items were written. */
  readonly place?: number
  /** Whether a primary ever numbered it. */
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

const open = () => {
  const request = indexedDB.open('inkan', 1)
  request.addEventListener('upgradeneeded', () => {
    const log = request.result.createObjectStore('log', { keyPath: 'place', autoIncrement: true })
    log.createIndex('id', 'id', { unique: true })
    request.result.createObjectStore('notes', { keyPath: 'key' })
  })
  return done(request)
}

let database: Promise<IDBDatabase> | undefined

/** Runs `work` in one transaction, which ends with all of its changes or none. */
async function within<T>(
  name: 'log' | 'notes',
  mode: IDBTransactionMode,
  work: (store: IDBObjectStore) => Promise<T>,
): Promise<T> {
  database ??= open()
  const transaction = (await database).transaction(name, mode)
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

/** Those with a number in its order, then the others as they were written. */
export const rows = async (): Promise<ReadonlyArray<Row>> => {
  const all: Array<Kept> = await within('log', 'readonly', store => done(store.getAll()))
  return [
    ...all.filter(row => row.seq > 0).toSorted((a, b) => a.seq - b.seq),
    ...all.filter(row => row.seq === 0),
  ]
}

export const row = (id: string) => within('log', 'readonly', store => find(store, id))

export const isSettled = async (id: string) =>
  (await within('log', 'readonly', store => find(store, id)))?.settled === true

/** Adds rows, or numbers those that are there. */
export const put = (added: ReadonlyArray<Row>) =>
  within('log', 'readwrite', async store => {
    await Promise.all(
      added.map(async next => {
        const kept = await find(store, next.id)
        const seq = next.seq || (kept?.seq ?? 0)
        await done(store.put({ ...next, ...kept, seq, settled: seq > 0 || kept?.settled === true }))
      }),
    )
  })

export const remove = (ids: ReadonlyArray<string>) =>
  within('log', 'readwrite', async store => {
    await Promise.all(
      ids.map(async id => {
        const place = await done(store.index('id').getKey(id))
        if (place !== undefined) await done(store.delete(place))
      }),
    )
  })

/** Forgets all numbers, but not that there were some. */
export const renumber = () =>
  within('log', 'readwrite', async store => {
    const all: Array<Kept> = await done(store.getAll())
    await Promise.all(all.map(kept => done(store.put({ ...kept, seq: 0 }))))
  })

export const note = async (key: string): Promise<string | undefined> => {
  const found: Note | undefined = await within('notes', 'readonly', store => done(store.get(key)))
  return found?.value
}

export const setNote = (changed: Note) =>
  within('notes', 'readwrite', async store => {
    await done(store.put(changed))
  })
