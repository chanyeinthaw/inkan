/** What `apps/extension/src/core/database.ts` keeps in IndexedDB, in memory. */
import type { Row } from '../apps/extension/src/core/database.ts'

let all: ReadonlyArray<Row & { settled: boolean }> = []
const notes = new Map<string, string>()

export const rows = async () => [
  ...all.filter(({ seq }) => seq > 0).toSorted((one, other) => one.seq - other.seq),
  ...all.filter(({ seq }) => seq === 0),
]
export const row = async (id: string) => all.find(kept => kept.id === id)
export const isSettled = async (id: string) => all.find(kept => kept.id === id)?.settled ?? false
export async function put(more: ReadonlyArray<Row>) {
  for (const given of more) {
    const old = all.find(({ id }) => id === given.id)
    const seq = given.seq || (old?.seq ?? 0)
    const next = { ...given, seq, settled: seq > 0 || (old?.settled ?? false) }
    all = old ? all.map(kept => (kept === old ? next : kept)) : [...all, next]
  }
}
export async function remove(ids: ReadonlyArray<string>) {
  all = all.filter(({ id }) => !ids.includes(id))
}
export async function renumber() {
  all = all.map(({ id, text, sig, settled }) => ({ id, text, sig, settled, seq: 0 }))
}
export const note = async (key: string) => notes.get(key)
export async function setNote({ key, value }: { key: string; value: string }) {
  notes.set(key, value)
}
