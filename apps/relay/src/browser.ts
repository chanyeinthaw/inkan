/// <reference lib="dom" />
/* oxlint-disable unicorn/consistent-function-scoping -- each function is written into a page alone */
import type { Place } from './room.ts'

/**
 * What the pages do in a browser. `pages.ts` writes each function into its page as text, so none may use anything from
 * outside of itself. The sign-in is the same on two pages, which get it as `begin`.
 */

type Attempt = Readonly<{
  status: string | null
  createdSessionId: string | null
}>

/** Something that Clerk wants to see done before it makes an account, such as a box that a person ticks. */
type Check = Readonly<{ token: string; sdkUrl: string; uiHints?: Record<string, string> }>

/** What the script of a check does: it shows the check in `box`, and answers the proof. */
type Prove = (box: HTMLElement, check: Omit<Check, 'sdkUrl'>) => Promise<string>

type SignUp = Attempt & {
  readonly protectCheck: Check | null
  create(how: { transfer: true }): Promise<SignUp>
  submitProtectCheck(how: { proofToken: string }): Promise<SignUp>
}

/** The part of Clerk's script that the page uses. */
interface Clerk {
  load(): Promise<void>
  readonly session: { getToken(): Promise<string | null> } | null
  readonly user: { primaryEmailAddress: { emailAddress: string } | null } | null
  readonly client: {
    readonly signIn: {
      create(how: {
        strategy: 'email_code'
        identifier: string
        signUpIfMissing: boolean
      }): Promise<Attempt>
      attemptFirstFactor(how: { strategy: 'email_code'; code: string }): Promise<Attempt>
    }
    readonly signUp: SignUp
  }
  setActive(what: { session: string }): Promise<void>
  signOut(): Promise<void>
}

type SignIn = typeof signIn

/** What `/places` answers. */
type Places = Readonly<{
  most: number
  in: ReadonlyArray<Place & { isOnline: boolean }>
}>

declare global {
  interface Window {
    Clerk?: Clerk
  }
}

/** Gives a link to the app, and keeps a button for a browser that wants a press first. */
export function open() {
  const link = document.querySelector<HTMLAnchorElement>('#open')
  if (!link) return
  link.href = `inkan://${location.host}${location.pathname}${location.hash}`
  location.href = link.href
}

/**
 * Signs the owner in with an email and a code. `title` is that of the page, and `whenIn` what follows, also for somebody who
 * is signed in already.
 */
export function signIn(title: string, whenIn: () => Promise<void>) {
  const clerk = window.Clerk
  const at = <E extends HTMLElement>(id: string) => document.querySelector<E>(`#${id}`)!
  const [email, code] = [at<HTMLFormElement>('email'), at<HTMLFormElement>('code')]
  /** Shows one part of the page under a title. */
  const show = (text: string, part?: HTMLElement) => {
    at('title').textContent = text
    for (const one of document.querySelectorAll<HTMLElement>('[data-part]'))
      one.hidden = one !== part
    part?.querySelector('input')?.focus()
  }
  /** Runs one step at a time, and says why it failed. */
  const run = async (work: () => Promise<void>) => {
    const buttons = document.querySelectorAll('button')
    for (const button of buttons) button.disabled = true
    at('problem').textContent = ''
    await work().catch(
      (error: { message: string; errors?: ReadonlyArray<{ longMessage?: string }> }) => {
        at('problem').textContent = error.errors?.[0]?.longMessage ?? error.message
      },
    )
    for (const button of buttons) button.disabled = false
  }
  /** Asks the relay as the one who is signed in. */
  const ask = async (path: string, body: object) =>
    fetch(path, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${await clerk?.session?.getToken()}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify(body),
    })
  const textOf = (form: HTMLFormElement) => `${new FormData(form).get(form.id) ?? ''}`.trim()

  if (clerk) {
    /** Does what Clerk wants to see done first. One check can follow another. */
    const prove = async (signUp: SignUp): Promise<SignUp> => {
      if (!signUp.protectCheck) return signUp
      const { sdkUrl, ...check } = signUp.protectCheck
      const script: { default: Prove } = await import(sdkUrl)
      const box = at('check')
      box.replaceChildren()
      const proofToken = await script.default(box, check)
      box.replaceChildren()
      return prove(await signUp.submitProtectCheck({ proofToken }))
    }
    /** Whether the code of a new email was right, and only its account is missing. */
    let isVerified = false
    const enter = async (digits: string) => {
      if (!isVerified) {
        // Clerk answers the right code of a new email with an error.
        const done = await clerk.client.signIn
          .attemptFirstFactor({ strategy: 'email_code', code: digits })
          .catch((error: { errors?: ReadonlyArray<{ code: string }> }) => {
            if (error.errors?.[0]?.code !== 'sign_up_if_missing_transfer') throw error
            return null
          })
        if (done) return done
        isVerified = true
        return prove(await clerk.client.signUp.create({ transfer: true }))
      }
      return prove(clerk.client.signUp)
    }

    email.addEventListener('submit', event => {
      event.preventDefault()
      void run(async () => {
        isVerified = false
        await clerk.client.signIn.create({
          strategy: 'email_code',
          identifier: textOf(email),
          signUpIfMissing: true,
        })
        show('Enter the Code from Your Email', code)
      })
    })
    code.addEventListener('submit', event => {
      event.preventDefault()
      void run(async () => {
        // After a failure it goes on from where it was, because a code works once.
        if (!clerk.session) {
          const done = await enter(textOf(code))
          if (done.status !== 'complete' || !done.createdSessionId)
            throw new Error('The sign-in is not complete')
          await clerk.setActive({ session: done.createdSessionId })
        }
        await whenIn()
      })
    })
    at('again').addEventListener('click', () => {
      code.reset()
      show(title, email)
    })
    void run(async () => {
      await clerk.load()
      if (clerk.session) await whenIn()
    })
  }
  return { clerk, at, show, run, ask }
}

