const calm = matchMedia('(prefers-reduced-motion: reduce)')

/** Waits, or not at all for people who asked for less motion. */
export const pause = (ms: number) =>
  new Promise<void>(done => setTimeout(done, calm.matches ? 0 : ms))

/** Looks an element up that the page always has. */
export function find<T extends HTMLElement>(id: string, type: new () => T): T {
  const found = document.getElementById(id)
  if (!(found instanceof type)) throw new Error(`The page has no #${id}`)
  return found
}
