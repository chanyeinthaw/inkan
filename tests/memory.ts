/** What `apps/extension/src/core/database.ts` keeps in IndexedDB, in memory. */
import type { Row } from '../apps/extension/src/core/database.ts'

let all: ReadonlyArray<Row & { place: number; settled: boolean }> = []
let place = 0
const notes = new Map<string, string>()

export const rows = async () => all
export const row = async (id: string) => all.find(kept => kept.id === id)
export const last = async () => all.at(-1)?.place ?? 0
export const unsent = async () => all.filter(({ settled }) => !settled)
export async function put(more: ReadonlyArray<Row>) {
  const added = more.filter(({ id }) => !all.some(kept => kept.id === id))
  all = [
    ...all,
    ...added.map(({ id, text, sig }) => ({ id, text, sig, place: ++place, settled: false })),
  ]
}
export async function settle(ids: ReadonlyArray<string>) {
  all = all.map(kept => (ids.includes(kept.id) ? { ...kept, settled: true } : kept))
}
export async function remove(ids: ReadonlyArray<string>) {
  all = all.filter(({ id }) => !ids.includes(id))
}
export const note = async (key: string) => notes.get(key)
export async function setNote({ key, value }: { key: string; value: string }) {
  notes.set(key, value)
}
