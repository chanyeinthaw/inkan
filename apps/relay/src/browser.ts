/// <reference lib="dom" />
/* oxlint-disable unicorn/consistent-function-scoping -- each function is written into a page alone */
/**
 * What the pages do in a browser. `pages.ts` writes each function into its page as text, so none may use anything from
 * outside of itself.
 */

type Attempt = Readonly<{
  status: string | null
  createdSessionId: string | null
}>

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
    readonly signUp: { create(how: { transfer: true }): Promise<Attempt> }
  }
  setActive(what: { session: string }): Promise<void>
  signOut(): Promise<void>
}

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
 * Signs the owner in with an email and a code, asks for the vault's room, and gives it to the app:
 * `/connect#<state>/<vault>/<secret>` leads to `inkan://connect/<state>/<room>/<key>/<email>`. The browser does not send
 * what is behind the `#`. The app's `secret` covers the key, because another app may listen to `inkan://` too.
 */
export function connect() {
  const clerk = window.Clerk
  const [state = '', vault = '', secret = ''] = location.hash.slice(1).split('/')
  const at = <E extends HTMLElement>(id: string) => document.querySelector<E>(`#${id}`)!
  const [email, code, replace, link] = [
    at<HTMLFormElement>('email'),
    at<HTMLFormElement>('code'),
    at<HTMLFormElement>('replace'),
    at<HTMLAnchorElement>('open'),
  ]
  const show = (title: string, part?: HTMLElement) => {
    at('title').textContent = title
    for (const one of [email, code, replace, link]) one.hidden = one !== part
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
  const textOf = (form: HTMLFormElement) => `${new FormData(form).get(form.id) ?? ''}`.trim()

  if (
    !clerk ||
    !/^[0-9a-f]{32}$/.test(state) ||
    !/^[0-9a-f]{64}$/.test(vault) ||
    secret.length !== 43
  )
    return show('Open This Page from Inkan')

  const claim = async (replaces: boolean) => {
    const reply = await fetch('/claim', {
      method: 'POST',
      headers: {
        authorization: `Bearer ${await clerk.session?.getToken()}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({ vault, replaces }),
    })
    if (reply.status === 409) return show('Replace Your Other Vault?', replace)
    if (!reply.ok) throw new Error(`The relay did not answer (${reply.status})`)
    const { room, key }: { room: string; key: string } = await reply.json()
    const bytes = (text: string) =>
      Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), c => c.charCodeAt(0))
    const cover = bytes(secret)
    const covered = bytes(key).map((byte, i) => byte ^ (cover[i] ?? 0))
    const hex = Array.from(covered, byte => byte.toString(16).padStart(2, '0')).join('')
    const mine = encodeURIComponent(clerk.user?.primaryEmailAddress?.emailAddress ?? '')
    link.href = `inkan://connect/${state}/${room}/${hex}/${mine}`
    // The next vault may be another person's.
    await clerk.signOut()
    show('Connected', link)
    location.href = link.href
  }

  email.addEventListener('submit', event => {
    event.preventDefault()
    void run(async () => {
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
      // Clerk answers the right code of a new email with an error, and then makes the account.
      const done = await clerk.client.signIn
        .attemptFirstFactor({ strategy: 'email_code', code: textOf(code) })
        .catch((error: { errors?: ReadonlyArray<{ code: string }> }) => {
          if (error.errors?.[0]?.code !== 'sign_up_if_missing_transfer') throw error
          return clerk.client.signUp.create({ transfer: true })
        })
      if (done.status !== 'complete' || !done.createdSessionId)
        throw new Error('The sign-in is not complete')
      await clerk.setActive({ session: done.createdSessionId })
      await claim(false)
    })
  })
  at('again').addEventListener('click', () => {
    code.reset()
    show('Connect Your Devices', email)
  })
  replace.addEventListener('submit', event => {
    event.preventDefault()
    void run(() => claim(true))
  })
  void run(async () => {
    await clerk.load()
    if (clerk.session) await claim(false)
  })
}
