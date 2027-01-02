/**
 * Runs beside every page. It knows no login until someone clicks in a login field, then only those for this page, and
 * gets a password only to fill it. It has no Effect, because every page loads it.
 */
import type { Filling, Generated, Match, Matches, PageAsk, PageOrder } from '../wire.ts'
import { fillIn, fillNew, isForNew, kindOf, together, typedIn, wantsOf } from './fields.ts'
import { box, Floating, seal } from './floating.ts'

/** After an update of the extension this page has the old one until it is loaded again. */
const send = <T>(ask: PageAsk): Promise<T | undefined> =>
  chrome.runtime.sendMessage<PageAsk, T>(ask).catch(() => undefined)

const badge = new Floating()
const menu = new Floating()
const card = new Floating()

/** The field that the menu is for. */
let field: HTMLInputElement | undefined
let isOpen = false
/** The password that was filled here, which needs no saving. */
let filled = ''
let submitted = ''
let lastName = ''

const mark = badge.button('mark', () => void (isOpen ? close() : open(true)), seal())
mark.ariaLabel = 'Inkan'

function place() {
  if (field === undefined || !field.isConnected) return leave()
  const { right, bottom, left, top, height } = field.getBoundingClientRect()
  badge.show(mark, { left: right - 28, top: top + height / 2 - 10 })
  if (isOpen && shown !== undefined) menu.show(shown, { left, top: bottom + 6 })
}

let shown: HTMLElement | undefined

function show(...children: ReadonlyArray<Node | string>) {
  shown = box('box', ...children)
  isOpen = true
  place()
}

function close() {
  isOpen = false
  shown = undefined
  menu.hide()
}

function leave() {
  close()
  badge.hide()
  field = undefined
}

const line = (title: string, detail?: string, warning?: string) =>
  box(
    'grow',
    box('t', title),
    ...(detail ? [box('s', detail)] : []),
    ...(warning ? [box('s warn', warning)] : []),
  )

const tile = (title: string, icon?: string) => {
  const letter = title.slice(0, 1).toUpperCase()
  if (icon === undefined) return box('tile', letter)
  const picture = document.createElement('img')
  picture.src = icon
  picture.alt = ''
  const element = box('tile', picture)
  // Some pages forbid pictures from elsewhere.
  picture.addEventListener('error', () => element.replaceChildren(letter))
  return element
}

const actions = (...buttons: ReadonlyArray<HTMLElement>) => box('acts', ...buttons)

function list(matches: ReadonlyArray<Match>) {
  // The page waits for one of them too.
  const { passkeys = [], choose: sign } = globalThis.inkanPasskeys ?? {}
  show(
    ...passkeys.map(passkey =>
      menu.button(
        'row',
        () => {
          close()
          sign?.(passkey)
        },
        tile(passkey.title),
        line(passkey.title, passkey.user ? `Passkey · ${passkey.user}` : 'Passkey'),
      ),
    ),
    ...matches.map(({ id, title, username, added_by, icon }) =>
      menu.button(
        'row',
        () => void choose(id),
        tile(title, icon),
        line(title, username, added_by === undefined ? undefined : `Added by ${added_by}`),
      ),
    ),
  )
}

/** Makes up a password for the form, which asks to save it when it is sent. */
async function generate() {
  const made = (await send<Generated>({ page: 'generate' }))?.password
  if (made === undefined || field === undefined) return
  fillNew(together(field), made)
  show(box('row', box('tile', '✓'), line('Password filled', 'Saved when you send the form')))
}

async function open(isWanted: boolean) {
  const asked = field
  if (asked !== undefined && isForNew(asked)) {
    show(menu.button('row', () => void generate(), tile('+'), line('Generate password')))
    return
  }
  const found = (await send<Matches>({ page: 'matches' }))?.matches ?? []
  if (field !== asked || field === undefined) return
  if (found.length > 0 || globalThis.inkanPasskeys !== undefined) list(found)
  else if (isWanted) show(box('row', line('No logins for this page')))
}

/** Fills a login into the form of the field, or shows what it waits for. */
async function choose(id: string, is_approval = false): Promise<Filling | undefined> {
  if (field === undefined) return undefined
  const wants = wantsOf(field)
  const filling = await send<Filling>({ page: 'fill', id, wants, is_approval })
  switch (filling?.state) {
    case 'asking':
      show(
        box('row', line('Approve on iPhone or Mac', filling.title)),
        actions(menu.button('', cancel, 'Cancel')),
      )
      break
    case 'locked':
      show(
        box('row', line('Locked')),
        actions(
          menu.button('', () => void choose(id, true), 'Approve instead'),
          menu.button('go', () => void send({ page: 'open' }), 'Enter PIN'),
        ),
      )
      break
    case 'failed':
      show(box('row', line(filling.message)))
      break
    default:
      close()
  }
  return filling
}

