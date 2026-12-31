import type { Html } from 'effect/ui/html'
import { encode } from 'uqr'
import type { Entry } from '../core/core.ts'
import type { View } from '../wire.ts'
import { type Draft, Message, type Model, type Page } from './model.ts'

type H = Html.H<Message>
type Name = 'back' | 'copy' | 'check' | 'plus' | 'refresh' | 'search' | 'settings' | 'x'

const icon = (h: H, name: Name) => h.span.attrs({ 'aria-hidden': 'true' }).class('icon', name)

const iconButton = (h: H, name: Name, label: string, message: Message) =>
  h.button
    .attrs({ type: 'button', 'aria-label': label })
    .class('icon-button')
    .on('click', message)
    .children(icon(h, name))

const mark = (h: H, isBig = false) =>
  h.span
    .attrs({ 'aria-hidden': 'true' })
    .class('mark', isBig && 'big')
    .children('印')

const button = (h: H, label: string, className: string, message: Message) =>
  h.button.attrs({ type: 'button' }).class(className).on('click', message).children(label)

const open = (page: Page, id = '') => Message.Opened({ page, id })

/** The bar on top, whose right end leads somewhere. */
const bar = (h: H, title: string, end: Parameters<typeof iconButton> | null) =>
  h.header.children(
    mark(h),
    h.h1.class('grow', 't').children(title),
    end === null ? null : iconButton(...end),
  )

const problem = (h: H, model: Model) =>
  model.error === null ? null : h.p.attrs({ role: 'alert' }).class('error').children(model.error)

const LABELS = new Map([
  ['password', 'Password'],
  ['otp', 'Code'],
  ['note', 'Note'],
  ['value', 'Value'],
  ['number', 'Number'],
  ['expiry', 'Expires'],
  ['cvv', 'CVV'],
  ['holder', 'Name'],
])
const labelOf = (name: string) => LABELS.get(name) ?? name.replace(/^part:/, '')

const input = (
  h: H,
  label: string,
  type: 'text' | 'url' | 'password',
  value: string,
  onTyped: (value: string) => Message,
) =>
  h.label.class('field').children(
    h.span.children(label),
    h.input
      .attrs({ type, autocomplete: 'off', spellcheck: 'false' })
      .value(value)
      .on('input', typed => onTyped(typed.value)),
  )

// ---- Joining ----

const joinView = (h: H, model: Model, view: View) =>
  h.main.children(
    bar(h, 'Inkan', null),
    h.form
      .on('submit', Message.Submitted())
      .class('mid')
      .children(
        mark(h, true),
        view.stage === 'removed' ? h.h2.children('This browser was removed') : null,
        input(h, 'Server address', 'text', model.address, value => Message.TypedAddress({ value })),
        problem(h, model),
        h.button.attrs({ type: 'submit' }).class('go').children('Join'),
      ),
  )

/** The dark squares of a QR code, as one path. */
function squares(link: string) {
  const { data, size } = encode(link, { border: 2 })
  const path = data
    .flatMap((row, y) => row.map((isDark, x) => (isDark ? `M${x} ${y}h1v1h-1z` : '')))
    .join('')
  return { path, size }
}

const joiningView = (h: H, model: Model, view: View) => {
  const { link, fingerprint } = view.joining ?? { link: '', fingerprint: '' }
  const { path, size } = squares(link)
  return h.main.children(
    bar(h, 'Scan with iPhone', [
      h,
      'x',
      'Cancel',
      Message.Asked({ what: { ask: 'forget', page: '' } }),
    ]),
    h.div.class('mid').children(
      h.svg
        .attrs({ viewBox: `0 0 ${size} ${size}`, role: 'img', 'aria-label': 'QR code to join' })
        .class('qr')
        .children(h.path.attrs({ d: path })),
      h.span.class('mono').children(fingerprint),
      h.button
        .attrs({ type: 'button' })
        .class('plain')
        .on('click', Message.Chose({ what: { id: '', name: 'link' } }))
        .children(model.copied === 'link' ? 'Copied' : 'Copy link'),
      problem(h, model),
    ),
  )
}

