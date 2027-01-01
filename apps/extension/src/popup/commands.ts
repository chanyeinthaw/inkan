import { readLog } from '../core/log.ts'
import { Effect, Option, Schema } from 'effect'
import { Command } from 'effect/ui'
import { type Filling, iconKey, type PageOrder, PopupAsk, View } from '../wire.ts'
import { Message } from './model.ts'

const decode = Schema.decodeUnknownOption(View)

const currentTab = Effect.promise(() =>
  chrome.tabs.query({ active: true, currentWindow: true }),
).pipe(Effect.map(([tab]) => tab))

/** Asks the background. Nothing comes back while Chrome is still starting it. */
export const Ask = Command.make('popup/Ask', { args: { what: PopupAsk } }, ({ what }) =>
  currentTab.pipe(
    Effect.flatMap(tab =>
      Effect.tryPromise(() => chrome.runtime.sendMessage({ ...what, page: tab?.url ?? '' })),
    ),
    Effect.option,
    Effect.map(reply =>
      Message.Answered({
        ask: what.ask,
        view: Option.getOrNull(Option.flatMap(reply, answer => decode(answer))),
      }),
    ),
  ),
)

/** Has the page ask for a login, as if its own menu was used. */
export const Fill = Command.make(
  'popup/Fill',
  { args: { id: Schema.String, is_approval: Schema.Boolean } },
  ({ id, is_approval }) =>
    currentTab.pipe(
      Effect.flatMap(tab =>
        Effect.tryPromise(() =>
          chrome.tabs.sendMessage<PageOrder, Filling | null>(
            tab?.id ?? 0,
            { order: 'choose', id, is_approval },
            { frameId: 0 },
          ),
        ),
      ),
      Effect.map(filling =>
        filling === null
          ? Message.Filled({ state: 'failed', message: 'This page has no login fields' })
          : Message.Filled({
              state: filling.state,
              message: filling.state === 'failed' ? filling.message : '',
            }),
      ),
      Effect.orElseSucceed(() =>
        Message.Filled({ state: 'failed', message: 'Reload the page first' }),
      ),
    ),
)

export const Copy = Command.make(
  'popup/Copy',
  { args: { name: Schema.String, text: Schema.String } },
  ({ name, text }) =>
    Effect.promise(async () =>
      navigator.clipboard.writeText(name === 'log' ? await readLog() : text),
    ).pipe(Effect.as(Message.Copied({ name }))),
)

/** Saves a file as a download. `name` is its field, and `text` its content in base64. */
export const Save = Command.make(
  'popup/Save',
  { args: { name: Schema.String, title: Schema.String, text: Schema.String } },
  ({ name, title, text }) =>
    Effect.sync(() => {
      const content = Uint8Array.from(atob(text), char => char.charCodeAt(0))
      const link = document.createElement('a')
      link.href = URL.createObjectURL(new Blob([content], { type: 'application/octet-stream' }))
      link.download = title
      link.click()
      return Message.Copied({ name })
    }),
)

const decodeIcon = Schema.decodeUnknownOption(Schema.Struct({ icon: Schema.String }))

/** Reads the icons that the background found. */
export const Icons = Command.make('popup/Icons', {}, () =>
  Effect.promise(() => chrome.storage.local.get(null)).pipe(
    Effect.map(all => {
      const icons: Record<string, string> = {}
      const start = iconKey('')
      for (const [key, value] of Object.entries(all)) {
        const icon = key.startsWith(start) ? Option.getOrUndefined(decodeIcon(value))?.icon : ''
        if (icon) icons[key.slice(start.length)] = icon
      }
      return Message.FoundIcons({ icons })
    }),
  ),
)

export const Close = Command.make('popup/Close', {}, () =>
  Effect.sync(() => {
    window.close()
    return Message.Ticked()
  }),
)

const KEY = 'view'

/** Keeps what everybody may see of the vault while the browser runs, so that the next popup opens with it. */
export const Remember = Command.make('popup/Remember', { args: { view: View } }, ({ view }) =>
  Effect.promise(() =>
    chrome.storage.session.set({ [KEY]: { ...view, value: null, error: null, asking: null } }),
  ).pipe(Effect.as(Message.Ignored())),
)

export const Recall = Command.make('popup/Recall', {}, () =>
  Effect.promise(() => chrome.storage.session.get(KEY)).pipe(
    Effect.map(kept => Message.Remembered({ view: Option.getOrNull(decode(kept[KEY])) })),
  ),
)

/** Opens this same popup as a page with more room. */
export const OpenTab = Command.make('popup/OpenTab', {}, () =>
  Effect.promise(() => chrome.tabs.create({ url: chrome.runtime.getURL('popup.html#page') })).pipe(
    Effect.as(Message.Ignored()),
  ),
)
