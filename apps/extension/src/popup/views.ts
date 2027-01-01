import { SEAL } from '../seal.ts'
import type { Html } from 'effect/ui/html'
import { encode } from 'uqr'
import type { Entry } from '../core/core.ts'
import { siteOf, type View } from '../wire.ts'
import { type Draft, Message, type Model, type Page } from './model.ts'

type H = Html.H<Message>
type Name =
  | 'back'
  | 'card'
  | 'check'
  | 'copy'
  | 'edit'
  | 'generator'
  | 'note'
  | 'plus'
  | 'refresh'
  | 'search'
  | 'secrets'
  | 'settings'
  | 'star'
  | 'vault'
  | 'x'

const icon = (h: H, name: Name) => h.span.attrs({ 'aria-hidden': 'true' }).class('icon', name)

const iconButton = (h: H, name: Name, label: string, message: Message) =>
  h.button
    .attrs({ type: 'button', 'aria-label': label })
    .class('icon-button', name === 'edit' && 'text')
    .on('click', message)
    .children(name === 'edit' ? label : icon(h, name))

const mark = (h: H, isBig = false) =>
  h.svg
    .attrs({ viewBox: SEAL.box, 'aria-hidden': 'true' })
    .class('mark', isBig && 'big')
    .children(SEAL.shapes.map(shape => h.path.attrs(shape)))

/** What this browser still has to send, or that it is offline. Nothing while all is well, as on the iPhone. */
const standing = (h: H, view: View) => {
  const count = view.entries.filter(entry => entry.is_unsent).length
  if (!view.is_offline) return null
  return h.p
    .attrs({ role: 'status' })
    .class('standing')
    .children(
      h.span.class('grow').children('Offline'),
      count === 0 ? null : h.span.children(`${count} to send`),
    )
}

const button = (h: H, label: string, className: string, message: Message) =>
  h.button.attrs({ type: 'button' }).class(className).on('click', message).children(label)

const open = (page: Page, id = '') => Message.Opened({ page, id })

type Side = Parameters<typeof iconButton> | null

/** The title, between a round button at the left and one at the right. */
const bar = (h: H, title: string, left: Side, right: Side = null) =>
  h.header.children(
    h.span.class('side').children(left === null ? null : iconButton(...left)),
    h.h1.class('t').children(title),
    h.span.class('side', 'right').children(right === null ? null : iconButton(...right)),
  )

/** The places of the popup, at its foot. */
const PLACES = [
  ['list', 'vault', 'Vault'],
  ['generator', 'generator', 'Generator'],
  ['settings', 'settings', 'Settings'],
] as const

const places = (h: H, now: (typeof PLACES)[number][0]) =>
  h.nav.children(
    PLACES.map(([page, name, label]) =>
      h.button
        .attrs({
          type: 'button',
          'aria-label': label,
          'aria-current': page === now ? 'page' : 'false',
        })
        .class('place', page === now && 'on')
        .on('click', open(page))
        .children(icon(h, name)),
    ),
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
  ['username', 'Username'],
])
const labelOf = (name: string) => LABELS.get(name) ?? name.replace(/^(part|x):/, '')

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
    bar(h, 'Join a Vault', [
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
      h.h2.children('Scan with Inkan'),
      h.span.class('mono', 's').children(fingerprint),
      h.button
        .attrs({ type: 'button' })
        .class('no')
        .on('click', Message.Chose({ what: { id: '', name: 'link' } }))
        .children(model.copied === 'link' ? 'Copied' : 'Copy link'),
      problem(h, model),
    ),
  )
}

/** The vault on its way. The bar only moves when something came. */
const gettingView = (h: H, { progress, is_stuck }: NonNullable<View['getting']>) =>
  h.main.children(
    bar(h, 'Inkan', null),
    h.div
      .class('mid')
      .children(
        mark(h, true),
        h.h2.children(is_stuck ? 'Connection lost' : 'Getting your vault'),
        h.progress
          .attrs({ max: String(Math.max(progress.total, 1)), 'aria-label': 'Progress' })
          .attrs({ value: String(progress.done) }),
        h.span
          .class('s')
          .children(
            progress.total === 0
              ? ''
              : `${progress.done.toLocaleString()} of ${progress.total.toLocaleString()}`,
          ),
        is_stuck
          ? button(h, 'Try again', 'go', Message.Asked({ what: { ask: 'look', page: '' } }))
          : null,
      ),
  )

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

const isFavourite = ({ fields }: Entry) =>
  fields.some(({ name, open: value }) => name === 'favourite' && value === '1')

const COLORS = 6

