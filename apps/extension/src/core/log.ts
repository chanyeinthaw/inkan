/**
 * What the extension did and what went wrong, for Settings to copy. It gets shared, so it never has values, tokens,
 * links or addresses of pages. It lasts as long as the browser runs.
 */
import { Option, Schema } from 'effect'

const MOST_LINES = 500
const KEY = 'log'

const decode = Schema.decodeUnknownOption(Schema.Array(Schema.String))

const lines: Array<string> = []
const ready = chrome.storage.session.get(KEY).then(({ [KEY]: kept }) => {
  lines.unshift(...Option.getOrElse(decode(kept), () => []))
})

let isSaving = false

export function log(level: 'INFO' | 'WARN', message: string) {
  lines.push(JSON.stringify({ at: new Date().toISOString(), level, message }))
  lines.splice(0, lines.length - MOST_LINES)
  if (isSaving) return
  isSaving = true
  setTimeout(() => {
    isSaving = false
    void ready.then(() => chrome.storage.session.set({ [KEY]: lines }))
  }, 1000)
}

/** All lines, for the popup too, which is another program. */
export const readLog = async () => {
  const { [KEY]: kept } = await chrome.storage.session.get(KEY)
  return Option.getOrElse(decode(kept), () => []).join('\n')
}
