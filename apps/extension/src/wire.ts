/** What the parts of the extension say to each other. */
import { Schema } from 'effect'
import { Entry, Value } from './core/core.ts'

/** Which kinds of fields a page shows. */
const Wants = Schema.Struct({ password: Schema.Boolean, code: Schema.Boolean })

// ---- From pages to the background ----

export const PageAsk = Schema.Union([
  /** The logins for this page, after someone clicked in a login field. */
  Schema.Struct({ page: Schema.Literal('matches') }),
  Schema.Struct({
    page: Schema.Literal('fill'),
    id: Schema.String,
    wants: Wants,
    is_approval: Schema.Boolean,
  }),
  Schema.Struct({ page: Schema.Literals(['cancel', 'open', 'save', 'dismiss']) }),
  /** A new password for a form that asks for one. */
  Schema.Struct({ page: Schema.Literal('generate') }),
  Schema.Struct({
    page: Schema.Literal('submitted'),
    username: Schema.String,
    password: Schema.String,
    /** The form asked for a new password. */
    is_new: Schema.Boolean,
  }),
])
export type PageAsk = typeof PageAsk.Type

export interface Match {
  readonly id: string
  readonly title: string
  readonly username: string
  readonly added_by?: string | undefined
}

export type Matches = Readonly<{ matches: ReadonlyArray<Match> }>

export type Generated = Readonly<{ password: string }>

/** What became of a wish to fill. The values themselves come as a `PageOrder`. */
export type Filling =
  | Readonly<{ state: 'filled' | 'locked' }>
  | Readonly<{ state: 'asking'; title: string; hours: number }>
  | Readonly<{ state: 'failed'; message: string }>

// ---- From the background or the popup to a page ----

export type PageOrder =
  /** Fills the login form as if its menu was used. Answers a `Filling`, or nothing without a form. */
  | Readonly<{ order: 'choose'; id: string; is_approval: boolean }>
  | Readonly<{ order: 'fill'; username: string; password?: string; code?: string }>
  | Readonly<{ order: 'refused'; message: string }>
  | Readonly<{ order: 'offer'; host: string; username: string; is_change: boolean }>

// ---- From the popup to the background, which answers with a `View` ----

const plain = Schema.Array(Value)

export const PopupAsk = Schema.Union([
  Schema.Struct({
    ask: Schema.Literals(['open', 'look', 'forget', 'cancel', 'lock', 'unpin']),
    page: Schema.String,
  }),
  Schema.Struct({ ask: Schema.Literal('join'), page: Schema.String, url: Schema.String }),
  /** The values of an entry. Without them in memory it asks for approval. */
  Schema.Struct({
    ask: Schema.Literal('read'),
    page: Schema.String,
    id: Schema.String,
    name: Schema.String,
    /** Asks the owner although a PIN is set. */
    is_approval: Schema.Boolean,
  }),
  Schema.Struct({
    ask: Schema.Literal('generate'),
    page: Schema.String,
    length: Schema.Finite,
    has_numbers: Schema.Boolean,
    has_symbols: Schema.Boolean,
  }),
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
  /** This browser's name in the vault, and where the vault is. */
  name: Schema.String,
  server: Schema.String,
  /** The host of the page, or empty when it is not a website. */
  host: Schema.String,
  joining: Schema.NullOr(Schema.Struct({ link: Schema.String, fingerprint: Schema.String })),
  entries: Schema.Array(Entry),
  matches: Schema.Array(Schema.String),
  pin: Schema.Literals(['off', 'locked', 'open']),
  asking: Schema.NullOr(
    Schema.Struct({
      want: Schema.Literals(['read', 'write', 'vault']),
      title: Schema.String,
      hours: Schema.Finite,
      state: AskingState,
    }),
  ),
  error: Schema.NullOr(Schema.String),
  /** What was read or generated. */
  value: Schema.NullOr(Schema.String),
})
export type View = typeof View.Type