/** An entry's picture, as on the iPhone: the icon of its website, a letter, or what kind it is. */
const tile = (h: H, model: Model, entry: Entry) => {
  const picture = entry.kind === 'login' ? model.icons[siteOf(entry.urls) ?? ''] : undefined
  const inside = () => {
    if (picture !== undefined) return h.img.attrs({ src: picture, alt: '' })
    if (entry.kind === 'card') return icon(h, 'card')
    if (entry.kind === 'note') return icon(h, 'note')
    if (entry.kind !== 'login') return icon(h, 'secrets')
    return entry.title.slice(0, 1).toUpperCase()
  }
  const sum = Array.from(entry.title).reduce((all, c) => all + (c.codePointAt(0) ?? 0), 0)
  return h.span
    .attrs({ 'aria-hidden': 'true' })
    .class('tile', entry.kind, entry.kind === 'login' && `c${sum % COLORS}`)
    .children(inside())
}

const row = (h: H, model: Model, entry: Entry, isMatch: boolean) =>
  h.li
    .key(entry.id)
    .class('row')
    .children(
      h.button
        .attrs({ type: 'button' })
        .class('entry')
        .on('click', open('entry', entry.id))
        .children(tile(h, model, entry), about(h, entry)),
      entry.is_unsent ? h.span.attrs({ title: 'Not sent yet' }).class('up').children('↑') : null,
      isFavourite(entry)
        ? h.span.attrs({ title: 'Favourite' }).class('star').children(icon(h, 'star'))
        : null,
      isMatch
        ? button(h, 'Fill', 'fill', Message.Chose({ what: { id: entry.id, name: '' } }))
        : null,
    )

const KINDS = [
  ['', 'All'],
  ['login', 'Logins'],
  ['card', 'Cards'],
  ['secret', 'Secrets'],
  ['note', 'Notes'],
] as const

const isKind = (entry: Entry, kind: string) =>
  kind === '' || entry.kind === kind || (kind === 'secret' && entry.kind === 'pair')

const kinds = (h: H, model: Model) =>
  h.div.class('kinds').children(
    KINDS.map(([kind, label]) =>
      h.button
        .attrs({ type: 'button', 'aria-pressed': model.kind === kind ? 'true' : 'false' })
        .class('kind', model.kind === kind && 'on')
        .on('click', Message.Picked({ kind }))
        .children(label),
    ),
  )

