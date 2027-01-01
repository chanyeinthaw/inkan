/** Finds the login fields of a page, and fills them. */

export type FieldKind = 'username' | 'password' | 'code'

const CODE =
  /otp|otc|2fa|mfa|two.?(factor|step)|one.?time|(verification|auth|security|login|sign.?in).?code/i
/** What looks like a code and is none: a card's, a voucher's, or one of those kept for a lost phone. */
const NO_CODE = /card|cvv|cvc|csc|promo|coupon|gift|post|zip|recovery|backup/i
const NAME = /user.?(name|id)|^user$|login|e.?mail|^account$|(customer|member|client).?(id|number)/i
const SEARCH = /search|query/i

const isShown = (input: HTMLInputElement) => {
  const { width, height } = input.getBoundingClientRect()
  return (
    width >= 8 &&
    height >= 8 &&
    !input.disabled &&
    !input.readOnly &&
    input.checkVisibility({ opacityProperty: true, visibilityProperty: true })
  )
}

/** What holds the fields that belong together: a form, or the page or component without one. */
function groupOf(input: HTMLInputElement): ParentNode {
  const root = input.getRootNode()
  return input.form ?? (root instanceof ShadowRoot ? root : document)
}

export const together = (input: HTMLInputElement): ReadonlyArray<HTMLInputElement> =>
  [...groupOf(input).querySelectorAll('input')].filter(isShown)

export function kindOf(input: HTMLInputElement): FieldKind | undefined {
  const hints = input.autocomplete.split(' ')
  const words = `${input.name} ${input.id}`
  if (hints.includes('one-time-code')) return 'code'
  if (hints.some(hint => hint.startsWith('cc-'))) return undefined
  const isCode = CODE.test(words) && !NO_CODE.test(words)
  if (input.type === 'password') {
    if (isCode) return 'code'
    return NO_CODE.test(words) && !/pass/i.test(words) ? undefined : 'password'
  }
  if (!['text', 'email', 'tel', 'number'].includes(input.type)) return undefined
  if (isCode) return 'code'
  if (input.type === 'number' || SEARCH.test(words) || input.role === 'searchbox') return undefined
  if (hints.includes('username')) return 'username'
  const others = together(input)
  const at = others.indexOf(input)
  // The last text field before a password, or a form that asks for nothing but a name.
  if (others[at + 1]?.type === 'password') return 'username'
  const isAlone = others.filter(({ type }) => ['text', 'email', 'tel'].includes(type)).length === 1
  return isAlone && [input.name, input.id].some(word => NAME.test(word)) && isSignIn(input)
    ? 'username'
    : undefined
}

/** Tells the first step of signing in from a newsletter's form. */
const isSignIn = (input: HTMLInputElement) =>
  /log.?in|sign.?in|auth|account|session/i.test(`${location.pathname} ${input.form?.action ?? ''}`)

const of = (fields: ReadonlyArray<HTMLInputElement>, kind: FieldKind) =>
  fields.filter(field => kindOf(field) === kind)

const hintsOf = (input: HTMLInputElement) => input.autocomplete.split(' ')

const OLD = /current|old|existing/i

/** A password that someone makes up: the form says so, or asks for one twice, after the old one if it wants that too. */
export const isForNew = (input: HTMLInputElement) => {
  if (input.type !== 'password') return false
  if (hintsOf(input).includes('new-password')) return true
  if (hintsOf(input).includes('current-password')) return false
  const passwords = together(input).filter(field => kindOf(field) === 'password')
  if (passwords.length < 2) return false
  const [first] = passwords
  const asksForOld = passwords.length > 2 || OLD.test(`${first?.name} ${first?.id}`)
  return !(asksForOld && input === first)
}

/** Puts one made-up password into every password field that asks for a new one. */
export function fillNew(fields: ReadonlyArray<HTMLInputElement>, password: string) {
  for (const field of fields) if (isForNew(field)) setValue(field, password)
}

type Control = HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement

/** Everything that the owner's own fields may fill, with what each is called. */
function controlsOf(input: HTMLInputElement) {
  const all = groupOf(input).querySelectorAll<Control>('input, select, textarea')
  return [...all]
    .filter(
      control =>
        !control.disabled &&
        !['hidden', 'file'].includes(control.type) &&
        control.checkVisibility(),
    )
    .map(control => ({
      control,
      names: [control.name, control.id, control.ariaLabel, control.labels?.[0]?.textContent]
        .map(name => name?.trim().toLowerCase() ?? '')
        .filter(name => name !== ''),
    }))
}

/** What the form of a field asks for. */
export function wantsOf(input: HTMLInputElement) {
  const fields = together(input)
  return {
    password: of(fields, 'password').some(field => !isForNew(field)),
    code: of(fields, 'code').length > 0,
    names: [...new Set(controlsOf(input).flatMap(({ names }) => names))],
  }
}

/** What was typed, once there is a password in it. */
export function typedIn(fields: ReadonlyArray<HTMLInputElement>) {
  const passwords = of(fields, 'password').filter(field => field.value !== '')
  // An old password comes before the new one, which is often there twice.
  const password = passwords.find(isForNew) ?? passwords[1] ?? passwords[0]
  if (password === undefined) return undefined
  return {
    username: of(fields, 'username')[0]?.value ?? '',
    password: password.value,
    is_new: passwords.length > 1 || isForNew(password),
  }
}

function setValue(input: Control, value: string) {
  input.focus()
  if (input instanceof HTMLInputElement && ['checkbox', 'radio'].includes(input.type)) {
    // A click also tells the page, which may only listen for that.
    if (input.checked !== (value === 'true')) input.click()
    return
  }
  input.value = value
  input.dispatchEvent(new Event('input', { bubbles: true }))
  input.dispatchEvent(new Event('change', { bubbles: true }))
}

export function fillIn(
  input: HTMLInputElement,
  values: Readonly<{
    username: string
    password?: string
    code?: string
    own: ReadonlyArray<Readonly<{ name: string; value: string }>>
  }>,
) {
  const fields = together(input)
  const [username] = of(fields, 'username')
  const password = of(fields, 'password').find(field => !isForNew(field))
  const codes = of(fields, 'code')
  if (username !== undefined && values.username !== '') setValue(username, values.username)
  if (password !== undefined && values.password !== undefined) setValue(password, values.password)
  const controls = values.own.length === 0 ? [] : controlsOf(input)
  for (const { name, value } of values.own) {
    const found = controls.find(({ names }) => names.includes(name.trim().toLowerCase()))
    if (found !== undefined) setValue(found.control, value)
  }
  if (values.code === undefined) return
  const [first] = codes
  if (first === undefined) return
  if (first.maxLength !== 1) return setValue(first, values.code)
  // One field for each digit.
  const digits = fields.slice(fields.indexOf(first)).filter(field => field.maxLength === 1)
  for (const [at, digit] of [...values.code].entries()) {
    const field = digits[at]
    if (field !== undefined) setValue(field, digit)
  }
}