/**
 * Asks for the vault's room, and gives it to the app: `/connect#<state>/<vault>/<secret>` leads to
 * `inkan://connect/<state>/<room>/<key>/<email>`. The browser does not send what is behind the `#`. The app's `secret` covers
 * the key, because another app may listen to `inkan://` too.
 */
export function connect(begin: SignIn) {
  const [state = '', vault = '', secret = ''] = location.hash.slice(1).split('/')
  const { clerk, at, show, run, ask } = begin('Connect Your Devices', () => claim(false))
  const [replace, link] = [at<HTMLFormElement>('replace'), at<HTMLAnchorElement>('open')]
  if (
    !clerk ||
    !/^[0-9a-f]{32}$/.test(state) ||
    !/^[0-9a-f]{64}$/.test(vault) ||
    secret.length !== 43
  )
    return show('Open This Page from Inkan')

  async function claim(replaces: boolean) {
    const reply = await ask('/claim', { vault, replaces })
    if (reply.status === 409) return show('Replace Your Other Vault?', replace)
    if (!reply.ok) throw new Error(`The relay did not answer (${reply.status})`)
    const { room, key }: { room: string; key: string } = await reply.json()
    const bytes = (text: string) =>
      Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), c => c.charCodeAt(0))
    const cover = bytes(secret)
    const covered = bytes(key).map((byte, i) => byte ^ (cover[i] ?? 0))
    const hex = Array.from(covered, byte => byte.toString(16).padStart(2, '0')).join('')
    const mine = encodeURIComponent(clerk?.user?.primaryEmailAddress?.emailAddress ?? '')
    link.href = `inkan://connect/${state}/${room}/${hex}/${mine}`
    // The next vault may be another person's.
    await clerk?.signOut()
    show('Connected', link)
    location.href = link.href
  }

  replace.addEventListener('submit', event => {
    event.preventDefault()
    void run(() => claim(true))
  })
}

/** Shows the devices that have a place at the relay, and frees the place of one that is not there. */
export function account(begin: SignIn) {
  const { clerk, at, show, run, ask } = begin('Sign In', look)
  const [list, dialog] = [at('devices'), at<HTMLDialogElement>('free')]
  const names = {
    mac: 'Mac',
    iphone: 'iPhone',
    cli: 'Command line',
    extension: 'Browser extension',
    '': 'Device',
  }
  let asked = ''

  async function look() {
    const reply = await ask('/places', {})
    if (!reply.ok) throw new Error(`The relay did not answer (${reply.status})`)
    const places: Places = await reply.json()
    at('mail').textContent = clerk?.user?.primaryEmailAddress?.emailAddress ?? ''
    list.replaceChildren(
      ...places.in.map(({ id, kind, mark, seenAt, isOnline }) => {
        const row = document.createElement('li')
        const about = document.createElement('div')
        const [name, note] = [document.createElement('b'), document.createElement('small')]
        name.textContent = names[kind]
        const isLongAgo = Date.now() - seenAt > 300 * 86_400_000
        const day = new Date(seenAt).toLocaleDateString(
          undefined,
          isLongAgo ? { dateStyle: 'medium' } : { month: 'short', day: 'numeric' },
        )
        note.textContent = [
          mark.toUpperCase().replace(/^(.{4})/, '$1 '),
          isOnline ? 'Online' : `Last online ${day}`,
        ]
          .filter(Boolean)
          .join(' · ')
        about.replaceChildren(name, note)
        row.replaceChildren(about)
        if (!isOnline) {
          const button = document.createElement('button')
          button.textContent = 'Free Place'
          button.addEventListener('click', () => {
            asked = id
            dialog.showModal()
          })
          row.replaceChildren(about, button)
        }
        return row
      }),
    )
    show(
      places.in.length === 0 ? 'No Devices' : `${places.in.length} of ${places.most} Devices`,
      at('mine'),
    )
  }

  at('yes').addEventListener('click', () => {
    dialog.close()
    void run(async () => {
      await ask('/free', { device: asked })
      await look()
    })
  })
  at('no').addEventListener('click', () => dialog.close())
  at('out').addEventListener('click', () => {
    void run(async () => {
      await clerk?.signOut()
      show('Sign In', at('email'))
    })
  })
}
