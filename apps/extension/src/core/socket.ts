/**
 * Calls to a primary over one WebSocket for each address. The first call opens it, and the next one opens it again
 * after it broke. `native/src/socket.rs` does the same for native programs and describes the messages.
 */
import { log } from './log.ts'

/** How often the server hears from a browser, which cannot ping. It also keeps Chrome from ending the background. */
const BEAT_MS = 20_000
/** Without a word for this long a link is dead, as after sleep. */
const DEAD_MS = 45_000
const CONNECT_MS = 15_000

export type Answer = Readonly<{ status: number; body: Uint8Array<ArrayBuffer> }>
type Waiting = Readonly<{
  resolve: (answer: Answer) => void
  reject: (error: Error) => void
  /** A file is one long message, and nothing else is heard until it is here. */
  isFile: boolean
}>
type Link = Readonly<{
  send: (name: string, token: string, body: string, waiting: Waiting) => () => void
  isAlive: () => boolean
}>

const encoder = new TextEncoder()

const links = new Map<string, Promise<Link>>()

/** `[number: u32][head length: u32][head as JSON][body]`, little endian. */
function pack(number: number, name: string, token: string, body: string) {
  const head = encoder.encode(JSON.stringify({ call: name, token }))
  const text = encoder.encode(body)
  const message = new Uint8Array(8 + head.length + text.length)
  const view = new DataView(message.buffer)
  view.setUint32(0, number, true)
  view.setUint32(4, head.length, true)
  message.set(head, 8)
  message.set(text, 8 + head.length)
  return message
}

const open = (url: string, onEnd: () => void) =>
  new Promise<Link>((resolve, reject) => {
    // `http` becomes `ws`, and `https` becomes `wss`.
    const socket = new WebSocket(`${url.replace('http', 'ws')}/socket`)
    socket.binaryType = 'arraybuffer'
    const waiting = new Map<number, Waiting>()
    let next = 1
    let heard = Date.now()
    // A file that does not come ends by its own time limit.
    const isAlive = () =>
      socket.readyState === WebSocket.OPEN &&
      (Date.now() - heard < DEAD_MS || [...waiting.values()].some(({ isFile }) => isFile))

    const end = () => {
      clearTimeout(late)
      clearInterval(beat)
      onEnd()
      const error = new Error('The connection ended')
      reject(error)
      for (const call of waiting.values()) call.reject(error)
      waiting.clear()
      socket.close()
    }
    const late = setTimeout(end, CONNECT_MS)
    const beat = setInterval(() => {
      if (socket.readyState !== WebSocket.OPEN) return
      if (isAlive()) socket.send(pack(0, '', '', ''))
      else end()
    }, BEAT_MS)

    socket.addEventListener('close', end)
    socket.addEventListener('message', ({ data }) => {
      heard = Date.now()
      if (!(data instanceof ArrayBuffer) || data.byteLength < 8) return
      const view = new DataView(data)
      const number = view.getUint32(0, true)
      waiting.get(number)?.resolve({
        status: view.getUint32(4, true),
        body: new Uint8Array(data, 8),
      })
      waiting.delete(number)
    })
    socket.addEventListener('open', () => {
      clearTimeout(late)
      heard = Date.now()
      resolve({
        send: (name, token, body, call) => {
          const number = next++
          waiting.set(number, call)
          socket.send(pack(number, name, token, body))
          return () => waiting.delete(number)
        },
        isAlive,
      })
    })
  })

async function linkTo(url: string): Promise<Link> {
  const kept = links.get(url)
  if (kept && (await kept).isAlive()) return kept
  // Another call may have opened a new one meanwhile.
  if (links.get(url) !== kept) return linkTo(url)
  const opening = open(url, () => {
    if (links.get(url) === opening) links.delete(url)
  })
  links.set(url, opening)
  return opening
}

async function send(
  url: string,
  name: string,
  token: string,
  body: string,
  ms: number,
): Promise<Answer> {
  const link = await linkTo(url)
  return new Promise((resolve, reject) => {
    const forget = link.send(name, token, body, {
      isFile: name.startsWith('file.'),
      resolve: answer => {
        clearTimeout(late)
        resolve(answer)
      },
      reject: error => {
        clearTimeout(late)
        reject(error)
      },
    })
    const late = setTimeout(() => {
      forget()
      reject(new Error('No answer came in time'))
    }, ms)
  })
}

/** A call and how it went, in the log. */
export async function callServer(...call: Parameters<typeof send>): Promise<Answer> {
  const [, name] = call
  const started = Date.now()
  try {
    const answer = await send(...call)
    log('INFO', `${name} ${answer.status} in ${Date.now() - started} ms`)
    return answer
  } catch (error) {
    log('WARN', `${name} failed after ${Date.now() - started} ms: ${String(error)}`)
    throw error
  }
}
