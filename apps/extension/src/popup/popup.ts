import { Effect, Layer, Stream } from 'effect'
import { Subscription } from 'effect/ui'
import { BrowserHost, Html } from 'effect/ui/html'
import type { Entry, Value } from '../core/core.ts'
import { Ask, Close, Copy, Fill, Icons, OpenTab, Recall, Remember, Save } from './commands.ts'
import { formOf } from './form.ts'
import { type Extra, Message, Model, type Part, type Pending } from './model.ts'
import { keyNote } from '../wire.ts'
import { popupView } from './views.ts'

const START: Model = {
  view: null,
  page: 'list',
  id: '',
  search: '',
  kind: '',
  address: '',
  pin: '',
  draft: {},
  extras: [],
  parts: [],
  kindOfNew: 'login',
  menu: null,
  values: {},
  seconds: 0,
  code: '',
  length: 20,
  has_numbers: true,
  has_symbols: true,
  avoids_lookalikes: false,
  min_numbers: 1,
  min_symbols: 1,
  isPhrase: false,
  words: 6,
  separator: '-',
  is_capitalized: true,
  has_number: false,
  kept: '',
  shown: null,
  icons: {},
  generated: '',
  pending: null,
  isApproval: false,
  copied: '',
  error: null,
}

const look = Ask.make({ what: { ask: 'look', page: '' } })

const generate = (model: Model) => {
  const { length, has_numbers, has_symbols, avoids_lookalikes, min_numbers, min_symbols } = model
  const { words: count, separator, is_capitalized, has_number } = model
  // The form of a login always gets a password.
  return model.isPhrase && model.page === 'generator'
    ? Ask.make({
        what: { ask: 'passphrase', page: '', count, separator, is_capitalized, has_number },
      })
    : Ask.make({
        what: {
          ask: 'generate',
          page: '',
          length,
          has_numbers,
          has_symbols,
          avoids_lookalikes,
          min_numbers,
          min_symbols,
        },
      })
}

const FILE = 'file:'

const entryOf = (model: Model, id: string) => model.view?.entries.find(entry => entry.id === id)

/** Copies what is known, and asks the background for the rest. */
function pursue(model: Model, { id, name, is_show }: Pending) {
  if (name === '') return Fill.make({ id, is_approval: model.isApproval })
  if (name === 'log') return Copy.make({ name, text: '' })
  if (name === 'generated') return Copy.make({ name, text: model.generated })
  if (name === 'shown') return Copy.make({ name, text: model.shown?.password ?? '' })
  if (name.startsWith(FILE)) {
    const file = name.slice(FILE.length)
    return Ask.make({ what: { ask: 'file', page: '', id, file, is_approval: model.isApproval } })
  }
  const entry = entryOf(model, id)
  if (name === 'username') return Copy.make({ name, text: entry?.username ?? '' })
  if (name === 'key') return Copy.make({ name, text: entry?.key ?? '' })
  if (name === 'public' || name === 'fingerprint') {
    const note = keyNote(entry?.fields.find(field => field.name === 'keyfile')?.open)
    return Copy.make({ name, text: note?.[name] ?? '' })
  }
  const field = entry?.fields.find(kept => kept.name === name)
  return field?.is_sealed === false
    ? Copy.make({ name, text: field.open ?? '' })
    : Ask.make({
        what: { ask: 'read', page: '', id, name, is_approval: model.isApproval, is_raw: is_show },
      })
}

/** The page's address without what follows its host. */
const originOf = (model: Model) => (model.view?.host ? `https://${model.view.host}` : '')

const linesOf = (text: string, by: string) =>
  text
    .split(by)
    .map(line => line.trim())
    .filter(line => line !== '')
    .join('\n')

/** What the form says in the open about an entry now. */
function openOf(entry: Entry | undefined): Record<string, string> {
  if (entry === undefined) return {}
  const { title, username, key, hint, urls, tags, fields } = entry
  const brand = fields.find(({ name }) => name === 'brand')?.open ?? ''
  return { title, username, key, hint, urls: urls.join('\n'), tags: tags.join(', '), brand }
}

const kindOfExtra = (open: string | undefined): Extra['kind'] =>
  open?.startsWith('boolean:') ? 'boolean' : open === 'hidden' ? 'hidden' : 'text'

const extrasOf = (entry: Entry | undefined): ReadonlyArray<Extra> =>
  (entry?.fields ?? [])
    .filter(({ name, open }) => name.startsWith('x:') && !open?.startsWith('linked:'))
    .map(({ name, open }) => ({
      name: name.slice(2),
      old: name.slice(2),
      kind: kindOfExtra(open),
      value: open?.startsWith('boolean:') ? open.slice('boolean:'.length) : '',
    }))