// ---- Entries ----

const about = (h: H, entry: Entry) =>
  h.span
    .class('grow')
    .children(
      h.span.class('t').children(entry.title),
      entry.username === '' ? null : h.span.class('s').children(entry.username),
      entry.added_by === undefined
        ? null
        : h.span.class('s', 'warn').children(`Added by ${entry.added_by}`),
    )

const row = (h: H, entry: Entry, isMatch: boolean) =>
  h.li
    .key(entry.id)
    .class('row')
    .children(
      h.button
        .attrs({ type: 'button' })
        .class('entry')
        .on('click', open('entry', entry.id))
        .children(
          h.span
            .attrs({ 'aria-hidden': 'true' })
            .class('tile')
            .children(entry.title.slice(0, 1).toUpperCase()),
          about(h, entry),
        ),
      isMatch
        ? button(h, 'Fill', 'fill', Message.Chose({ what: { id: entry.id, name: '' } }))
        : null,
    )

const listView = (h: H, model: Model, view: View) => {
  const words = model.search.trim().toLowerCase()
  const found = view.entries
    .filter(({ title, username, urls }) =>
      [title, username, ...urls].some(text => text.toLowerCase().includes(words)),
    )
    .toSorted((a, b) => a.title.localeCompare(b.title))
  const matching = found.filter(({ id }) => view.matches.includes(id))
  const others = found.filter(({ id }) => !view.matches.includes(id))
  return h.main.children(
    bar(h, view.host || 'Inkan', [h, 'settings', 'Settings', open('settings')]),
    problem(h, model),
    h.div
      .class('scroll')
      .children(
        matching.length === 0 ? null : h.ul.children(matching.map(entry => row(h, entry, true))),
        matching.length === 0 || others.length === 0 ? null : h.hr,
        h.ul.children(others.map(entry => row(h, entry, false))),
        found.length > 0
          ? null
          : h.p.class('empty').children(words === '' ? 'No entries yet' : 'Nothing found'),
      ),
    h.footer.children(
      h.label.class('find').children(
        icon(h, 'search'),
        h.input
          .attrs({ type: 'search', placeholder: 'Search', 'aria-label': 'Search' })
          .value(model.search)
          .on('input', ({ value }) => Message.Searched({ value })),
      ),
      h.button
        .attrs({ type: 'button', 'aria-label': 'Generate a password' })
        .class('square')
        .on('click', open('generator'))
        .children(h.img.attrs({ src: 'icons/dice.svg', width: '18', height: '18', alt: '' })),
      h.button
        .attrs({ type: 'button', 'aria-label': 'New login' })
        .class('square')
        .on('click', open('form'))
        .children(icon(h, 'plus')),
    ),
  )
}

const copyLine = (h: H, model: Model, id: string, name: string, label: string, text: string) =>
  h.li.key(name).children(
    h.button
      .attrs({ type: 'button' })
      .class('line')
      .on('click', Message.Chose({ what: { id, name } }))
      .children(
        h.span.children(label),
        h.span.class('v', 't').children(text),
        icon(h, model.copied === name ? 'check' : 'copy'),
      ),
  )

const entryView = (h: H, model: Model, view: View, entry: Entry) =>
  h.main.children(
    bar(h, entry.title, [h, 'back', 'Back', open('list')]),
    problem(h, model),
    h.div.class('scroll', 'pad').children(
      h.ul.class('card').children(
        entry.username === ''
          ? null
          : copyLine(h, model, entry.id, 'username', 'Username', entry.username),
        entry.fields
          .filter(field => !field.name.startsWith('format:'))
          .map(({ name, open: hint }) =>
            copyLine(h, model, entry.id, name, labelOf(name), hint ?? '••••••••'),
          ),
      ),
      entry.added_by === undefined
        ? null
        : h.p.class('s', 'warn').children(`Added by ${entry.added_by}`),
      entry.kind === 'login'
        ? h.div
            .class('two')
            .children(
              button(h, 'Edit', 'no', open('form', entry.id)),
              view.matches.includes(entry.id)
                ? button(h, 'Fill', 'go', Message.Chose({ what: { id: entry.id, name: '' } }))
                : null,
            )
        : null,
    ),
  )

