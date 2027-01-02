/** What the parts of the extension say to each other. */
import { Option, Schema } from 'effect'
import type { MadePasskey, UsedPasskey } from './page/channel.ts'
import { Device, Entry, Past, Progress, Request, Value } from './core/core.ts'

/** Which kinds of fields a page shows. */
const Wants = Schema.Struct({
  password: Schema.Boolean,
  code: Schema.Boolean,
  /** What its other fields are called, in small letters. */
  names: Schema.Array(Schema.String),
})

// ---- From pages to the background ----

/** A login's website, when it is one on the internet. */
export function siteOf(urls: ReadonlyArray<string>): string | undefined {
  const [url = ''] = urls
  const address = url.includes('://') ? url : `https://${url}`
  const host = URL.canParse(address) ? new URL(address).hostname : ''
  return /^[a-z\d.-]+\.[a-z\d-]*[a-z][a-z\d-]*$/.test(host) ? host : undefined
}

/** Where the icon of a website is on disk. */
export const iconKey = (site: string) => `icon:${site}`

export const PageAsk = Schema.Union([
  /** The logins for this page, after someone clicked in a login field. */
  Schema.Struct({ page: Schema.Literal('matches') }),
  Schema.Struct({
    page: Schema.Literal('fill'),
    id: Schema.String,
    wants: Wants,
    is_approval: Schema.Boolean,
  }),
  Schema.Struct({ page: Schema.Literals(['cancel', 'open']) }),
  /** What the owner said to an offer. */
  Schema.Struct({ page: Schema.Literals(['save', 'dismiss']), id: Schema.String }),
  /** A new password for a form that asks for one. */
  Schema.Struct({ page: Schema.Literal('generate') }),
  Schema.Struct({
    page: Schema.Literal('submitted'),
    username: Schema.String,
    password: Schema.String,
    /** The form asked for a new password. */
    is_new: Schema.Boolean,
  }),
  /** The passkeys for a website that this page says it is. */
  Schema.Struct({ page: Schema.Literal('passkeys'), rp: Schema.String }),
  Schema.Struct({
    page: Schema.Literal('passkey.make'),
    rp: Schema.String,
    title: Schema.String,
    user: Schema.String,
    handle: Schema.String,
    challenge: Schema.String,
    /** The login that it goes into, or empty for a new one. */
    entry: Schema.String,
  }),
  /** Signs in with one. With `is_waiting` it only looks whether the owner answered. */
  Schema.Struct({
    page: Schema.Literal('passkey'),
    rp: Schema.String,
    challenge: Schema.String,
    entry: Schema.String,
    credential: Schema.String,
    is_approval: Schema.Boolean,
    is_waiting: Schema.Boolean,
  }),
])
export type PageAsk = typeof PageAsk.Type

export interface Match {
  readonly id: string
  readonly title: string
  readonly username: string
  readonly added_by?: string | undefined
  /** The icon of its website, as an address with the picture in it. */
  readonly icon?: string | undefined
}

export type Matches = Readonly<{ matches: ReadonlyArray<Match> }>

const readNote = Schema.decodeUnknownOption(
  Schema.fromJsonString(Schema.Struct({ rp: Schema.String, user: Schema.String })),
)

const readKeyNote = Schema.decodeUnknownOption(
  Schema.fromJsonString(
    Schema.Struct({
      about: Schema.String,
      public: Schema.optionalKey(Schema.String),
      fingerprint: Schema.optionalKey(Schema.String),
      until: Schema.optionalKey(Schema.Finite),
    }),
  ),
)

/** What the open text of a key file says of it, such as `SSH, Ed25519`. */
export const keyNote = (open: string | undefined) => Option.getOrUndefined(readKeyNote(open))

/** What the open text of a passkey's field says: its website and whom it signs in. */
export const passkeyNote = (open: string | undefined) => Option.getOrUndefined(readNote(open))

export interface Passkey {
  readonly entry: string
  readonly credential: string
  readonly title: string
  readonly user: string
}

declare global {
  /** Passkeys that the menu of a login field offers. Only the extension's own scripts see it. */
  var inkanPasskeys:
    | Readonly<{ passkeys: ReadonlyArray<Passkey>; choose: (passkey: Passkey) => void }>
    | undefined
}

/**
 * `is_allowed` says whether the page may use passkeys of the website that it named. `logins` are those for the page that
 * a new one can go into.
 */
export type Passkeys = Readonly<{
  is_allowed: boolean
  passkeys: ReadonlyArray<Passkey>
  logins: ReadonlyArray<Readonly<{ id: string; title: string; username: string }>>
}>

/** Where making or using a passkey stands. */
export type PasskeyStep =
  | Readonly<{ state: 'done'; done: MadePasskey | UsedPasskey }>
  | Readonly<{ state: 'asking' | 'locked' }>
  | Readonly<{ state: 'failed'; message: string }>

export type Generated = Readonly<{ password: string }>

/** What became of a wish to fill. The values themselves come as a `PageOrder`. */
export type Filling =
  | Readonly<{ state: 'filled' | 'locked' }>
  | Readonly<{ state: 'asking'; title: string }>
  | Readonly<{ state: 'failed'; message: string }>