/** The form's fields that say something new. An encrypted one that was left empty stays as it is. */
function draftOf(model: Model): ReadonlyArray<Value> {
  const entry = entryOf(model, model.id)
  const before = openOf(entry)
  const { draft, extras } = model
  const changed = formOf(entry?.kind ?? model.kindOfNew)
    .filter(({ name, isSealed }) => {
      const now = draft[name] ?? ''
      return isSealed ? now !== '' : now.trim() !== (before[name] ?? '')
    })
    .map(({ name }) => {
      const now = draft[name] ?? ''
      if (name === 'urls') return { name, value: linesOf(now, '\n') }
      if (name === 'tags') return { name, value: linesOf(now, ',') }
      return { name, value: now }
    })
  const own = extras.flatMap(({ name, kind, value, old }): ReadonlyArray<Value> => {
    const clean = name.trim()
    if (clean === '' || (value === '' && (old === '' || kind !== 'boolean'))) return []
    return [{ name: `x:${clean}`, value, kind }]
  })
  const wasThere = extrasOf(entry)
  const gone = wasThere
    .filter(({ old }) => !extras.some(extra => extra.name.trim() === old))
    .map(({ old }) => ({ name: `x:${old}`, value: '', kind: 'text' }))
  const same = (one: Value) =>
    wasThere.some(
      extra =>
        `x:${extra.old}` === one.name && extra.kind === 'boolean' && extra.value === one.value,
    )
  const parts = model.parts.flatMap(({ name, value }) =>
    value === '' ? [] : [{ name: partField(name.trim()), value }],
  )
  const lost = partsOf(entry)
    .filter(({ old }) => !model.parts.some(part => part.old === old))
    .map(({ name }) => ({ name: partField(name), value: '' }))
  return [...changed, ...lost, ...parts, ...own.filter(one => !same(one)), ...gone]
}

const PART = 'part:'
const partField = (name: string) => (name === '' ? 'value' : `${PART}${name}`)

/** The values that a secret has, of which only the names are known here. */
const partsOf = (entry: Entry | undefined): ReadonlyArray<Part> =>
  (entry?.kind === 'secret' ? entry.fields : [])
    .filter(({ name, is_sealed }) => is_sealed && (name === 'value' || name.startsWith(PART)))
    .map(({ name }) => (name === 'value' ? '' : name.slice(PART.length)))
    .map(name => ({ name, value: '', old: name }))

const NEW_PART: Part = { name: '', value: '', old: null }

/** What is wrong with the values of a secret, before it is saved. */
function partProblem(parts: ReadonlyArray<Part>): string | null {
  const names = parts.map(({ name }) => name.trim())
  if (parts.some(({ value, old }) => value === '' && old === null)) return 'Give it a value'
  if (names.some(name => name !== '' && !/^[A-Za-z_][A-Za-z0-9_]*$/.test(name)))
    return 'A variable has letters, numbers and _'
  // One that is there already without a name keeps going by the key.
  const isUnnamed =
    parts.length > 1 && parts.some(({ name, old }) => name.trim() === '' && old !== '')
  return new Set(names).size === names.length && !isUnnamed
    ? null
    : 'Give each value a variable of its own'
}

const wait = { values: {}, seconds: 0, code: '' } as const