const listView = (h: H, model: Model, view: View) => {
  const words = model.search.trim().toLowerCase()
  const found = view.entries
    .filter(
      entry =>
        isKind(entry, model.kind) &&
        [entry.title, entry.username, ...entry.urls].some(text =>
          text.toLowerCase().includes(words),
        ),
    )
    .toSorted(
      (a, b) => Number(isFavourite(b)) - Number(isFavourite(a)) || a.title.localeCompare(b.title),
    )
  const matching = found.filter(({ id }) => view.matches.includes(id))
  const others = found.filter(({ id }) => !view.matches.includes(id))
  return h.main.children(
    bar(h, 'Vault', null, [h, 'plus', 'New login', open('form')]),
    standing(h, view),
    kinds(h, model),
    problem(h, model),
    h.div
      .class('scroll')
      .children(
        matching.length === 0
          ? null
          : h.ul
              .class('here')
              .children(
                h.li.key('host').class('host', 't').children(view.host),
                ...matching.map(entry => row(h, model, entry, true)),
              ),
        h.ul.children(others.map(entry => row(h, model, entry, false))),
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
    ),
    places(h, 'list'),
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

/** What a field of the owner's own says in the open, or nothing when it has a value to copy. */
function saidOf(value: string | undefined) {
  if (value?.startsWith('boolean:')) return value.endsWith('true') ? 'Yes' : 'No'
  if (value?.startsWith('linked:')) return `Linked to ${labelOf(value.slice('linked:'.length))}`
  return undefined
}

const entryView = (h: H, model: Model, view: View, entry: Entry) =>
  h.main.children(
    bar(
      h,
      '',
      [h, 'back', 'Back', open('list')],
      entry.kind === 'login' ? [h, 'edit', 'Edit', open('form', entry.id)] : null,
    ),
    problem(h, model),
    h.div.class('scroll', 'pad').children(
      h.div.class('head').children(tile(h, model, entry), h.h2.children(entry.title)),
      h.ul.class('card').children(
        entry.username === ''
          ? null
          : copyLine(h, model, entry.id, 'username', 'Username', entry.username),
        entry.fields
          .filter(({ name, open: value, is_sealed }) =>
            name.startsWith('x:') ? is_sealed || saidOf(value) !== undefined : is_sealed,
          )
          .map(({ name, open: hint }) => {
            const said = name.startsWith('x:') ? saidOf(hint) : undefined
            if (said !== undefined) {
              return h.li
                .key(name)
                .class('line')
                .children(h.span.children(labelOf(name)), h.span.class('v', 't').children(said))
            }
            const shown = name.startsWith('x:') ? undefined : hint
            return copyLine(h, model, entry.id, name, labelOf(name), shown ?? '••••••••')
          }),
      ),
      entry.added_by === undefined
        ? null
        : h.p.class('s', 'warn').children(`Added by ${entry.added_by}`),
      view.matches.includes(entry.id)
        ? button(h, 'Fill', 'go', Message.Chose({ what: { id: entry.id, name: '' } }))
        : null,
    ),
  )

const drafted = (name: keyof Draft) => (value: string) => Message.Drafted({ name, value })

const formView = (h: H, model: Model) => {
  const { title, username, password, url } = model.draft
  const isNew = model.id === ''
  return h.main.children(
    bar(h, isNew ? 'New Login' : 'Edit', [
      h,
      'back',
      'Back',
      isNew ? open('list') : open('entry', model.id),
    ]),
    h.form
      .on('submit', Message.Submitted())
      .class('scroll', 'pad')
      .children(
        h.div
          .class('card')
          .children(
            input(h, 'Title', 'text', title, drafted('title')),
            input(h, 'Username', 'text', username, drafted('username')),
            h.div
              .class('with')
              .children(
                input(
                  h,
                  isNew ? 'Password' : 'New password',
                  'text',
                  password,
                  drafted('password'),
                ),
                iconButton(h, 'refresh', 'Generate a password', Message.UsedGenerated()),
              ),
            input(h, 'Website', 'text', url, drafted('url')),
          ),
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

const SEPARATORS = [
  ['-', 'Hyphen'],
  ['.', 'Dot'],
  [' ', 'Space'],
  ['_', 'Line'],
] as const

/** A choice between a few things. */
const choice = (h: H, label: string, isOn: boolean, message: Message) =>
  h.button
    .attrs({ type: 'button', 'aria-pressed': isOn ? 'true' : 'false' })
    .class('choice', isOn && 'on')
    .on('click', message)
    .children(label)

type Counted = 'min_numbers' | 'min_symbols' | 'words'

const counter = (h: H, model: Model, name: Counted, label: string, least: number, most: number) => {
  const value = model[name]
  const step = (to: number, sign: string, what: string) =>
    h.button
      .attrs({ type: 'button', 'aria-label': `${what} ${label}` })
      .class('step')
      .on('click', Message.Counted({ name, value: Math.min(Math.max(to, least), most) }))
      .children(sign)
  return h.div
    .class('line')
    .children(
      h.span.class('grow').children(label),
      step(value - 1, '−', 'Fewer'),
      h.span.class('count').children(String(value)),
      step(value + 1, '+', 'More'),
    )
}

const passwordChoices = (h: H, model: Model) =>
  h.div.class('card').children(
    h.label.class('line').children(
      h.span.children('Length'),
      h.input
        .attrs({ type: 'range', min: '8', max: '64', step: '1' })
        .value(String(model.length))
        .on('input', ({ value }) => Message.ChangedLength({ value: Number(value) })),
      h.span.class('v', 'count').children(String(model.length)),
    ),
    toggle(h, 'Numbers', model.has_numbers, Message.Toggled({ name: 'has_numbers' })),
    toggle(h, 'Symbols', model.has_symbols, Message.Toggled({ name: 'has_symbols' })),
    toggle(
      h,
      'Avoid look-alikes',
      model.avoids_lookalikes,
      Message.Toggled({ name: 'avoids_lookalikes' }),
    ),
    model.has_numbers ? counter(h, model, 'min_numbers', 'Minimum numbers', 0, 9) : null,
    model.has_symbols ? counter(h, model, 'min_symbols', 'Minimum symbols', 0, 9) : null,
  )

const phraseChoices = (h: H, model: Model) =>
  h.div
    .class('card')
    .children(
      counter(h, model, 'words', 'Words', 3, 12),
      h.div
        .class('choices')
        .children(
          SEPARATORS.map(([value, label]) =>
            choice(h, label, model.separator === value, Message.Separated({ value })),
          ),
        ),
      toggle(h, 'Capitals', model.is_capitalized, Message.Toggled({ name: 'is_capitalized' })),
      toggle(h, 'Number', model.has_number, Message.Toggled({ name: 'has_number' })),
    )

const WHEN = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' })

/** What was made and used. Only the PIN opens one, so without a PIN there is nothing to show. */
const madeView = (h: H, model: Model, view: View) =>
  view.pin !== 'open' || view.made.length === 0
    ? null
    : h.div.class('past').children(
        h.div
          .class('past-head')
          .children(
            h.h2.class('grow').children('History'),
            button(h, 'Clear', 'plain', Message.Asked({ what: { ask: 'clear', page: '' } })),
          ),
        h.ul.class('card').children(
          view.made.map(({ id, at }) => {
            const password = model.shown?.id === id ? model.shown.password : ''
            return h.li
              .key(id)
              .class('line')
              .children(
                h.span
                  .class('grow', 't', password !== '' && 'mono')
                  .children(password === '' ? WHEN.format(at) : password),
                password === ''
                  ? button(h, 'Show', 'plain', Message.Revealed({ id }))
                  : button(h, 'Hide', 'plain', Message.Hid()),
                password === ''
                  ? null
                  : iconButton(
                      h,
                      model.copied === 'shown' ? 'check' : 'copy',
                      'Copy',
                      Message.Chose({ what: { id: '', name: 'shown' } }),
                    ),
              )
          }),
        ),
      )

/** Bits of choice in what is made, as the iPhone counts them. */
function strengthOf(model: Model) {
  const numbers = model.has_numbers ? (model.avoids_lookalikes ? 8 : 10) : 0
  const pool = 52 - (model.avoids_lookalikes ? 6 : 0) + numbers + (model.has_symbols ? 13 : 0)
  const bits = model.isPhrase ? model.words * 11 : model.length * Math.log2(pool)
  if (bits < 45) return [1, 'Weak'] as const
  if (bits < 65) return [2, 'Fair'] as const
  return bits < 90 ? ([3, 'Good'] as const) : ([4, 'Strong'] as const)
}

const kindOfLetter = (letter: string) =>
  /\d/.test(letter) ? 'digit' : /[a-z]/i.test(letter) ? '' : 'symbol'

const generatorView = (h: H, model: Model, view: View) => {
  const [bars, word] = strengthOf(model)
  return h.main.children(
    bar(h, 'Generator', null),
    problem(h, model),
    h.div.class('scroll', 'pad').children(
      h.div.class('card', 'made').children(
        h.output
          .class('password', 'mono')
          .children(
            model.isPhrase
              ? model.generated
              : Array.from(model.generated, letter =>
                  h.span.class(kindOfLetter(letter)).children(letter),
                ),
          ),
        h.div.class('strength').children(
          [0, 1, 2, 3].map(at => h.i.class(at < bars && 'on')),
          h.span.children(word),
        ),
        h.div
          .class('two')
          .children(
            button(
              h,
              model.copied === 'generated' ? 'Copied' : 'Copy',
              'go',
              Message.Chose({ what: { id: '', name: 'generated' } }),
            ),
            button(h, 'Regenerate', 'no', Message.UsedGenerated()),
          ),
      ),
      h.div
        .class('choices', 'wide')
        .children(
          [false, true].map(isPhrase =>
            choice(
              h,
              isPhrase ? 'Passphrase' : 'Password',
              model.isPhrase === isPhrase,
              model.isPhrase === isPhrase
                ? Message.UsedGenerated()
                : Message.Toggled({ name: 'isPhrase' }),
            ),
          ),
        ),
      model.isPhrase ? phraseChoices(h, model) : passwordChoices(h, model),
      madeView(h, model, view),
    ),
    places(h, 'generator'),
  )
}

const settingsView = (h: H, model: Model, view: View) => {
  const has = view.pin !== 'off'
  return h.main.children(
    bar(h, 'Settings', null),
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
      h.div.class('card').children(
        h.button
          .attrs({ type: 'button' })
          .class('line')
          .on('click', Message.Chose({ what: { id: '', name: 'log' } }))
          .children(model.copied === 'log' ? 'Copied' : 'Copy log'),
        h.button
          .attrs({ type: 'button' })
          .class('line', 'warn')
          .on('click', open('leave'))
          .children('Leave the vault'),
      ),
    ),
    places(h, 'settings'),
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
    bar(h, 'Locked', null),
    h.div
      .class('mid')
      .children(
        mark(h, true),
        pinBoxes(h, model),
        problem(h, model),
        button(h, 'Approve instead', 'plain', Message.ChoseApproval()),
      ),
    places(h, 'list'),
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
  if (view.stage === 'joining' && view.getting !== null) return gettingView(h, view.getting)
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
      return generatorView(h, model, view)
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
