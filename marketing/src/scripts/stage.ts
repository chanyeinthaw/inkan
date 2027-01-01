import { find, pause, settle } from './motion'

const desk = find('desk', HTMLElement)
const sheet = find('sheet', HTMLElement)
const stamp = find('stamp', HTMLElement)
const impression = find('impression', HTMLElement)
const output = find('output', HTMLElement)
const again = find('again', HTMLButtonElement)
const approve = find('approve', HTMLButtonElement)
const deny = find('deny', HTMLButtonElement)
const revoke = find('revoke', HTMLButtonElement)
const answer = find('answer', HTMLElement)
const answered = find('answered', HTMLElement)
const verdict = find('verdict', HTMLElement)
const lengthOf = (hours: number) =>
  hours < 24 ? `${hours} h` : hours === 24 ? '1 day' : `${hours / 24} days`
const hours = find('hours', HTMLFieldSetElement)

const secrets = [...document.querySelectorAll<HTMLElement>('.env dd')].map(el => ({
  el,
  sealed: el.textContent,
  open: el.dataset.open ?? '',
}))

/** The selected duration, or zero when no session is active. */
let sessionHours = 0
let pressedAt = 0

type Spot = { x: number; y: number }

const spotOf = (e: PointerEvent | MouseEvent): Spot => {
  const box = desk.getBoundingClientRect()
  return { x: e.clientX - box.left, y: e.clientY - box.top }
}
/** Where the seal lands when somebody uses the button: over the end of the name, as on paper. */
const usualSpot = (): Spot => ({ x: desk.offsetWidth * 0.76, y: sheet.offsetTop + 78 })

const place = (el: HTMLElement, { x, y }: Spot) => {
  el.style.setProperty('--x', `${x}px`)
  el.style.setProperty('--y', `${y}px`)
}
const rest = () => {
  stamp.classList.remove('follows', 'down', 'aside')
  stamp.removeAttribute('style')
}

function say(text: string, kind = '') {
  const line = document.createElement('p')
  line.textContent = text
  line.className = kind
  output.append(line)
  output.scrollTop = output.scrollHeight
}

/** The button that was pressed is gone by now, so the keyboard moves on to this one. */
function offerAgain() {
  again.hidden = false
  const active = document.activeElement
  if (active === document.body || active?.closest('[hidden]')) again.focus({ preventScroll: true })
}

async function run() {
  say('inkan env aws/prod -- terraform apply', 'cmd')
  await pause(450)
  for (const s of secrets) settle(s.el, s.open)
  await pause(900)
  say('Apply complete! Resources: 2 added, 1 changed, 0 destroyed.')
  await pause(300)
  for (const s of secrets) settle(s.el, s.sealed, 400)
  offerAgain()
}

function show(state: 'waiting' | 'approved' | 'denied', text = '') {
  desk.dataset.state = state
  answer.hidden = state !== 'waiting'
  answered.hidden = state === 'waiting'
  hours.disabled = state !== 'waiting'
  revoke.hidden = sessionHours === 0
  verdict.textContent = text
}

/** Leaves the impression and answers the request. The longer the press, the darker the ink. */
async function seal(spot: Spot, ms: number) {
  place(impression, spot)
  impression.style.setProperty('--turn', `${(Math.random() * 9 - 5).toFixed(1)}deg`)
  impression.style.opacity = String(Math.min(1, 0.8 + ms / 2500))
  impression.hidden = false
  const picked = hours.querySelector<HTMLInputElement>('input:checked')
  sessionHours = Number(picked?.value ?? 0)
  show('approved', sessionHours ? `Session · ${lengthOf(sessionHours)}` : 'Approved once')
  rest()
  await pause(350)
  say(`Session approved for ${lengthOf(sessionHours)}`, 'yes')
  say('export INKAN_SESSION', 'cmd')
  await run()
}

/** The whole press, for a tap or a key. */
async function pressAt(spot: Spot) {
  if (desk.dataset.state !== 'waiting' || pressedAt) return
  pressedAt = performance.now()
  stamp.classList.remove('follows', 'aside')
  place(stamp, spot)
  await pause(300)
  stamp.classList.add('down')
  await pause(220)
  pressedAt = 0
  await seal(spot, 300)
}

const isControl = (e: Event) =>
  e.target instanceof Element && e.target.closest('button, label') !== null

sheet.addEventListener('pointermove', e => {
  if (e.pointerType !== 'mouse' || desk.dataset.state !== 'waiting' || pressedAt) return
  stamp.classList.add('follows')
  stamp.classList.toggle('aside', isControl(e))
  place(stamp, spotOf(e))
})
sheet.addEventListener('pointerleave', () => {
  if (!pressedAt) rest()
})
sheet.addEventListener('pointerdown', e => {
  if (
    e.pointerType !== 'mouse' ||
    e.button !== 0 ||
    isControl(e) ||
    desk.dataset.state !== 'waiting' ||
    pressedAt
  )
    return
  e.preventDefault()
  const spot = spotOf(e)
  place(stamp, spot)
  stamp.classList.add('follows', 'down')
  pressedAt = performance.now()
  addEventListener(
    'pointerup',
    () => {
      const ms = performance.now() - pressedAt
      // A quick click still has to be seen touching the paper.
      setTimeout(
        () => {
          pressedAt = 0
          void seal(spot, ms)
        },
        Math.max(0, 110 - ms),
      )
    },
    { once: true },
  )
})
// A mouse has already pressed by now, so only a finger gets this far.
sheet.addEventListener('click', e => {
  if (!isControl(e)) void pressAt(spotOf(e))
})
approve.addEventListener('click', () => void pressAt(usualSpot()))

deny.addEventListener('click', () => {
  if (pressedAt) return
  rest()
  show('denied', 'Denied')
  say('inkan: Denied by iPhone', 'no')
  offerAgain()
})

revoke.addEventListener('click', () => {
  sessionHours = 0
  show('approved', 'Session ended')
  say('Session ended on iPhone')
  impression.classList.add('void')
  if (!again.hidden) offerAgain()
})

again.addEventListener('click', () => {
  again.hidden = true
  output.replaceChildren()
  if (sessionHours) return void run()
  say('INKAN_SESSION=$(inkan session start Deploy aws/prod)', 'cmd')
  impression.hidden = true
  impression.classList.remove('void')
  show('waiting')
  say('Waiting for approval on your iPhone or Mac', 'waits')
  approve.focus({ preventScroll: true })
})
