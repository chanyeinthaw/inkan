import { Schema } from 'effect'
import { UiSchema } from 'effect/ui'
import { PopupAsk, View } from '../wire.ts'

const Page = Schema.Literals([
  'list',
  'entry',
  'form',
  'generator',
  'more',
  'devices',
  'approvals',
  'trash',
  'settings',
  'pin',
  'leave',
])
export type Page = typeof Page.Type

/** What to do with a value once it is there, which may take an approval. */
export const Pending = Schema.Struct({
  id: Schema.String,
  /** The field to copy, or empty to fill the page. */
  name: Schema.String,
  /** Shows it instead. */
  is_show: Schema.Boolean,
})
export type Pending = typeof Pending.Type

/** What is typed into the form, by field. */
const Draft = Schema.Record(Schema.String, Schema.String)
export type Draft = typeof Draft.Type

/** A field of one's own in the form. `old` is its name in the entry, or empty for a new one. */
const Extra = Schema.Struct({
  name: Schema.String,
  kind: Schema.Literals(['text', 'hidden', 'boolean']),
  value: Schema.String,
  old: Schema.String,
})
export type Extra = typeof Extra.Type

/** A value of a secret in the form. `old` is its name in the entry, and null for a new one. One without a name goes by the key. */
const Part = Schema.Struct({
  name: Schema.String,
  value: Schema.String,
  old: Schema.NullOr(Schema.String),
})
export type Part = typeof Part.Type

/** The open menu: what the list shows, or what can be new. */
const Menu = Schema.NullOr(Schema.Literals(['shown', 'new']))
export type Menu = typeof Menu.Type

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
  extras: Schema.Array(Extra),
  parts: Schema.Array(Part),
  kindOfNew: Schema.String,
  menu: Menu,
  /** The values of the entry that show, for how many seconds more, and its code with the seconds left. */
  values: Schema.Record(Schema.String, Schema.String),
  seconds: Schema.Finite,
  code: Schema.String,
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
  /** The background's answer to `what`. */
  Answered: { what: PopupAsk, view: Schema.NullOr(View) },
  Opened: { page: Page, id: Schema.String },
  Searched: { value: Schema.String },
  Picked: { kind: Schema.String },
  TypedAddress: { value: Schema.String },
  TypedPin: { value: Schema.String },
  Drafted: { name: Schema.String, value: Schema.String },
  /** Changes the field of one's own at `at`. */
  Extended: { at: Schema.Finite, extra: Schema.NullOr(Extra) },
  Valued: { at: Schema.Finite, part: Schema.NullOr(Part) },
  Choosing: { menu: Menu },
  ChoseKind: { kind: Schema.String },
  /** The view from before, which shows until the background answers. */
  Remembered: { view: Schema.NullOr(View) },
  HidValue: { name: Schema.String },
  Marked: {
    id: Schema.String,
    is: Schema.Boolean,
  },
  OpenedTab: {},
  Ignored: {},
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
