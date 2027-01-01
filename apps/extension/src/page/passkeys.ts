/** Asks the person about passkeys that a page wants, and the background to do it. `webauthn.ts` is its other side. */
import type { PageAsk, Passkey, Passkeys, PasskeyStep } from '../wire.ts'
import {
  ANSWER,
  ASK,
  type CreatePasskey,
  type GetPasskey,
  type PasskeyAnswer,
  type PasskeyAsk,
} from './channel.ts'
import { box, Floating, seal } from './floating.ts'

const send = <T>(ask: PageAsk): Promise<T | undefined> =>
  chrome.runtime.sendMessage<PageAsk, T>(ask).catch(() => undefined)

const card = new Floating()
const AT = { right: 14, top: 14 }
/** The one that the card is for. A page that asks again ends it. */
let current = ''

type Done = PasskeyAnswer extends infer A ? (A extends unknown ? Omit<A, 'id'> : never) : never

function answer(id: string, done: Done) {
  if (current === id) {
    card.hide()
    current = ''
  }
  document.dispatchEvent(new CustomEvent(ANSWER, { detail: JSON.stringify({ id, ...done }) }))
}

const browser = { is: 'browser' } as const
const refusal = (message: string, name = 'NotAllowedError') =>
  ({ is: 'refused', name, message }) as const

const line = (title: string, detail: string) => box('grow', box('t', title), box('s', detail))
const head = (title: string, detail: string) => box('row', box('mark', seal()), line(title, detail))

const pause = () => new Promise(resolve => setTimeout(resolve, 1000))

/* oxlint-disable no-await-in-loop -- Each look waits for the one before. */
/** Does a step until the owner answered, and shows what it waits for. */
async function follow(id: string, title: string, first: PageAsk & { page: 'passkey' }) {
  let step = await send<PasskeyStep>(first)
  while (current === id) {
    if (step === undefined) return answer(id, refusal('Inkan was updated. Load the page again'))
    if (step.state === 'done') return answer(id, step.done)
    if (step.state === 'failed') {
      card.show(
        box(
          'box',
          head(step.message, title),
          box(
            'acts',
            card.button('', () => answer(id, refusal(title)), 'Close'),
          ),
        ),
        AT,
      )
      return undefined
    }
    if (step.state === 'locked') {
      card.show(
        box(
          'box',
          head('Locked', title),
          box(
            'acts',
            card.button(
              '',
              () => void follow(id, title, { ...first, is_approval: true }),
              'Approve instead',
            ),
            card.button('go', () => void send({ page: 'open' }), 'Enter PIN'),
          ),
        ),
        AT,
      )
      return undefined
    }
    card.show(
      box(
        'box',
        head('Approve on iPhone or Mac', title),
        box(
          'acts',
          card.button(
            '',
            () => {
              void send({ page: 'cancel' })
              answer(id, refusal('Cancelled'))
            },
            'Cancel',
          ),
        ),
      ),
      AT,
    )
    await pause()
    step = await send<PasskeyStep>({ ...first, is_waiting: true })
  }
  return undefined
}
/* oxlint-enable no-await-in-loop */

const use = (id: string, want: GetPasskey, passkey: Passkey) => {
  current = id
  const { entry, credential } = passkey
  return follow(id, passkey.title, {
    page: 'passkey',
    rp: want.rp,
    challenge: want.challenge,
    entry,
    credential,
    is_approval: false,
    is_waiting: false,
  })
}

async function get(id: string, want: GetPasskey) {
  const found = await send<Passkeys>({ page: 'passkeys', rp: want.rp })
  const passkeys = (found?.passkeys ?? []).filter(
    ({ credential }) => want.allow.length === 0 || want.allow.includes(credential),
  )
  if (passkeys.length === 0) return answer(id, browser)
  if (want.is_conditional) {
    waiting = id
    globalThis.inkanPasskeys = { passkeys, choose: passkey => void use(id, want, passkey) }
    return undefined
  }
  current = id
  card.show(
    box(
      'box',
      head('Sign in with a passkey', want.rp),
      ...passkeys.map(passkey =>
        card.button(
          'row',
          () => void use(id, want, passkey),
          box('tile', passkey.title.slice(0, 1).toUpperCase()),
          line(passkey.title, passkey.user),
        ),
      ),
      box(
        'acts',
        card.button('', () => answer(id, refusal('Cancelled')), 'Cancel'),
        card.button('', () => answer(id, browser), 'Another device'),
      ),
    ),
    AT,
  )
  return undefined
}

async function create(id: string, want: CreatePasskey) {
  const found = await send<Passkeys>({ page: 'passkeys', rp: want.rp })
  if (found?.is_allowed !== true) return answer(id, browser)
  if (found.passkeys.some(({ credential }) => want.exclude.includes(credential))) {
    return answer(id, refusal('Inkan has a passkey for this already', 'InvalidStateError'))
  }
  current = id
  const save = async (entry: string) => {
    const { rp, title, user, handle, challenge } = want
    const ask = { page: 'passkey.make', rp, title, user, handle, challenge, entry } as const
    const step = await send<PasskeyStep>(ask)
    if (step?.state === 'done') answer(id, step.done)
    else answer(id, refusal(step?.state === 'failed' ? step.message : 'Inkan does not answer'))
  }
  // The one that the passkey most likely belongs to comes first.
  const logins = found.logins.toSorted(
    (one, other) => Number(other.username === want.user) - Number(one.username === want.user),
  )
  const other = card.button('', () => answer(id, browser), 'Another device')
  card.show(
    box(
      'box',
      head('Save a passkey?', want.user || want.title || want.rp),
      ...logins.map(login =>
        card.button(
          'row',
          () => void save(login.id),
          box('tile', login.title.slice(0, 1).toUpperCase()),
          line(login.title, login.username),
        ),
      ),
      ...(logins.length === 0
        ? [
            box(
              'acts',
              other,
              card.button('go', () => void save(''), 'Save'),
            ),
          ]
        : [
            card.button('row', () => void save(''), box('tile', '+'), box('grow', 'New login')),
            box('acts', other),
          ]),
    ),
    AT,
  )
  return undefined
}

/** The one that waits for a choice in a login field. */
let waiting = ''

document.addEventListener(ASK, event => {
  if (!(event instanceof CustomEvent)) return
  const { id, what }: PasskeyAsk = JSON.parse(event.detail)
  if (what.kind === 'cancel') {
    if (current === id) {
      card.hide()
      current = ''
    }
    if (waiting === id) globalThis.inkanPasskeys = undefined
  } else if (what.kind === 'create') void create(id, what)
  else void get(id, what)
})
