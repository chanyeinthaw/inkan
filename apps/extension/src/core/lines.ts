/**
 * Connections to relays, as `native/src/relay.rs` has them for native programs: what happens on all of them comes out of
 * one queue as `[kind: u8][line: u64][payload]`, little endian. When to connect again is up to the core.
 */

const OPENED = 1
const FRAME = 2
/** With the close code as a u32, or 0 when the network failed. */
const ENDED = 3
const POKED = 4

/** How often a relay hears from a browser, which cannot ping. It also keeps Chrome from ending the background. */
const BEAT_MS = 20_000
/** Without a word for this long a connection is dead, as after sleep. */
const DEAD_MS = 45_000
const CONNECT_MS = 15_000

export type Opening = Readonly<{
  line: string
  url: string
  room: string
  device: string
  pass: string
}>

const lines = new Map<string, WebSocket>()
const queue: Array<Uint8Array> = []
let wake: (() => void) | undefined

function tell(kind: number, line: string, payload = new Uint8Array()) {
  const event = new Uint8Array(9 + payload.length)
  event[0] = kind
  new DataView(event.buffer).setBigUint64(1, BigInt(line), true)
  event.set(payload, 9)
  queue.push(event)
  wake?.()
}

export function open({ line, url, room, device, pass }: Opening) {
  end(line)
  // `http` becomes `ws`, and `https` becomes `wss`.
  const socket = new WebSocket(`${url.replace('http', 'ws')}/v1/${room}/${device}`, ['inkan', pass])
  socket.binaryType = 'arraybuffer'
  let heard = Date.now()
  const over = (why: number) => {
    clearTimeout(late)
    clearInterval(beat)
    if (lines.get(line) !== socket) return
    lines.delete(line)
    const payload = new Uint8Array(4)
    new DataView(payload.buffer).setUint32(0, why, true)
    tell(ENDED, line, payload)
    socket.close()
  }
  const late = setTimeout(() => over(0), CONNECT_MS)
  const beat = setInterval(() => {
    if (lines.get(line) !== socket) clearInterval(beat)
    else if (Date.now() - heard > DEAD_MS) over(0)
    else if (socket.readyState === WebSocket.OPEN) socket.send('ping')
  }, BEAT_MS)
  socket.addEventListener('open', () => {
    clearTimeout(late)
    if (lines.get(line) === socket) tell(OPENED, line)
  })
  // 1005 and 1006 are the browser's own words for an end without a reason.
  socket.addEventListener('close', ({ code }) => over(code === 1005 || code === 1006 ? 0 : code))
  socket.addEventListener('message', ({ data }) => {
    heard = Date.now()
    if (data instanceof ArrayBuffer && lines.get(line) === socket) {
      tell(FRAME, line, new Uint8Array(data))
    }
  })
  lines.set(line, socket)
}

/** `[line: u64][frame]` */
export function send(input: Uint8Array<ArrayBuffer>) {
  const line = new DataView(input.buffer, input.byteOffset).getBigUint64(0, true)
  const socket = lines.get(String(line))
  if (socket?.readyState === WebSocket.OPEN) socket.send(input.slice(8))
}

/** Ends one without an event. */
export function end(line: string) {
  const socket = lines.get(line)
  lines.delete(line)
  socket?.close()
}

/** Has the engine look at once what there is to do. */
export const poke = () => tell(POKED, '0')

/** The next event, or nothing after `ms`. */
export async function next(ms: number): Promise<Uint8Array> {
  if (queue.length === 0) {
    await new Promise<void>(resolve => {
      const late = setTimeout(resolve, ms)
      wake = () => {
        clearTimeout(late)
        resolve()
      }
    })
    wake = undefined
  }
  return queue.shift() ?? new Uint8Array()
}