const Popup = Html.component({ name: 'Popup', model: Model, message: Message }).make({
  init: $ => $.set(START).run(Recall.make(), Ask.make({ what: { ask: 'open', page: '' } })),
  subscriptions: () => [
    Subscription.make('look', Stream.tick('1 second').pipe(Stream.as(Message.Ticked()))),
  ],
  update: {
    Ticked: $ => {
      const seconds = Math.max($.model.seconds - 1, 0)
      // What was shown hides after half a minute.
      const next = $.model.seconds === 0 ? $ : $.evolve(seconds === 0 ? wait : { seconds })
      const address = seconds > 0 ? $.model.values['otp'] : undefined
      if (address !== undefined) {
        return next.run(look, Ask.make({ what: { ask: 'code', page: '', address } }))
      }
      return $.model.page === 'list' ? next.run(look, Icons.make()) : next.run(look)
    },
    Ignored: $ => $.model,
    Remembered: ($, { view }) =>
      $.model.view === null && view !== null ? $.evolve({ view }) : $.model,
    Asked: ($, { what }) => $.evolve({ error: null }).run(Ask.make({ what })),
    Answered: ($, { what, view }) => {
      if (view === null) return $.model
      const { ask } = what
      const before = $.model.view?.asking
      const next = { ...$.model, view, error: ask === 'look' ? $.model.error : view.error }
      const { pending } = next
      if (ask === 'reveal' && view.value !== null && next.shown !== null) {
        return $.set({ ...next, shown: { ...next.shown, password: view.value } })
      }
      if ((ask === 'generate' || ask === 'passphrase') && view.value !== null) {
        return next.page === 'form'
          ? $.set({ ...next, draft: { ...next.draft, password: view.value } })
          : $.set({ ...next, generated: view.value, copied: '' })
      }
      if (ask === 'code') return $.set({ ...next, code: view.value ?? '' })
      if (what.ask === 'file' && (view.error !== null || view.value !== null)) {
        const name = FILE + what.file
        // Another one may have been chosen meanwhile.
        const isLast = pending?.id === what.id && pending.name === name
        const then = $.set(isLast ? { ...next, pending: null } : next)
        if (view.value === null) return then
        const about = entryOf(next, what.id)?.files.find(({ id }) => id === what.file)
        return then.run(Save.make({ name, title: about?.name ?? '', text: view.value }))
      }
      const isWanted =
        what.ask === 'read' &&
        pending?.id === what.id &&
        pending.name === what.name &&
        pending.is_show === what.is_raw
      if (isWanted && view.value !== null && pending.is_show) {
        const values = { ...next.values, [pending.name]: view.value }
        const shown = { ...next, pending: null, values, seconds: 30 }
        return pending.name === 'otp'
          ? $.set(shown).run(Ask.make({ what: { ask: 'code', page: '', address: view.value } }))
          : $.set(shown)
      }
      if (isWanted && view.value !== null) {
        return $.set({ ...next, pending: null }).run(
          Copy.make({ name: pending.name, text: view.value }),
        )
      }
      if (ask === 'add' && view.error === null)
        return $.set({ ...next, page: 'list', draft: {}, extras: [], parts: [] }).run(
          Remember.make({ view }),
        )
      if (ask === 'pin')
        return $.set({ ...next, pin: '', page: view.error === null ? 'settings' : 'pin' })
      // Entered the PIN, or the approval came: what was wanted before goes on.
      const isUnlocked = ask === 'unlock' && view.pin === 'open'
      const isApproved = before?.state === 'waiting' && view.asking?.state === 'approved'
      if (ask === 'unlock') next.pin = ''
      if (isApproved && view.asking?.want === 'write') {
        const isGone = view.entries.find(entry => entry.id === next.id)?.is_trashed === true
        return $.set({ ...next, page: isGone || next.page === 'trash' ? 'list' : 'entry' }).run(
          Remember.make({ view }),
        )
      }
      if (pending === null || !(isUnlocked || isApproved)) {
        return ask === 'look' ? $.set(next) : $.set(next).run(Remember.make({ view }))
      }
      // The background fills by itself once it may.
      if (isApproved && pending.name === '') return $.set(next).run(Close.make())
      return $.set(next).run(pursue(next, pending))
    },
    Opened: ($, { page, id }) => {
      const entry = entryOf($.model, id)
      const draft: Record<string, string> =
        entry === undefined
          ? $.model.kindOfNew === 'login'
            ? { title: $.model.view?.host ?? '', urls: originOf($.model) }
            : {}
          : openOf(entry)
      const next = {
        ...$.model,
        page,
        id,
        draft,
        extras: page === 'form' ? extrasOf(entry) : [],
        parts: page === 'form' ? partsOf(entry) : [],
        menu: null,
        ...wait,
        pin: '',
        copied: '',
        error: null,
        pending: null,
        shown: null,
      }
      if (page === 'approvals') {
        return $.set(next).run(Ask.make({ what: { ask: 'requests', page: '' } }))
      }
      return page === 'generator' ? $.set(next).run(generate(next)) : $.set(next)
    },
    Searched: ($, { value }) => $.evolve({ search: value }),
    Picked: ($, { kind }) => $.evolve({ kind, menu: null }),
    TypedAddress: ($, { value }) => $.evolve({ address: value, error: null }),
    TypedPin: ($, { value }) => {
      const pin = value.replaceAll(/\D/g, '').slice(0, 6)
      const next = $.evolve({ pin, error: null })
      const ask = $.model.page === 'pin' ? 'pin' : 'unlock'
      return pin.length === 6 ? next.run(Ask.make({ what: { ask, page: '', pin } })) : next
    },
    Drafted: ($, { name, value }) => $.evolve({ draft: { ...$.model.draft, [name]: value } }),
    Extended: ($, { at, extra }) => {
      const extras = [...$.model.extras]
      if (extra === null) extras.splice(at, 1)
      else extras[at] = extra
      return $.evolve({ extras })
    },
    Valued: ($, { at, part }) => {
      const parts = [...$.model.parts]
      if (part === null) parts.splice(at, 1)
      else parts[at] = part
      return $.evolve({ parts, error: null })
    },
    Choosing: ($, { menu }) => $.evolve({ menu }),
    ChoseKind: ($, { kind }) => {
      const draft: Record<string, string> =
        kind === 'login' ? { title: $.model.view?.host ?? '', urls: originOf($.model) } : {}
      return $.evolve({
        kindOfNew: kind,
        menu: null,
        page: 'form',
        id: '',
        draft,
        extras: [],
        parts: kind === 'secret' ? [NEW_PART] : [],
        error: null,
      })
    },
    HidValue: ($, { name }) => {
      const { [name]: _, ...values } = $.model.values
      return $.evolve({ values, code: name === 'otp' ? '' : $.model.code })
    },
    Marked: ($, { id, is }) =>
      $.evolve({ id, error: null }).run(
        Ask.make({
          what: {
            ask: 'change',
            page: '',
            id,
            fields: [{ name: 'trashed', value: is ? '1' : '' }],
          },
        }),
      ),
    OpenedTab: $ => $.run(OpenTab.make()),
    ChangedLength: ($, { value }) =>
      $.evolve({ length: value }).run(generate({ ...$.model, length: value })),
    Toggled: ($, { name }) => {
      const next = { ...$.model, [name]: !$.model[name] }
      return $.set(next).run(generate(next))
    },
    Counted: ($, { name, value }) => {
      const next = { ...$.model, [name]: value }
      return $.set(next).run(generate(next))
    },
    Separated: ($, { value }) => {
      const next = { ...$.model, separator: value }
      return $.set(next).run(generate(next))
    },
    Revealed: ($, { id }) =>
      $.evolve({ shown: { id, password: '' }, error: null }).run(
        Ask.make({ what: { ask: 'reveal', page: '', id } }),
      ),
    Hid: $ => $.evolve({ shown: null }),
    FoundIcons: ($, { icons }) =>
      Object.keys(icons).length === Object.keys($.model.icons).length
        ? $.model
        : $.evolve({ icons }),
    UsedGenerated: $ => $.run(generate($.model)),
    Submitted: $ => {
      const { model } = $
      if (model.view?.stage !== 'ready') {
        return $.run(Ask.make({ what: { ask: 'join', page: '', link: model.address } }))
      }
      const error = partProblem(model.parts)
      if (error !== null) return $.evolve({ error })
      const fields = draftOf(model)
      return model.id === ''
        ? $.run(
            Ask.make({
              what: {
                ask: 'add',
                page: '',
                fields: [{ name: 'kind', value: model.kindOfNew }, ...fields],
              },
            }),
          )
        : fields.length === 0
          ? $.evolve({ page: 'entry' })
          : $.run(Ask.make({ what: { ask: 'change', page: '', id: model.id, fields } }))
    },
    Chose: ($, { what }) =>
      $.evolve({ pending: what, error: null, copied: '' }).run(pursue($.model, what)),
    ChoseApproval: $ => {
      const next = { ...$.model, isApproval: true, error: null }
      return next.pending === null ? $.set(next) : $.set(next).run(pursue(next, next.pending))
    },
    Cancelled: $ =>
      $.evolve({ pending: null }).run(Ask.make({ what: { ask: 'cancel', page: '' } })),
    Filled: ($, { state, message }) => {
      if (state === 'filled') return $.run(Close.make())
      return state === 'failed' ? $.evolve({ error: message, pending: null }) : $.run(look)
    },
    Copied: ($, { name }) => {
      const { generated: password, kept, pending } = $.model
      const next = $.evolve({ copied: name, pending: pending?.name === name ? null : pending })
      // Copying is using, and what was used is kept.
      return name === 'generated' && password !== kept
        ? next
            .evolve({ kept: password })
            .run(Ask.make({ what: { ask: 'keep', page: '', password } }))
        : next
    },
  },
  view: (h, model) => popupView(h, model),
})

// In a tab of its own it has the room of a page.
if (location.hash === '#page') document.body.classList.add('page')

const root = document.querySelector('#root')
if (root !== null) Effect.runFork(Layer.launch(BrowserHost.mount(Popup, {}, root)))