const drafted = (name: keyof Draft) => (value: string) => Message.Drafted({ name, value })

const formView = (h: H, model: Model) => {
  const { title, username, password, url } = model.draft
  const isNew = model.id === ''
  return h.main.children(
    bar(h, isNew ? 'New login' : 'Edit', [
      h,
      'back',
      'Back',
      isNew ? open('list') : open('entry', model.id),
    ]),
    h.form
      .on('submit', Message.Submitted())
      .class('scroll', 'pad')
      .children(
        input(h, 'Title', 'text', title, drafted('title')),
        input(h, 'Username', 'text', username, drafted('username')),
        h.div
          .class('with')
          .children(
            input(h, isNew ? 'Password' : 'New password', 'text', password, drafted('password')),
            iconButton(h, 'refresh', 'Generate a password', Message.UsedGenerated()),
          ),
        input(h, 'Website', 'text', url, drafted('url')),
        problem(h, model),
        h.button
          .attrs({ type: 'submit' })
          .class('go')
          .children(isNew ? 'Save' : 'Ask to change'),
      ),
  )
}

// ---- Tools and settings ----

const toggle = (h: H, label: string, isOn: boolean, message: Message) =>
  h.button
    .attrs({ type: 'button', role: 'switch', 'aria-checked': isOn ? 'true' : 'false' })
    .class('line')
    .on('click', message)
    .children(h.span.children(label), h.span.class('switch', isOn && 'on'))

const generatorView = (h: H, model: Model) =>
  h.main.children(
    bar(h, 'Generator', [h, 'back', 'Back', open('list')]),
    problem(h, model),
    h.div.class('scroll', 'pad').children(
      h.output.class('password', 'mono').children(model.generated),
      h.div.class('card').children(
        h.label.class('line').children(
          h.span.children('Length'),
          h.input
            .attrs({ type: 'range', min: '8', max: '64', step: '1' })
            .value(String(model.length))
            .on('input', ({ value }) => Message.ChangedLength({ value: Number(value) })),
          h.span.class('v', 'count').children(String(model.length)),
        ),
        toggle(h, 'Numbers', model.has_numbers, Message.ToggledNumbers()),
        toggle(h, 'Symbols', model.has_symbols, Message.ToggledSymbols()),
      ),
      h.div
        .class('two')
        .children(
          button(h, 'New', 'no', open('generator')),
          button(
            h,
            model.copied === 'generated' ? 'Copied' : 'Copy',
            'go',
            Message.Chose({ what: { id: '', name: 'generated' } }),
          ),
        ),
    ),
  )

