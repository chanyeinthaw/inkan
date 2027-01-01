/** The device's log and notes in IndexedDB. `core/log.blood` asks for these. */

/** One signed item. */
export interface Row {
  readonly id: string
  readonly text: string
  readonly sig: string
}

interface Kept extends Row {
  /** The order in which items came. */
  readonly place: number
  /** Whether a meeting point has it. */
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

/** Adds the rows that are not there. */
export const put = (added: ReadonlyArray<Row>) =>
  within('log', 'readwrite', async store => {
    await Promise.all(
      added.map(async ({ id, text, sig }) => {
        if (!(await find(store, id))) await done(store.add({ id, text, sig, settled: false }))
      }),
    )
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

export const remove = (ids: ReadonlyArray<string>) =>
  within('log', 'readwrite', async store => {
    await Promise.all(
      ids.map(async id => {
        const place = await done(store.index('id').getKey(id))
        if (place !== undefined) await done(store.delete(place))
      }),
    )
  })

export const note = async (key: string): Promise<string | undefined> => {
  const found: Note | undefined = await within('notes', 'readonly', store => done(store.get(key)))
  return found?.value
}

export const setNote = (changed: Note) =>
  within('notes', 'readwrite', async store => {
    await done(store.put(changed))
  })
