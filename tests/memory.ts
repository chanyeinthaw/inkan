/** What `apps/extension/src/core/database.ts` keeps in IndexedDB, in memory. */
import type { Paper, PaperSwap, Row } from '../apps/extension/src/core/database.ts'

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
export async function swap({
  gone,
  rows: more,
  forget,
}: Readonly<{ gone: ReadonlyArray<string>; rows: ReadonlyArray<Row>; forget: string }>) {
  all = all.filter(({ id }) => !gone.includes(id))
  await put(more)
  notes.delete(forget)
}
export const note = async (key: string) => notes.get(key)
export async function setNote({ key, value }: { key: string; value: string }) {
  notes.set(key, value)
}

const desk = new Map<string, Paper>()
let rev = 0
const keyOf = ({ kind, id }: Pick<Paper, 'kind' | 'id'>) => `${kind} ${id}`

export async function putPaper({ kind, id, at, text }: Omit<Paper, 'rev'>) {
  rev = Math.max(Date.now(), rev + 1)
  desk.set(keyOf({ kind, id }), { kind, id, at, rev, text })
}
export async function swapPaper({ before, ...changed }: PaperSwap) {
  const isSame = (desk.get(keyOf(changed))?.text ?? null) === (before ?? null)
  if (isSame) await putPaper(changed)
  return isSame
}
export const paper = async (which: Pick<Paper, 'kind' | 'id'>) => desk.get(keyOf(which))?.text
export const papers = async ({
  kind,
  start,
  before = Infinity,
  limit = Infinity,
}: Readonly<{ kind: string; start: string; before?: number; limit?: number }>) =>
  [...desk.values()]
    .filter(one => one.kind === kind && one.id.startsWith(start) && one.at < before)
    .toSorted((one, other) => other.at - one.at)
    .slice(0, limit)
    .map(({ text }) => text)
export const changedPapers = async (after: Readonly<{ rev: number; limit: number }>) =>
  [...desk.values()]
    .filter(one => one.rev > after.rev && (one.kind === 'request' || one.kind === 'seen'))
    .toSorted((one, other) => one.rev - other.rev)
    .slice(0, after.limit)
export const removePaper = async (which: Pick<Paper, 'kind' | 'id'>) =>
  void desk.delete(keyOf(which))
export async function sweepPapers({ kind, at }: Pick<Paper, 'kind' | 'at'>) {
  for (const old of desk.values()) if (old.kind === kind && old.at < at) desk.delete(keyOf(old))
}

const blobs = new Map<string, Uint8Array<ArrayBuffer>>()
export const blob = async (id: string) => blobs.get(id)
export const putBlob = async (id: string, bytes: Uint8Array<ArrayBuffer>) =>
  void blobs.set(id, bytes)
export const clearBlobs = async () => blobs.clear()