// ---- From the background or the popup to a page ----

export type PageOrder =
  /** Fills the login form as if its menu was used. Answers a `Filling`, or nothing without a form. */
  | Readonly<{ order: 'choose'; id: string; is_approval: boolean }>
  | Readonly<{
      order: 'fill'
      username: string
      password?: string
      code?: string
      /** Fields of the owner's own that the page has, by name. */
      own: ReadonlyArray<Value>
    }>
  | Readonly<{ order: 'refused'; message: string }>
  | Readonly<{ order: 'offer'; id: string; host: string; username: string; is_change: boolean }>

// ---- From the popup to the background, which answers with a `View` ----

const plain = Schema.Array(Value)

export const PopupAsk = Schema.Union([
  Schema.Struct({ ask: Schema.Literal('end-session'), page: Schema.String, id: Schema.String }),
  Schema.Struct({
    ask: Schema.Literals([
      'open',
      'look',
      'forget',
      'cancel',
      'lock',
      'unpin',
      'clear',
      'requests',
      'join-here',
    ]),
    page: Schema.String,
  }),
  Schema.Struct({ ask: Schema.Literal('join'), page: Schema.String, link: Schema.String }),
  /** The values of an entry. Without them in memory it asks for approval. */
  Schema.Struct({
    ask: Schema.Literal('read'),
    page: Schema.String,
    id: Schema.String,
    name: Schema.String,
    /** Asks the owner although a PIN is set. */
    is_approval: Schema.Boolean,
    /** Of a one-time code its address instead, which makes the codes that follow too. */
    is_raw: Schema.Boolean,
  }),
  /** The content of an entry's file, in base64 as messages carry text. Needs the same as `read`. */
  Schema.Struct({
    ask: Schema.Literal('file'),
    page: Schema.String,
    id: Schema.String,
    file: Schema.String,
    is_approval: Schema.Boolean,
  }),
  /** The code of an address now, and its seconds left. */
  Schema.Struct({ ask: Schema.Literal('code'), page: Schema.String, address: Schema.String }),
  Schema.Struct({
    ask: Schema.Literal('generate'),
    page: Schema.String,
    length: Schema.Finite,
    has_numbers: Schema.Boolean,
    has_symbols: Schema.Boolean,
    avoids_lookalikes: Schema.Boolean,
    min_numbers: Schema.Finite,
    min_symbols: Schema.Finite,
  }),
  Schema.Struct({
    ask: Schema.Literal('passphrase'),
    page: Schema.String,
    count: Schema.Finite,
    separator: Schema.String,
    is_capitalized: Schema.Boolean,
    has_number: Schema.Boolean,
  }),
  /** Remembers a password that was copied from the generator. */
  Schema.Struct({ ask: Schema.Literal('keep'), page: Schema.String, password: Schema.String }),
  /** One of those, which takes the PIN. */
  Schema.Struct({ ask: Schema.Literal('reveal'), page: Schema.String, id: Schema.String }),
  Schema.Struct({ ask: Schema.Literal('add'), page: Schema.String, fields: plain }),
  Schema.Struct({
    ask: Schema.Literal('change'),
    page: Schema.String,
    id: Schema.String,
    fields: plain,
  }),
  Schema.Struct({
    ask: Schema.Literals(['unlock', 'pin']),
    page: Schema.String,
    pin: Schema.String,
  }),
])
export type PopupAsk = typeof PopupAsk.Type

export const AskingState = Schema.Literals(['waiting', 'approved', 'denied', 'expired'])

export const View = Schema.Struct({
  stage: Schema.Literals(['new', 'joining', 'ready', 'removed']),
  /** This browser's name in the vault, and how it reaches the others: a device on this computer or a relay. */
  name: Schema.String,
  through: Schema.String,
  /** The Mac app may be on this computer. */
  is_mac: Schema.Boolean,
  /** The host of the page, or empty when it is not a website. */
  host: Schema.String,
  fingerprint: Schema.String,
  /** The vault on its way. */
  getting: Schema.NullOr(Progress),
  /** Why others cannot be reached, or empty. */
  trouble: Schema.String,
  /** The devices that are there now. */
  online: Schema.Array(Schema.String),
  /** Whether the vault holds something that only a newer version can read. */
  has_newer: Schema.Boolean,
  /** Those in the trash too. */
  entries: Schema.Array(Entry),
  devices: Schema.Array(Device),
  requests: Schema.Array(Request),
  matches: Schema.Array(Schema.String),
  pin: Schema.Literals(['off', 'locked', 'open']),
  asking: Schema.NullOr(
    Schema.Struct({
      want: Schema.Literals(['read', 'write', 'vault']),
      title: Schema.String,
      state: AskingState,
    }),
  ),
  /** The passwords that were made and used, the newest first. */
  made: Schema.Array(Past),
  error: Schema.NullOr(Schema.String),
  /** What was read, downloaded or generated. */
  value: Schema.NullOr(Schema.String),
})
export type View = typeof View.Type