const settingsView = (h: H, model: Model, view: View) => {
  const has = view.pin !== 'off'
  return h.main.children(
    bar(h, 'Settings', [h, 'back', 'Back', open('list')]),
    problem(h, model),
    h.div.class('scroll', 'pad').children(
      h.div
        .class('card')
        .children(
          h.div
            .class('line')
            .children(h.span.children('This browser'), h.span.class('v', 't').children(view.name)),
          h.div
            .class('line')
            .children(
              h.span.children('Server'),
              h.span.class('v', 't').children(view.server.replace(/^https?:\/\//, '')),
            ),
        ),
      h.div.class('card').children(
        toggle(
          h,
          'PIN',
          has,
          has ? Message.Asked({ what: { ask: 'unpin', page: '' } }) : open('pin'),
        ),
        view.pin === 'open'
          ? h.button
              .attrs({ type: 'button' })
              .class('line')
              .on('click', Message.Asked({ what: { ask: 'lock', page: '' } }))
              .children('Lock now')
          : null,
      ),
      h.div
        .class('card')
        .children(
          h.button
            .attrs({ type: 'button' })
            .class('line', 'warn')
            .on('click', open('leave'))
            .children('Leave the vault'),
        ),
    ),
  )
}

const leaveView = (h: H, model: Model) =>
  h.main.children(
    bar(h, 'Settings', [h, 'back', 'Back', open('settings')]),
    h.div
      .class('mid')
      .children(
        h.h2.children('Leave the vault?'),
        problem(h, model),
        button(h, 'Leave', 'go', Message.Asked({ what: { ask: 'forget', page: '' } })),
      ),
  )

const pinBoxes = (h: H, model: Model) =>
  h.label.class('pin').children(
    h.input
      .attrs({
        type: 'password',
        inputmode: 'numeric',
        maxlength: '6',
        autocomplete: 'off',
        autofocus: '',
        'aria-label': 'PIN',
      })
      .value(model.pin)
      .on('input', ({ value }) => Message.TypedPin({ value })),
    Array.from({ length: 6 }, (_, at) =>
      h.span.attrs({ 'aria-hidden': 'true' }).children(at < model.pin.length ? '•' : ''),
    ),
  )

const pinView = (h: H, model: Model) =>
  h.main.children(
    bar(h, 'New PIN', [h, 'back', 'Back', open('settings')]),
    h.div.class('mid').children(mark(h, true), pinBoxes(h, model), problem(h, model)),
  )

const lockedView = (h: H, model: Model) =>
  h.main.children(
    bar(h, 'Locked', [h, 'settings', 'Settings', open('settings')]),
    h.div
      .class('mid')
      .children(
        mark(h, true),
        pinBoxes(h, model),
        problem(h, model),
        button(h, 'Approve instead', 'plain', Message.ChoseApproval()),
      ),
  )

// ---- Asking ----

const TITLES = {
  waiting: 'Approve on iPhone or Mac',
  approved: 'Approved',
  denied: 'Denied',
  expired: 'Nobody answered',
} as const

const WANTS = { read: 'Login', write: 'Change', vault: 'Turn on' } as const

const askingView = (h: H, view: View, asking: NonNullable<View['asking']>) =>
  h.main.children(
    bar(h, view.host || 'Inkan', [h, 'x', 'Cancel', Message.Cancelled()]),
    h.div
      .class('mid')
      .children(
        mark(h, true),
        h.h2.attrs({ role: 'status' }).children(TITLES[asking.state]),
        h.div
          .class('card', 'narrow')
          .children(
            h.div
              .class('line')
              .children(
                h.span.children(WANTS[asking.want]),
                h.span.class('v', 't').children(asking.title),
              ),
            asking.want === 'read'
              ? h.div
                  .class('line')
                  .children(
                    h.span.children('Cache'),
                    h.span.class('v').children(asking.hours === 0 ? 'Once' : `${asking.hours} h`),
                  )
              : null,
          ),
      ),
  )

export const popupView = (h: H, model: Model) => {
  const { view } = model
  if (view === null) return h.main
  if (view.stage === 'joining') return joiningView(h, model, view)
  if (view.stage !== 'ready') return joinView(h, model, view)
  if (view.asking !== null && view.asking.state !== 'approved') {
    return askingView(h, view, view.asking)
  }
  const isLocked = view.pin === 'locked' && !model.isApproval
  switch (model.page) {
    case 'settings':
      return settingsView(h, model, view)
    case 'leave':
      return leaveView(h, model)
    case 'pin':
      return pinView(h, model)
    case 'generator':
      return generatorView(h, model)
    case 'form':
      return formView(h, model)
    case 'entry': {
      const entry = view.entries.find(({ id }) => id === model.id)
      if (entry !== undefined && !isLocked) return entryView(h, model, view, entry)
      break
    }
    default:
  }
  return isLocked ? lockedView(h, model) : listView(h, model, view)
}
