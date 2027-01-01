/** What the extension draws over a page. It is in a closed shadow root, which the page's scripts cannot look into. */

import { SEAL } from '../seal.ts'

const CSS = `
:host{--page:#fcfcfc;--raise:#fff;--ink:#141414;--dim:#77777c;--edge:rgba(0,0,0,.12);--fill:#ececee;--seal:#d5402b;--btn:#141414;--btnink:#fff}
@media (prefers-color-scheme:dark){:host{--page:#0b0b0c;--raise:#1a1a1c;--ink:#f4f4f5;--dim:#98989f;--edge:rgba(255,255,255,.15);--fill:#2c2c2f;--seal:#e2523c;--btn:#f4f4f5;--btnink:#141414}}
*{box-sizing:border-box;font:14px/1.35 Inter,system-ui,sans-serif}
button{margin:0;border:0;background:none;color:inherit;cursor:pointer;text-align:left}
:focus-visible{outline:2px solid #2f7cf6;outline-offset:1px}
.mark{display:block;flex:none;width:20px;height:20px;padding:0;border:1px solid var(--edge);border-radius:23%;overflow:hidden}.mark svg{display:block;width:100%;height:100%}
.box{width:max-content;min-width:230px;max-width:320px;padding:5px 0;border:1px solid var(--edge);border-radius:13px;background:var(--page);color:var(--ink);box-shadow:0 8px 28px rgba(0,0,0,.18)}
.row{display:flex;align-items:center;gap:10px;width:calc(100% - 10px);margin:0 5px;padding:8px;border-radius:9px}
button.row:hover,button.row:focus-visible{background:var(--fill)}
.tile{display:grid;place-items:center;flex:none;width:34px;height:34px;border:1px solid var(--edge);border-radius:10px;background:var(--raise);font-weight:600}
.tile img{width:22px;height:22px;border-radius:5px;object-fit:contain}
.grow{flex:1;min-width:0}
.t,.s{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.t{font-weight:500}.s{color:var(--dim);font-size:12.5px}.warn{color:var(--seal)}
.acts{display:flex;gap:8px;padding:6px 13px 8px}
.acts button{flex:1;height:32px;border-radius:99px;background:var(--fill);font-weight:600;font-size:13px;text-align:center;white-space:nowrap;padding:0 12px}
.acts .go{background:var(--btn);color:var(--btnink)}
`

/** How long something shows before a click on it counts, so that a page cannot catch a click meant for it. */
const SETTLE_MS = 250

export class Floating {
  readonly #host = document.createElement('div')
  readonly #root = this.#host.attachShadow({ mode: 'closed' })
  #shownAt = 0

  constructor() {
    const style = document.createElement('style')
    style.textContent = CSS
    this.#root.append(style)
    this.#host.popover = 'manual'
  }

  /** Shows `content` with its corner at a point of the window. The browser keeps it over everything of the page. */
  show(content: HTMLElement, place: Readonly<{ left?: number; right?: number; top: number }>) {
    const old = this.#root.querySelector('style ~ *')
    if (old !== content) {
      old?.remove()
      this.#root.append(content)
      this.#shownAt = performance.now()
    }
    const left = place.left === undefined ? 'auto' : `${place.left}px`
    const right = place.right === undefined ? 'auto' : `${place.right}px`
    this.#host.style.cssText = `all:initial!important;position:fixed!important;inset:${place.top}px ${right} auto ${left}!important;display:block!important;opacity:1!important`
    if (!this.#host.isConnected) document.documentElement.append(this.#host)
    if (!this.#host.matches(':popover-open')) this.#host.showPopover()
  }

  hide() {
    this.#host.remove()
  }

  owns(event: Event) {
    return event.composedPath().includes(this.#host)
  }

  /** Whether a person clicked on what they could see. */
  isMeant(event: MouseEvent) {
    // A key press on a button is a click without a place.
    const isKey = event.detail === 0
    const isOnTop = isKey || document.elementFromPoint(event.clientX, event.clientY) === this.#host
    const isSeen = [document.documentElement, this.#host].every(element => {
      const { opacity, filter } = getComputedStyle(element)
      return opacity === '1' && filter === 'none'
    })
    return event.isTrusted && isOnTop && isSeen && performance.now() - this.#shownAt > SETTLE_MS
  }

  button(className: string, onChosen: () => void, ...children: ReadonlyArray<Node | string>) {
    const button = document.createElement('button')
    button.type = 'button'
    button.className = className
    button.append(...children)
    // Keeps the cursor in the field.
    button.addEventListener('pointerdown', event => event.preventDefault())
    button.addEventListener('click', event => {
      if (this.isMeant(event)) onChosen()
    })
    return button
  }
}

export function box(className: string, ...children: ReadonlyArray<Node | string>) {
  const element = document.createElement('div')
  element.className = className
  element.append(...children)
  return element
}

const SVG = 'http://www.w3.org/2000/svg'

/** The app's icon. */
export function seal() {
  const picture = document.createElementNS(SVG, 'svg')
  picture.setAttribute('viewBox', SEAL.box)
  for (const shape of SEAL.shapes) {
    const path = document.createElementNS(SVG, 'path')
    for (const [name, value] of Object.entries(shape)) path.setAttribute(name, value)
    picture.append(path)
  }
  return picture
}