function cancel() {
  void send({ page: 'cancel' })
  close()
}

const inputOf = (event: Event) => {
  const [target] = event.composedPath()
  return target instanceof HTMLInputElement ? target : undefined
}

// A script can move the focus too, so this only shows the seal.
document.addEventListener(
  'focusin',
  event => {
    const input = inputOf(event)
    if (input === undefined || input === field || kindOf(input) === undefined) return
    close()
    field = input
    place()
  },
  true,
)

document.addEventListener(
  'click',
  event => {
    if (!event.isTrusted || badge.owns(event) || menu.owns(event)) return
    const input = inputOf(event)
    if (input !== undefined && input === field) {
      if (!isOpen) void open(false)
    } else if (input === undefined || kindOf(input) === undefined) leave()
  },
  true,
)

document.addEventListener(
  'keydown',
  event => {
    if (!event.isTrusted) return
    if (event.key === 'Escape' && isOpen) return close()
    const input = inputOf(event)
    if (event.key === 'ArrowDown' && input !== undefined && input === field && !isOpen) {
      void open(true)
    }
    if (event.key === 'Enter' && input !== undefined && input.form === null) remember(input)
  },
  true,
)

for (const type of ['scroll', 'resize']) {
  window.addEventListener(type, () => field !== undefined && place(), {
    capture: true,
    passive: true,
  })
}

// Who types does not want a saved login.
document.addEventListener(
  'input',
  event => {
    if (event.isTrusted && isOpen && inputOf(event) === field) close()
  },
  true,
)

// ---- Saving what was typed ----

function remember(input: HTMLInputElement) {
  const typed = typedIn(together(input))
  if (typed === undefined) return
  const username = typed.username || lastName
  if (typed.password === filled || `${username} ${typed.password}` === submitted) return
  submitted = `${username} ${typed.password}`
  void send({ page: 'submitted', ...typed, username })
}

/** The first step of signing in may only ask for the name. */
document.addEventListener(
  'change',
  event => {
    const input = inputOf(event)
    if (input !== undefined && kindOf(input) === 'username') lastName = input.value
  },
  true,
)

document.addEventListener(
  'submit',
  event => {
    const { target } = event
    const input = target instanceof HTMLFormElement ? target.querySelector('input') : null
    if (event.isTrusted && navigator.userActivation.hasBeenActive && input !== null) remember(input)
  },
  true,
)

/** Pages without a form send with a button. */
document.addEventListener(
  'click',
  event => {
    const { target } = event
    if (!event.isTrusted || !(target instanceof Element)) return
    const button = target.closest('button, [role="button"], input[type="submit"]')
    const password = document.querySelector<HTMLInputElement>('input[type="password"]')
    if (button !== null && password !== null && password.form === null) remember(password)
  },
  true,
)

function offer(order: Extract<PageOrder, { order: 'offer' }>) {
  const answer = (page: 'save' | 'dismiss') => {
    card.hide()
    void send({ page, id: order.id })
  }
  card.show(
    box(
      'box',
      box(
        'row',
        box('mark', seal()),
        line(
          order.is_change ? 'Change the password?' : 'Save this login?',
          order.username || order.host,
        ),
      ),
      actions(
        card.button('', () => answer('dismiss'), 'Not now'),
        card.button('go', () => answer('save'), order.is_change ? 'Change' : 'Save'),
      ),
    ),
    { right: 14, top: 14 },
  )
}

/** The offer that was shown last. Each comes more than once. */
let offered = ''

// Only the extension's own parts can send these.
chrome.runtime.onMessage.addListener((order: PageOrder, _sender, respond) => {
  switch (order.order) {
    case 'choose': {
      field ??= [...document.querySelectorAll('input')].find(
        input => kindOf(input) !== undefined && together(input).includes(input),
      )
      if (field === undefined) {
        respond(null)
        return false
      }
      void choose(order.id, order.is_approval).then(filling => respond(filling ?? null))
      return true
    }
    case 'fill':
      if (field !== undefined) fillIn(field, order)
      filled = order.password ?? filled
      close()
      return false
    case 'refused':
      if (isOpen) show(box('row', line(order.message)))
      return false
    case 'offer':
      if (offered !== order.id) offer(order)
      offered = order.id
      return false
  }
})
