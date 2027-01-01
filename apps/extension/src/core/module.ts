/** Runs the core, which is Blood and Rust in one WebAssembly module. `core/module.blood` is its other side. */
import { Schema } from 'effect'
import type { Value } from './core.ts'
import * as database from './database.ts'

export type Input = Readonly<
  Record<
    string,
    | string
    | number
    | boolean
    | ReadonlyArray<string>
    | ReadonlyArray<Value>
    | Readonly<{ text: string; sig: string }>
  >
>
export type Reply = Readonly<{ isRefused: boolean; text: string }>

const json = <S extends Schema.ConstraintDecoder<unknown>>(schema: S) =>
  Schema.decodeUnknownSync(Schema.fromJsonString(schema))

const readText = json(Schema.String)
const readIds = json(Schema.Array(Schema.String))
const readRows = json(
  Schema.Array(
    Schema.Struct({
      seq: Schema.Finite,
      id: Schema.String,
      text: Schema.String,
      sig: Schema.String,
    }),
  ),
)
const readNote = json(Schema.Struct({ key: Schema.String, value: Schema.String }))
const readRequest = json(
  Schema.Struct({
    method: Schema.String,
    url: Schema.String,
    headers: Schema.Array(Schema.Struct({ name: Schema.String, value: Schema.String })),
    body: Schema.String,
    timeout_ms: Schema.Finite,
  }),
)

async function send(input: string) {
  const { method, url, headers, body, timeout_ms } = readRequest(input)
  const answer = await fetch(url, {
    method,
    headers: headers.map(({ name, value }): [string, string] => [name, value]),
    body,
    cache: 'no-store',
    credentials: 'omit',
    redirect: 'manual',
    signal: AbortSignal.timeout(timeout_ms),
  })
  return { status: answer.status, body: await answer.text() }
}

/** What the module may ask for besides its call. */
const services = new Map<string, (input: string) => Promise<unknown>>([
  ['fetch', send],
  ['log.rows', () => database.rows()],
  ['log.get', input => database.row(readText(input))],
  ['log.is_settled', input => database.isSettled(readText(input))],
  ['log.put', input => database.put(readRows(input))],
  ['log.remove', input => database.remove(readIds(input))],
  ['log.renumber', () => database.renumber()],
  ['note.get', input => database.note(readText(input))],
  ['note.set', input => database.setNote(readNote(input))],
])

const encoder = new TextEncoder()
const decoder = new TextDecoder()

/** A fresh module, which can do one call at a time. After a trap it is of no use anymore. */
async function start(): Promise<(name: string, input: Input) => Promise<Reply>> {
  let call = ''
  let reply: Reply | undefined
  /** What `inkan_browser_take` gives next. */
  let said = new Uint8Array()
  let memory: WebAssembly.Memory | undefined

  const bytes = (at: number, length: number) =>
    new Uint8Array(memory?.buffer ?? new ArrayBuffer(0), at >>> 0, length >>> 0)

  const answer = async (what: string, input: string): Promise<string> => {
    if (what === 'call') return call
    if (what === 'reply' || what === 'refuse') {
      reply = { isRefused: what === 'refuse', text: input }
      return ''
    }
    return JSON.stringify((await services.get(what)?.(input)) ?? null)
  }

  const ask = async (whatAt = 0, whatLength = 0, inputAt = 0, inputLength = 0) => {
    const what = decoder.decode(bytes(whatAt, whatLength))
    const input = decoder.decode(bytes(inputAt, inputLength))
    const [status, text] = await answer(what, input).then(
      (done): [number, string] => [0, done],
      (error: unknown): [number, string] => [1, error instanceof Error ? error.message : what],
    )
    const body = encoder.encode(text)
    said = new Uint8Array(body.length + 1)
    said[0] = status
    said.set(body, 1)
    return said.length
  }

  const { instance } = await WebAssembly.instantiateStreaming(fetch('inkan_core.wasm'), {
    env: {
      inkan_browser_ask: new WebAssembly.Suspending(ask),
      inkan_browser_take: (at: number, length: number) => bytes(at, length).set(said),
      inkan_browser_random: (at: number, length: number) => {
        crypto.getRandomValues(bytes(at, length))
      },
      inkan_browser_now: () => Date.now(),
    },
  })
  const { memory: shared, inkan_run: entry, __wasm_call_ctors: prepare } = instance.exports
  if (!(shared instanceof WebAssembly.Memory) || typeof entry !== 'function') {
    throw new Error('The core is damaged')
  }
  memory = shared
  if (typeof prepare === 'function') prepare()
  const enter = WebAssembly.promising(entry)

  return async (name, input) => {
    call = JSON.stringify({ name, input: JSON.stringify(input) })
    reply = undefined
    await enter()
    if (reply === undefined) throw new Error('The core gave no answer')
    return reply
  }
}

let module: ReturnType<typeof start> | undefined

/** Does one call. The caller sees to it that there is never a second at the same time. */
export async function run(name: string, input: Input): Promise<Reply> {
  module ??= start()
  try {
    return await (
      await module
    )(name, input)
  } catch (error) {
    module = undefined
    throw error
  }
}
