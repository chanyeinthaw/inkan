/** The fields of each kind of entry, in the order of its form. */
type Field = Readonly<{
  name: string
  label: string
  isSealed: boolean
  /** Takes several lines. */
  isLong?: boolean
  hint?: string
}>

const open = (name: string, label: string, hint?: string): Field => ({
  name,
  label,
  isSealed: false,
  ...(hint === undefined ? undefined : { hint }),
})
const sealed = (name: string, label: string, hint?: string): Field => ({
  name,
  label,
  isSealed: true,
  ...(hint === undefined ? undefined : { hint }),
})

const title = open('title', 'Title')
const tags = open('tags', 'Tags', 'work, home')
const note: Field = { name: 'note', label: 'Note', isSealed: true, isLong: true }
const key = open('key', 'Key', 'cloudflare/api-token')
const keyFile: Field = { name: 'keyfile', label: 'Key file', isSealed: true, isLong: true }
const hint = open('hint', 'Hint')

const FORMS: Readonly<Record<string, ReadonlyArray<Field>>> = {
  login: [
    title,
    open('username', 'Username'),
    sealed('password', 'Password'),
    sealed('otp', 'Code', 'otpauth:// or secret'),
    { name: 'urls', label: 'Websites', isSealed: false, isLong: true },
    note,
    tags,
  ],
  card: [
    title,
    sealed('holder', 'Name'),
    open('brand', 'Brand'),
    sealed('number', 'Number'),
    sealed('expiry', 'Expires', '04/29'),
    sealed('cvv', 'CVV'),
    note,
    tags,
  ],
  secret: [title, key, hint, tags],
  key: [
    title,
    open('key', 'Path', 'github/ssh'),
    keyFile,
    sealed('passphrase', 'Passphrase'),
    note,
    tags,
  ],
  note: [title, note, tags],
}

export const formOf = (kind: string): ReadonlyArray<Field> => FORMS[kind] ?? []

export const KINDS = [
  ['login', 'Login'],
  ['card', 'Card'],
  ['secret', 'Secret'],
  ['key', 'Key'],
  ['note', 'Note'],
] as const
export const kindName = (kind: string) => KINDS.find(([name]) => name === kind)?.[1] ?? 'Entry'
