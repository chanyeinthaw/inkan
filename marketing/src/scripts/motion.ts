export const calm = matchMedia('(prefers-reduced-motion: reduce)')

/** Waits, or not at all for people who asked for less motion. */
export const pause = (ms: number) =>
  new Promise<void>(done => setTimeout(done, calm.matches ? 0 : ms))

/** Looks an element up that the page always has. */
export function find<T extends HTMLElement>(id: string, type: new () => T): T {
  const found = document.getElementById(id)
  if (!(found instanceof type)) throw new Error(`The page has no #${id}`)
  return found
}

const LETTERS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
const letter = () => LETTERS[Math.floor(Math.random() * LETTERS.length)] ?? 'A'

/** Turns the text of an element into another, letter by letter from the left. */
export function settle(el: HTMLElement, text: string, ms = 600) {
  if (calm.matches) return void (el.textContent = text)
  const from = el.textContent
  const start = performance.now()
  const draw = (now: number) => {
    const part = Math.min(1, (now - start) / ms)
    const done = Math.floor(part * Math.max(text.length, from.length))
    const rest = Array.from(from.slice(done), letter).join('')
    el.textContent = part === 1 ? text : text.slice(0, done) + rest
    if (part < 1) requestAnimationFrame(draw)
  }
  requestAnimationFrame(draw)
}
