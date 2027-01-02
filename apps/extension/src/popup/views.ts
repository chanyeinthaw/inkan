import { SEAL } from '../seal.ts'
import type { Html } from 'effect/ui/html'
import { encode } from 'uqr'
import type { Entry } from '../core/core.ts'
import { keyNote, passkeyNote, siteOf, type View } from '../wire.ts'
import { formOf, kindName, KINDS as NEW } from './form.ts'
import { type Extra, Message, type Model, type Page, type Part } from './model.ts'

type H = Html.H<Message>
type Name =
  | 'back'
  | 'card'
  | 'check'
  | 'chev'
  | 'copy'
  | 'download'
  | 'edit'
  | 'eye'
  | 'generator'
  | 'globe'
  | 'keyfile'
  | 'more'
  | 'note'
  | 'plus'
  | 'refresh'
  | 'search'
  | 'secrets'
  | 'settings'
  | 'stamp'
  | 'trash'
  | 'vault'
  | 'x'

/** The coloured icons that `build.ts` copies. */
type Art = 'browser' | 'secrets' | 'trash'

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

/** What this browser still has to send, or that no server answers. Nothing while all is well, as on the iPhone. */
const standing = (h: H, view: View) => {
  const count = view.entries.filter(entry => entry.is_unsent).length
  if (!view.is_offline) return null
  return h.p
    .attrs({ role: 'status' })
    .class('standing')
    .children(
      h.span.class('grow').children('Server unreachable'),
      count === 0 ? null : h.span.children(`${count} to send`),
    )
}

const button = (h: H, label: string, className: string, message: Message) =>
  h.button.attrs({ type: 'button' }).class(className).on('click', message).children(label)

