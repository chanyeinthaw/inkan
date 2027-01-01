/** Runs the core, which is Blood and Rust in one WebAssembly module. `core/module.blood` is its other side. */
import { Schema } from 'effect'
import type { Value } from './core.ts'
import * as database from './database.ts'
import { callServer } from './socket.ts'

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
export type Reply = Readonly<{
  isRefused: boolean
  text: string
  /** What a download is for. */
  file: Uint8Array<ArrayBuffer> | undefined
}>

const json = <S extends Schema.ConstraintDecoder<unknown>>(schema: S) =>
  Schema.decodeUnknownSync(Schema.fromJsonString(schema))

const readText = json(Schema.String)
const readIds = json(Schema.Array(Schema.String))
const readRows = json(
  Schema.Array(
    Schema.Struct({
      id: Schema.String,
      text: Schema.String,
      sig: Schema.String,
    }),
  ),
)
const readNote = json(Schema.Struct({ key: Schema.String, value: Schema.String }))
const readCall = json(
  Schema.Struct({
    url: Schema.String,
    name: Schema.String,
    token: Schema.String,
    body: Schema.String,
    ms: Schema.Finite,
  }),
)

/** An answer of the server as the module reads it: the status in four bytes, little endian, and the body. */
async function callWire(input: string) {
  const { url, name, token, body, ms } = readCall(input)
  const answer = await callServer(url, name, token, body, ms)
  const packed = new Uint8Array(4 + answer.body.length)
  new DataView(packed.buffer).setUint32(0, answer.status, true)
  packed.set(answer.body, 4)
  return packed
}

/** What the module may ask for besides its call. */
const services = new Map<string, (input: string) => Promise<unknown>>([
  ['log.rows', () => database.rows()],
  ['log.get', input => database.row(readText(input))],
  ['log.last', () => database.last()],
  ['log.unsent', () => database.unsent()],
  ['log.put', input => database.put(readRows(input))],
  ['log.remove', input => database.remove(readIds(input))],
  ['log.settle', input => database.settle(readIds(input))],
  ['note.get', input => database.note(readText(input))],
  ['note.set', input => database.setNote(readNote(input))],
])

const encoder = new TextEncoder()
const decoder = new TextDecoder()

/** A fresh module, which can do one call at a time. After a trap it is of no use anymore. */
async function start(): Promise<(name: string, input: Input) => Promise<Reply>> {
  let call = ''
  let reply: Reply | undefined
  let file: Reply['file']
  /** What `inkan_browser_take` gives next. */
  let said = new Uint8Array()
  let memory: WebAssembly.Memory | undefined

  const bytes = (at: number, length: number) =>
    new Uint8Array(memory?.buffer ?? new ArrayBuffer(0), at >>> 0, length >>> 0)

  const answer = async (what: string, sent: Uint8Array): Promise<string | Uint8Array> => {
    if (what === 'file') {
      // The module's memory goes on to other uses.
      file = new Uint8Array(sent)
      return ''
    }
    if (what === 'call') return call
    const input = decoder.decode(sent)
    if (what === 'wire') return callWire(input)
    if (what === 'reply' || what === 'refuse') {
      reply = { isRefused: what === 'refuse', text: input, file }
      return ''
    }
    return JSON.stringify((await services.get(what)?.(input)) ?? null)
  }

  const ask = async (whatAt = 0, whatLength = 0, inputAt = 0, inputLength = 0) => {
    const what = decoder.decode(bytes(whatAt, whatLength))
    const [status, done] = await answer(what, bytes(inputAt, inputLength)).then(
      (given): [number, string | Uint8Array] => [0, given],
      (error: unknown): [number, string] => [1, error instanceof Error ? error.message : what],
    )
    const body = typeof done === 'string' ? encoder.encode(done) : done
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
    file = undefined
    await enter()
    if (reply === undefined) throw new Error('The core gave no answer')
    return reply
  }
}

/** Does calls, one at a time: the caller sees to it that there is never a second at the same time. */
export function makeRun() {
  let module: ReturnType<typeof start> | undefined
  return async (name: string, input: Input): Promise<Reply> => {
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
}
