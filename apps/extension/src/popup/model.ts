import { Schema } from 'effect'
import { UiSchema } from 'effect/ui'
import { PopupAsk, View } from '../wire.ts'

const Page = Schema.Literals(['list', 'entry', 'form', 'generator', 'settings', 'pin', 'leave'])
export type Page = typeof Page.Type

/** What to do with a value once it is there, which may take an approval. */
export const Pending = Schema.Struct({
  id: Schema.String,
  /** The field to copy, or empty to fill the page. */
  name: Schema.String,
})
export type Pending = typeof Pending.Type

const Draft = Schema.Struct({
  title: Schema.String,
  username: Schema.String,
  password: Schema.String,
  url: Schema.String,
})
export type Draft = typeof Draft.Type
export const EMPTY: Draft = { title: '', username: '', password: '', url: '' }

export const Model = Schema.Struct({
  view: Schema.NullOr(View),
  page: Page,
  /** The entry that shows, or that the form changes. Empty for a new one. */
  id: Schema.String,
  search: Schema.String,
  /** The kind of entries that the list shows, or empty for all. */
  kind: Schema.String,
  address: Schema.String,
  pin: Schema.String,
  draft: Draft,
  length: Schema.Finite,
  has_numbers: Schema.Boolean,
  has_symbols: Schema.Boolean,
  avoids_lookalikes: Schema.Boolean,
  min_numbers: Schema.Finite,
  min_symbols: Schema.Finite,
  isPhrase: Schema.Boolean,
  words: Schema.Finite,
  separator: Schema.String,
  is_capitalized: Schema.Boolean,
  has_number: Schema.Boolean,
  /** The generated password that went into the history last. */
  kept: Schema.String,
  /** A password of the history that was opened. */
  shown: Schema.NullOr(Schema.Struct({ id: Schema.String, password: Schema.String })),
  /** The icons of websites by name. */
  icons: Schema.Record(Schema.String, Schema.String),
  generated: Schema.String,
  pending: Schema.NullOr(Pending),
  /** Chose to be asked although there is a PIN. */
  isApproval: Schema.Boolean,
  /** The field that was copied last. */
  copied: Schema.String,
  error: Schema.NullOr(Schema.String),
})
export type Model = typeof Model.Type

export const Message = UiSchema.TaggedEnum({
  Ticked: {},
  Asked: { what: PopupAsk },
  Answered: { ask: Schema.String, view: Schema.NullOr(View) },
  Opened: { page: Page, id: Schema.String },
  Searched: { value: Schema.String },
  Picked: { kind: Schema.String },
  TypedAddress: { value: Schema.String },
  TypedPin: { value: Schema.String },
  Drafted: {
    name: Schema.Literals(['title', 'username', 'password', 'url']),
    value: Schema.String,
  },
  ChangedLength: { value: Schema.Finite },
  Toggled: {
    name: Schema.Literals([
      'has_numbers',
      'has_symbols',
      'avoids_lookalikes',
      'is_capitalized',
      'has_number',
      'isPhrase',
    ]),
  },
  Counted: { name: Schema.Literals(['min_numbers', 'min_symbols', 'words']), value: Schema.Finite },
  Separated: { value: Schema.String },
  Revealed: { id: Schema.String },
  Hid: {},
  FoundIcons: { icons: Schema.Record(Schema.String, Schema.String) },
  UsedGenerated: {},
  Submitted: {},
  Chose: { what: Pending },
  ChoseApproval: {},
  Cancelled: {},
  Filled: { state: Schema.String, message: Schema.String },
  Copied: { name: Schema.String },
})
export type Message = typeof Message.Type