/** What a view shows while it has nothing: blank cards behind its icon, and the button for it, if there is one. */
const empty = (
  h: H,
  picture: Name | { art: Art },
  title: string,
  action: string,
  message: Message | null,
) =>
  h.div.class('empty').children(
    h.div
      .attrs({ 'aria-hidden': 'true' })
      .class('blank')
      .children(
        h.span.class('front').children(
          typeof picture === 'string'
            ? icon(h, picture)
            : h.img.attrs({
                src: `icons/color/${picture.art}.svg`,
                width: '34',
                height: '34',
                alt: '',
              }),
        ),
      ),
    h.p.class('t').children(title),
    message === null
      ? null
      : h.button
          .attrs({ type: 'button' })
          .class('go')
          .on('click', message)
          .children(icon(h, 'plus'), h.span.class('t').children(action)),
  )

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
  ['more', 'more', 'More'],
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
  ['keyfile', 'Key file'],
  ['passphrase', 'Passphrase'],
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
  { hint = '', isLong = false }: Readonly<{ hint?: string; isLong?: boolean }> = {},
) =>
  h.label
    .key(label)
    .class('field', isLong && 'tall')
    .children(
      h.span.children(label),
      isLong
        ? h.textarea
            .attrs({ rows: '3', autocomplete: 'off', spellcheck: 'false', placeholder: hint })
            .value(value)
            .on('input', typed => onTyped(typed.value))
        : h.input
            .attrs({ type, autocomplete: 'off', spellcheck: 'false', placeholder: hint })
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
        .on('click', Message.Chose({ what: { id: '', name: 'link', is_show: false } }))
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

/** What a row says under its title. */
const keyNoteOf = (fields: Entry['fields']) =>
  keyNote(fields.find(({ name }) => name === 'keyfile')?.open)

const aboutOf = ({ username, key, hint, fields, kind }: Entry) =>
  username ||
  keyNoteOf(fields)?.about ||
  key ||
  hint ||
  fields.find(({ name }) => name === 'number')?.open ||
  kindName(kind)

const about = (h: H, entry: Entry) =>
  h.span
    .class('grow')
    .children(
      h.span.class('t').children(entry.title),
      aboutOf(entry) === '' ? null : h.span.class('s').children(aboutOf(entry)),
      entry.added_by === undefined
        ? null
        : h.span.class('s', 'warn').children(`Added by ${entry.added_by}`),
    )

const COLORS = 6

const DAY = new Intl.DateTimeFormat(undefined, { dateStyle: 'long' })

const WHEN = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' })

/** An entry's picture, as on the iPhone: the icon of its website, a letter, or what kind it is. */
const tile = (h: H, model: Model, entry: Entry) => {
  const picture = entry.kind === 'login' ? model.icons[siteOf(entry.urls) ?? ''] : undefined
  const inside = () => {
    if (picture !== undefined) return h.img.attrs({ src: picture, alt: '' })
    if (entry.kind === 'card') return icon(h, 'card')
    if (entry.kind === 'note') return icon(h, 'note')
    if (entry.kind === 'key') return icon(h, 'keyfile')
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
      isMatch
        ? button(
            h,
            'Fill',
            'fill',
            Message.Chose({ what: { id: entry.id, name: '', is_show: false } }),
          )
        : null,
    )

const KINDS = [
  ['', 'All', 'vault'],
  ['login', 'Logins', 'globe'],
  ['secret', 'Secrets', 'secrets'],
  ['key', 'Keys', 'keyfile'],
  ['card', 'Cards', 'card'],
  ['note', 'Notes', 'note'],
] as const

const isKind = (entry: Entry, kind: string) => kind === '' || entry.kind === kind

/** A menu over the list. A click beside it closes it. */
const menu = (h: H, className: string, choices: ReadonlyArray<ReturnType<typeof button>>) =>
  h.div
    .class('over')
    .on('click', Message.Choosing({ menu: null }))
    .children(h.div.class('menu', className).children(choices))

/** What the list shows, under its title. */
const shownMenu = (h: H, model: Model, view: View) =>
  menu(
    h,
    'shown',
    KINDS.map(([kind, label, name]) =>
      h.button
        .attrs({ type: 'button', 'aria-pressed': model.kind === kind ? 'true' : 'false' })
        .class('choose')
        .on('click', Message.Picked({ kind }))
        .children(
          icon(h, 'check'),
          icon(h, name),
          h.span.class('t').children(label),
          h.span
            .class('s')
            .children(
              String(view.entries.filter(one => !one.is_trashed && isKind(one, kind)).length),
            ),
        ),
    ),
  )

/** What can be new, under the button for it. */
const newMenu = (h: H) =>
  menu(
    h,
    'new',
    NEW.map(([kind, label]) => button(h, label, 'choose', Message.ChoseKind({ kind }))),
  )

const add = (kind: string) => Message.ChoseKind({ kind })

/** The list without any entry of the kind that is chosen. A login is for the page beside it. */
const nothing = (h: H, model: Model, view: View) => {
  if (model.kind === 'card') return empty(h, 'card', 'No Cards', 'New Card', add('card'))
  if (model.kind === 'note') return empty(h, 'note', 'No Notes', 'New Note', add('note'))
  if (model.kind === 'key') return empty(h, 'keyfile', 'No Keys', 'New Key', add('key'))
  if (model.kind === 'secret') {
    return empty(h, { art: 'secrets' }, 'No Secrets', 'New Secret', add('secret'))
  }
  const title = model.kind === 'login' ? 'No Logins' : 'Empty Vault'
  return empty(
    h,
    { art: 'browser' },
    title,
    view.host ? `Save ${view.host}` : 'New Login',
    add('login'),
  )
}

const listView = (h: H, model: Model, view: View) => {
  const words = model.search.trim().toLowerCase()
  const found = view.entries
    .filter(
      entry =>
        !entry.is_trashed &&
        isKind(entry, model.kind) &&
        [entry.title, entry.username, entry.key, entry.hint, ...entry.tags, ...entry.urls].some(
          text => text.toLowerCase().includes(words),
        ),
    )
    .toSorted((a, b) => a.title.localeCompare(b.title))
  const matching = found.filter(({ id }) => view.matches.includes(id))
  const others = found.filter(({ id }) => !view.matches.includes(id))
  return h.main.children(
    h.header.children(
      h.span.class('side'),
      h.h1.children(
        h.button
          .attrs({ type: 'button', 'aria-expanded': model.menu === 'shown' ? 'true' : 'false' })
          .class('shows')
          .on('click', Message.Choosing({ menu: 'shown' }))
          .children(KINDS.find(([kind]) => kind === model.kind)?.[1] ?? 'All', icon(h, 'chev')),
      ),
      h.span
        .class('side', 'right')
        .children(iconButton(h, 'plus', 'New', Message.Choosing({ menu: 'new' }))),
    ),
    model.menu === 'shown' ? shownMenu(h, model, view) : null,
    model.menu === 'new' ? newMenu(h) : null,
    standing(h, view),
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
          : words === ''
            ? nothing(h, model, view)
            : empty(h, 'search', `No “${model.search.trim()}”`, '', null),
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

/** A field's name over its value, which has the whole width and wraps. */
const named = (h: H, label: string, value: string, isMono = false) =>
  h.span
    .class('named')
    .children(h.span.class('s').children(label), h.span.class(isMono && 'mono').children(value))

const stacked = (h: H, label: string, value: string) =>
  h.li
    .key(label)
    .class('line')
    .children(named(h, label, value))

const copyLine = (h: H, model: Model, id: string, name: string, label: string, text: string) =>
  h.li.key(name).children(
    h.button
      .attrs({ type: 'button' })
      .class('line')
      .on('click', Message.Chose({ what: { id, name, is_show: false } }))
      .children(named(h, label, text), icon(h, model.copied === name ? 'check' : 'copy')),
  )

const UNITS = [
  ['megabyte', 1_000_000],
  ['kilobyte', 1000],
  ['byte', 1],
] as const

function sizeOf(bytes: number) {
  const [unit, many] = UNITS.find(([, least]) => bytes >= least) ?? UNITS[2]
  const style = { style: 'unit', unit, maximumFractionDigits: 1 } as const
  return new Intl.NumberFormat(undefined, style).format(bytes / many)
}

/** A file, which downloads on a click. */
const fileLine = (h: H, model: Model, id: string, file: Entry['files'][number]) => {
  const name = `file:${file.id}`
  return h.li.key(name).children(
    h.button
      .attrs({ type: 'button', title: `Download ${file.name}` })
      .class('line', 'file')
      .on('click', Message.Chose({ what: { id, name, is_show: false } }))
      .children(
        h.span.class('t').children(file.name),
        h.span
          .class('v')
          .children(model.pending?.name === name ? 'Downloading' : sizeOf(file.size)),
        icon(h, model.copied === name ? 'check' : 'download'),
      ),
  )
}

/** What a field of the owner's own says in the open, or nothing when it has a value to copy. */
function saidOf(value: string | undefined) {
  if (value?.startsWith('boolean:')) return value.endsWith('true') ? 'Yes' : 'No'
  if (value?.startsWith('linked:')) return `Linked to ${labelOf(value.slice('linked:'.length))}`
  return undefined
}

/** Whom a passkey signs in, and where. */
function passkeyOf(text: string | undefined) {
  const note = passkeyNote(text)
  return [note?.user, note?.rp].filter(Boolean).join(' · ')
}

const ORDER = [
  'holder',
  'number',
  'expiry',
  'cvv',
  'password',
  'otp',
  'keyfile',
  'passphrase',
  'value',
  'note',
]

/** An encrypted field: its value or dots, and buttons to show and copy it. */
const sealedLine = (h: H, model: Model, entry: Entry, name: string, hint: string | undefined) => {
  const value = model.values[name]
  const [code = '', left = ''] = model.code.split(' ')
  const shown =
    name === 'otp' && value !== undefined ? `${code.slice(0, 3)} ${code.slice(3)}` : value
  return h.li
    .key(name)
    .class('sealed')
    .children(
      h.div
        .class('line')
        .children(
          named(h, labelOf(name), shown ?? hint ?? '••••••••••', shown !== undefined),
          name === 'otp' && value !== undefined ? h.span.class('left').children(left) : null,
          iconButton(
            h,
            'eye',
            value === undefined ? `Show ${labelOf(name)}` : `Hide ${labelOf(name)}`,
            value === undefined
              ? Message.Chose({ what: { id: entry.id, name, is_show: true } })
              : Message.HidValue({ name }),
          ),
          iconButton(
            h,
            model.copied === name ? 'check' : 'copy',
            `Copy ${labelOf(name)}`,
            Message.Chose({ what: { id: entry.id, name, is_show: false } }),
          ),
        ),
    )
}

const fact = (h: H, label: string, value: string) =>
  h.li
    .key(label)
    .class('line')
    .children(h.span.children(label), h.span.class('v', 't').children(value))

const agentsOf = ({ agents, collections }: Entry, view: View) => {
  const direct = agents.startsWith('unattended:')
    ? agents.slice('unattended:'.length).split(',')
    : []
  const ids = [...new Set([...direct, ...collections.flatMap(group => group.devices)])]
  if (!ids.length) return 'Ask'
  return ids.map(id => view.devices.find(device => device.id === id)?.name ?? 'Removed').join(', ')
}

const entryView = (h: H, model: Model, view: View, entry: Entry) => {
  const sealed = entry.fields.filter(
    ({ name, is_sealed }) => is_sealed && !/^(file|passkey):/.test(name),
  )
  const known = ORDER.flatMap(name => sealed.find(field => field.name === name) ?? [])
  const others = sealed
    .filter(({ name }) => !ORDER.includes(name))
    .toSorted((one, other) => one.name.localeCompare(other.name))
  const said = entry.fields.flatMap(({ name, open: value }) => {
    const text = name.startsWith('x:') ? saidOf(value) : undefined
    return text === undefined ? [] : [[labelOf(name), text] as const]
  })
  const passkeys = entry.fields.flatMap(({ name, open: note }) =>
    name.startsWith('passkey:') ? [[name, passkeyOf(note)] as const] : [],
  )
  const note = keyNoteOf(entry.fields)
  const brand = entry.fields.find(({ name }) => name === 'brand')?.open ?? ''
  const hasMore = entry.urls.length > 0 || entry.tags.length > 0 || entry.files.length > 0
  return h.main.children(
    bar(
      h,
      '',
      [h, 'back', 'Back', open(entry.is_trashed ? 'trash' : 'list')],
      entry.is_trashed ? null : [h, 'edit', 'Edit', open('form', entry.id)],
    ),
    problem(h, model),
    h.div.class('scroll', 'pad').children(
      h.div.class('head').children(tile(h, model, entry), h.h2.children(entry.title)),
      view.matches.includes(entry.id)
        ? button(
            h,
            'Fill',
            'go',
            Message.Chose({ what: { id: entry.id, name: '', is_show: false } }),
          )
        : null,
      h.ul.class('card').children(
        entry.key === ''
          ? null
          : copyLine(h, model, entry.id, 'key', entry.kind === 'key' ? 'Path' : 'Key', entry.key),
        entry.username === ''
          ? null
          : copyLine(h, model, entry.id, 'username', 'Username', entry.username),
        brand === '' ? null : stacked(h, 'Brand', brand),
        ...[...known, ...others].map(({ name, open: hint }) =>
          sealedLine(
            h,
            model,
            entry,
            name,
            name.startsWith('x:') || name === 'keyfile' ? undefined : hint,
          ),
        ),
        note?.public === undefined
          ? null
          : copyLine(h, model, entry.id, 'public', 'Public key', note.public),
        note?.fingerprint === undefined
          ? null
          : copyLine(h, model, entry.id, 'fingerprint', 'Fingerprint', note.fingerprint),
        note?.until === undefined ? null : stacked(h, 'Until', DAY.format(note.until)),
        ...passkeys.map(([name, user]) =>
          h.li
            .key(name)
            .class('line')
            .children(named(h, 'Passkey', user)),
        ),
        ...said.map(([label, value]) => stacked(h, label, value)),
      ),
      hasMore
        ? h.ul.class('card').children(
            ...entry.urls.map(url => {
              const address = url.replace(/^(host|exact|never):/, '')
              const href = address.includes('://') ? address : `https://${address}`
              return h.li
                .key(url)
                .class('line')
                .children(
                  /^https?:/.test(href)
                    ? h.a
                        .attrs({ href, target: '_blank', rel: 'noreferrer' })
                        .class('grow')
                        .children(named(h, 'Website', address.replace(/^https?:\/\//, '')))
                    : named(h, 'Website', address),
                )
            }),
            entry.tags.length === 0 ? null : stacked(h, 'Tags', entry.tags.join(', ')),
            ...entry.files.map(file => fileLine(h, model, entry.id, file)),
          )
        : null,
      h.ul
        .class('card')
        .children(
          entry.hint === '' ? null : fact(h, 'Hint', entry.hint),
          entry.added_by === undefined ? null : fact(h, 'Added by', entry.added_by),
          fact(h, 'Agents', agentsOf(entry, view)),
          entry.collections.length === 0
            ? null
            : fact(h, 'Collections', entry.collections.map(({ name }) => name).join(', ')),
          fact(h, 'Changed', WHEN.format(entry.changed_at)),
        ),
      h.div.class('card').children(
        entry.is_trashed
          ? button(h, 'Restore', 'line', Message.Marked({ id: entry.id, is: false }))
          : h.button
              .attrs({ type: 'button' })
              .class('line', 'warn')
              .on('click', Message.Marked({ id: entry.id, is: true }))
              .children('Move to Trash'),
      ),
    ),
  )
}

const drafted = (name: string) => (value: string) => Message.Drafted({ name, value })

const EXTRAS = [
  ['text', 'Text'],
  ['hidden', 'Hidden'],
  ['boolean', 'Yes or no'],
] as const

/** A field of one's own: what it is called, its kind and its value. */
const extraCard = (h: H, extra: Extra, at: number) => {
  const change = (part: Partial<Extra>) => Message.Extended({ at, extra: { ...extra, ...part } })
  return h.div
    .key(`extra-${at}`)
    .class('card')
    .children(
      h.div.class('with').children(
        input(h, 'Name', 'text', extra.name, name => change({ name })),
        iconButton(h, 'x', 'Remove', Message.Extended({ at, extra: null })),
      ),
      h.div
        .class('choices')
        .children(
          EXTRAS.map(([kind, label]) =>
            choice(h, label, extra.kind === kind, change({ kind, value: '' })),
          ),
        ),
      extra.kind === 'boolean'
        ? toggle(
            h,
            extra.name || 'Value',
            extra.value === 'true',
            change({ value: extra.value === 'true' ? 'false' : 'true' }),
          )
        : input(h, 'Value', 'text', extra.value, value => change({ value }), {
            hint: extra.old === '' ? '' : 'Unchanged',
          }),
    )
}

/** The variable that commands make of a secret's key. */
const variableOf = (key: string) =>
  key === '' ? 'API_TOKEN' : key.toUpperCase().replaceAll(/[^A-Z0-9]/g, '_')

/** A value of a secret. The name of one that is there already cannot change here, because its value is not known. */
const partCard = (h: H, part: Part, at: number, model: Model) => {
  const change = (next: Partial<Part>) => Message.Valued({ at, part: { ...part, ...next } })
  const isOne = model.parts.length === 1
  const label = part.old ? part.old : 'Value'
  const value = input(h, label, 'text', part.value, typed => change({ value: typed }), {
    hint: part.old === null ? '' : 'Unchanged',
  })
  return h.div
    .key(`part-${at}`)
    .class('card')
    .children(
      isOne
        ? value
        : h.div
            .class('with')
            .children(value, iconButton(h, 'x', 'Remove', Message.Valued({ at, part: null }))),
      part.old === null
        ? input(h, 'Variable', 'text', part.name, name => change({ name }), {
            hint: isOne ? variableOf(model.draft['key'] ?? '') : 'AWS_ACCESS_KEY_ID',
          })
        : null,
    )
}

const formView = (h: H, model: Model, view: View) => {
  const entry = view.entries.find(({ id }) => id === model.id)
  const kind = entry?.kind ?? model.kindOfNew
  const isNew = entry === undefined
  return h.main.children(
    bar(
      h,
      isNew ? `New ${kindName(kind)}` : 'Edit',
      [h, 'back', 'Back', isNew ? open('list') : open('entry', model.id)],
      [h, 'check', isNew ? 'Save' : 'Ask to change', Message.Submitted()],
    ),
    h.form
      .on('submit', Message.Submitted())
      .class('scroll', 'pad')
      .children(
        problem(h, model),
        h.div.class('card').children(
          formOf(kind).map(({ name, label, isSealed, isLong, hint }) => {
            const line = input(h, label, 'text', model.draft[name] ?? '', drafted(name), {
              hint: isSealed && !isNew ? 'Unchanged' : (hint ?? ''),
              isLong: isLong === true,
            })
            return name === 'password'
              ? h.div
                  .key(name)
                  .class('with')
                  .children(
                    line,
                    iconButton(h, 'refresh', 'Generate a password', Message.UsedGenerated()),
                  )
              : line
          }),
        ),
        ...model.parts.map((part, at) => partCard(h, part, at, model)),
        kind === 'secret'
          ? button(
              h,
              'Add Value',
              'no',
              Message.Valued({
                at: model.parts.length,
                part: { name: '', value: '', old: null },
              }),
            )
          : null,
        ...model.extras.map((extra, at) => extraCard(h, extra, at)),
        button(
          h,
          'Add Field',
          'no',
          Message.Extended({
            at: model.extras.length,
            extra: { name: '', kind: 'text', value: '', old: '' },
          }),
        ),
        h.button
          .attrs({ type: 'submit' })
          .class('go')
          .children(isNew ? 'Save' : 'Ask to Change'),
      ),
  )
}

// ---- More ----

const TILES = [
  ['approvals', 'attention', 'Approvals'],
  ['devices', 'devices', 'Devices'],
  ['trash', 'trash', 'Trash'],
  ['settings', 'general', 'Settings'],
] as const

const moreView = (h: H) =>
  h.main.children(
    bar(h, 'More', null),
    h.div.class('scroll', 'pad').children(
      h.div.class('tiles').children(
        TILES.map(([page, name, label]) =>
          h.button
            .attrs({ type: 'button' })
            .class('place-tile')
            .on('click', open(page))
            .children(
              h.span.children(label),
              h.img.attrs({ src: `icons/color/${name}.svg`, width: '30', height: '30', alt: '' }),
            ),
        ),
      ),
      h.div.class('card').children(button(h, 'Open in a Tab', 'line', Message.OpenedTab())),
    ),
    places(h, 'more'),
  )

const DEVICES = {
  mac: ['laptop', 'Mac app'],
  iphone: ['devices', 'iPhone app'],
  cli: ['server', 'Command line'],
  extension: ['browser', 'Browser extension'],
} as const

const devicesView = (h: H, view: View) =>
  h.main.children(
    bar(h, 'Devices', [h, 'back', 'Back', open('more')]),
    h.div.class('scroll', 'pad').children(
      h.ul.class('card').children(
        view.devices
          // The server of a Mac shows with the Mac.
          .filter(device => device.kind !== 'cli' || device.twin === undefined)
          .map(device => {
            const [name, label] = DEVICES[device.kind]
            const twin = view.devices.find(({ id }) => id === device.twin)
            const server = twin ?? device
            const role = device.is_this
              ? 'This browser'
              : server.url === undefined
                ? ''
                : 'Meeting point'
            const what = twin === undefined ? label : 'Mac app and server'
            return h.li
              .key(device.id)
              .class('line', 'device')
              .children(
                h.img.attrs({ src: `icons/color/${name}.svg`, width: '28', height: '28', alt: '' }),
                h.span
                  .class('grow')
                  .children(
                    h.span.class('t').children(device.name),
                    h.span.class('s').children(device.is_approver ? `${what} · Approves` : what),
                  ),
                role === '' ? null : h.span.class('role').children(role),
              )
          }),
      ),
    ),
  )

const STATES = {
  waiting: 'Waiting',
  approved: 'Approved',
  denied: 'Denied',
  revoked: 'Revoked',
  expired: 'Nobody answered',
} as const

const approvalsView = (h: H, model: Model, view: View) => {
  const now = Date.now()
  const group = (label: string, requests: View['requests']) =>
    requests.length === 0
      ? null
      : h.section.key(label).children(
          h.h2.children(label),
          h.ul.class('card').children(
            requests.map(({ id, titles, device, want, state, until, at, answered_at, command }) => {
              const active = until !== undefined && until > now
              const title = active ? command : want === 'vault' ? 'Turn on PIN' : titles.join(', ')
              const detail = active
                ? `${device} · Ends ${WHEN.format(until)}`
                : `${want === 'write' || want === 'act' ? 'Change' : 'Read once'} · ${device} · ${WHEN.format(answered_at ?? at)}`
              return h.li
                .key(id)
                .class('line', 'device')
                .children(
                  h.span
                    .class('grow')
                    .children(
                      h.span.class('t').children(title),
                      h.span.class('s').children(detail),
                      active ? h.span.class('s').children(titles.join(', ')) : null,
                    ),
                  active
                    ? h.button
                        .attrs({ type: 'button' })
                        .class('text')
                        .on('click', Message.Asked({ what: { ask: 'end-session', id, page: '' } }))
                        .children('End session')
                    : h.span.class('role').children(STATES[state]),
                )
            }),
          ),
        )
  return h.main.children(
    bar(h, 'Approvals', [h, 'back', 'Back', open('more')]),
    problem(h, model),
    h.div.class('scroll', 'pad').children(
      view.requests.length === 0 ? empty(h, 'stamp', 'No Requests', '', null) : null,
      group(
        'Requests',
        view.requests.filter(r => r.state === 'waiting'),
      ),
      group(
        'Sessions',
        view.requests.filter(r => (r.until ?? 0) > now),
      ),
      group(
        'History',
        view.requests.filter(r => r.state !== 'waiting' && (r.until ?? 0) <= now),
      ),
    ),
  )
}

const trashView = (h: H, model: Model, view: View) => {
  const gone = view.entries.filter(entry => entry.is_trashed)
  return h.main.children(
    bar(h, 'Trash', [h, 'back', 'Back', open('more')]),
    problem(h, model),
    h.div.class('scroll').children(
      gone.length === 0
        ? empty(h, { art: 'trash' }, 'Trash Is Empty', '', null)
        : h.ul.children(
            gone.map(entry =>
              h.li
                .key(entry.id)
                .class('row')
                .children(
                  h.button
                    .attrs({ type: 'button' })
                    .class('entry')
                    .on('click', open('entry', entry.id))
                    .children(tile(h, model, entry), about(h, entry)),
                  button(h, 'Restore', 'fill', Message.Marked({ id: entry.id, is: false })),
                ),
            ),
          ),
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
                      Message.Chose({ what: { id: '', name: 'shown', is_show: false } }),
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
              Message.Chose({ what: { id: '', name: 'generated', is_show: false } }),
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
    bar(h, 'Settings', [h, 'back', 'Back', open('more')]),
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
        h.button
          .attrs({ type: 'button' })
          .class('line')
          .on('click', Message.Asked({ what: { ask: 'sync', page: '' } }))
          .children(
            h.span.children('Sync now'),
            h.span.class('v').children(view.is_offline ? 'Server unreachable' : 'Synced'),
          ),
        view.has_newer ? h.div.class('line').children(h.span.children('Update Inkan')) : null,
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
          .on('click', Message.Chose({ what: { id: '', name: 'log', is_show: false } }))
          .children(model.copied === 'log' ? 'Copied' : 'Copy log'),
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
                  .children(h.span.children('Access'), h.span.class('v').children('Once'))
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
      return isLocked ? lockedView(h, model) : formView(h, model, view)
    case 'more':
      return moreView(h)
    case 'devices':
      return devicesView(h, view)
    case 'approvals':
      return approvalsView(h, model, view)
    case 'trash':
      return trashView(h, model, view)
    case 'entry': {
      const entry = view.entries.find(({ id }) => id === model.id)
      if (entry !== undefined && !isLocked) return entryView(h, model, view, entry)
      break
    }
    default:
  }
  return isLocked ? lockedView(h, model) : listView(h, model, view)
}
