/** Finds the login fields of a page, and fills them. */

export type FieldKind = 'username' | 'password' | 'code'

const CODE = /otp|totp|2fa|mfa|one.?time|(verification|auth|security).?code/i
const NAME = /user.?name|^user$|login|e.?mail|^account$/i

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

/** The fields that belong together: a form's, or all of the page's when there is no form. */
export const together = (input: HTMLInputElement): ReadonlyArray<HTMLInputElement> =>
  [...(input.form ?? document).querySelectorAll('input')].filter(isShown)

export function kindOf(input: HTMLInputElement): FieldKind | undefined {
  const hints = input.autocomplete.split(' ')
  const words = `${input.name} ${input.id}`
  if (hints.includes('one-time-code')) return 'code'
  if (input.type === 'password') return CODE.test(words) ? 'code' : 'password'
  if (!['text', 'email', 'tel', 'number'].includes(input.type)) return undefined
  if (CODE.test(words)) return 'code'
  if (input.type === 'number') return undefined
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

export const wantsOf = (fields: ReadonlyArray<HTMLInputElement>) => ({
  password: of(fields, 'password').some(field => !isForNew(field)),
  code: of(fields, 'code').length > 0,
})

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

function setValue(input: HTMLInputElement, value: string) {
  input.focus()
  input.value = value
  input.dispatchEvent(new Event('input', { bubbles: true }))
  input.dispatchEvent(new Event('change', { bubbles: true }))
}

export function fillIn(
  fields: ReadonlyArray<HTMLInputElement>,
  values: Readonly<{ username: string; password?: string; code?: string }>,
) {
  const [username] = of(fields, 'username')
  const password = of(fields, 'password').find(field => !isForNew(field))
  const codes = of(fields, 'code')
  if (username !== undefined && values.username !== '') setValue(username, values.username)
  if (password !== undefined && values.password !== undefined) setValue(password, values.password)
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
