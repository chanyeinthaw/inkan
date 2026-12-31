import { Effect, Layer, Stream } from 'effect'
import { Subscription } from 'effect/ui'
import { BrowserHost, Html } from 'effect/ui/html'
import type { Value } from '../core/core.ts'
import { Ask, Close, Copy, Fill } from './commands.ts'
import { EMPTY, Message, Model, type Pending } from './model.ts'
import { popupView } from './views.ts'

const START: Model = {
  view: null,
  page: 'list',
  id: '',
  search: '',
  address: '',
  pin: '',
  draft: EMPTY,
  length: 20,
  has_numbers: true,
  has_symbols: true,
  generated: '',
  pending: null,
  isApproval: false,
  copied: '',
  error: null,
}

const look = Ask.make({ what: { ask: 'look', page: '' } })

const generate = ({ length, has_numbers, has_symbols }: Model) =>
  Ask.make({ what: { ask: 'generate', page: '', length, has_numbers, has_symbols } })

const entryOf = (model: Model, id: string) => model.view?.entries.find(entry => entry.id === id)

/** Copies what is known, and asks the background for the rest. */
function pursue(model: Model, { id, name }: Pending) {
  if (name === '') return Fill.make({ id, is_approval: model.isApproval })
  if (name === 'link') return Copy.make({ name, text: model.view?.joining?.link ?? '' })
  if (name === 'generated') return Copy.make({ name, text: model.generated })
  const entry = entryOf(model, id)
  if (name === 'username') return Copy.make({ name, text: entry?.username ?? '' })
  const field = entry?.fields.find(kept => kept.name === name)
  return field?.is_sealed === false
    ? Copy.make({ name, text: field.open ?? '' })
    : Ask.make({ what: { ask: 'read', page: '', id, name, is_approval: model.isApproval } })
}

/** The page's address without what follows its host. */
const originOf = (model: Model) => (model.view?.host ? `https://${model.view.host}` : '')

/** The form's fields that say something new. */
function draftOf(model: Model): ReadonlyArray<Value> {
  const { title, username, password, url } = model.draft
  const entry = entryOf(model, model.id)
  const all = [
    { name: 'title', value: title.trim(), old: entry?.title },
    { name: 'username', value: username, old: entry?.username },
    { name: 'urls', value: url.trim(), old: entry?.urls.join('\n') },
    { name: 'password', value: password, old: '' },
  ]
  return all
    .filter(({ value, old }) => value !== (old ?? ''))
    .map(({ name, value }) => ({ name, value }))
}

const Popup = Html.component({ name: 'Popup', model: Model, message: Message }).make({
  init: $ => $.set(START).run(Ask.make({ what: { ask: 'open', page: '' } })),
  subscriptions: () => [
    Subscription.make('look', Stream.tick('1 second').pipe(Stream.as(Message.Ticked()))),
  ],
  update: {
    Ticked: $ => $.run(look),
    Asked: ($, { what }) => $.evolve({ error: null }).run(Ask.make({ what })),
    Answered: ($, { ask, view }) => {
      if (view === null) return $.model
      const before = $.model.view?.asking
      const next = { ...$.model, view, error: ask === 'look' ? $.model.error : view.error }
      const { pending } = next
      if (ask === 'generate' && view.value !== null) {
        return next.page === 'form'
          ? $.set({ ...next, draft: { ...next.draft, password: view.value } })
          : $.set({ ...next, generated: view.value, copied: '' })
      }
      if (ask === 'read' && view.value !== null && pending !== null) {
        return $.set({ ...next, pending: null }).run(
          Copy.make({ name: pending.name, text: view.value }),
        )
      }
      if (ask === 'add' && view.error === null)
        return $.set({ ...next, page: 'list', draft: EMPTY })
      if (ask === 'pin')
        return $.set({ ...next, pin: '', page: view.error === null ? 'settings' : 'pin' })
      // Entered the PIN, or the approval came: what was wanted before goes on.
      const isUnlocked = ask === 'unlock' && view.pin === 'open'
      const isApproved = before?.state === 'waiting' && view.asking?.state === 'approved'
      if (ask === 'unlock') next.pin = ''
      if (isApproved && view.asking?.want === 'write') return $.set({ ...next, page: 'entry' })
      if (pending === null || !(isUnlocked || isApproved)) return $.set(next)
      // The background fills by itself once it may.
      if (isApproved && pending.name === '') return $.set(next).run(Close.make())
      return $.set(next).run(pursue(next, pending))
    },
    Opened: ($, { page, id }) => {
      const entry = entryOf($.model, id)
      const draft =
        entry === undefined
          ? { ...EMPTY, title: $.model.view?.host ?? '', url: originOf($.model) }
          : {
              title: entry.title,
              username: entry.username,
              password: '',
              url: entry.urls.join('\n'),
            }
      const next = { ...$.model, page, id, draft, pin: '', copied: '', error: null, pending: null }
      return page === 'generator' ? $.set(next).run(generate(next)) : $.set(next)
    },
    Searched: ($, { value }) => $.evolve({ search: value }),
    TypedAddress: ($, { value }) => $.evolve({ address: value, error: null }),
    TypedPin: ($, { value }) => {
      const pin = value.replaceAll(/\D/g, '').slice(0, 6)
      const next = $.evolve({ pin, error: null })
      const ask = $.model.page === 'pin' ? 'pin' : 'unlock'
      return pin.length === 6 ? next.run(Ask.make({ what: { ask, page: '', pin } })) : next
    },
    Drafted: ($, { name, value }) => $.evolve({ draft: { ...$.model.draft, [name]: value } }),
    ChangedLength: ($, { value }) =>
      $.evolve({ length: value }).run(generate({ ...$.model, length: value })),
    ToggledNumbers: $ => {
      const has_numbers = !$.model.has_numbers
      return $.evolve({ has_numbers }).run(generate({ ...$.model, has_numbers }))
    },
    ToggledSymbols: $ => {
      const has_symbols = !$.model.has_symbols
      return $.evolve({ has_symbols }).run(generate({ ...$.model, has_symbols }))
    },
    UsedGenerated: $ => $.run(generate($.model)),
    Submitted: $ => {
      const { model } = $
      if (model.view?.stage !== 'ready') {
        return $.run(Ask.make({ what: { ask: 'join', page: '', url: model.address } }))
      }
      const fields = draftOf(model)
      return model.id === ''
        ? $.run(
            Ask.make({
              what: { ask: 'add', page: '', fields: [{ name: 'kind', value: 'login' }, ...fields] },
            }),
          )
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
    Copied: ($, { name }) => $.evolve({ copied: name, pending: null }),
  },
  view: (h, model) => popupView(h, model),
})

const root = document.querySelector('#root')
if (root !== null) Effect.runFork(Layer.launch(BrowserHost.mount(Popup, {}, root)))
