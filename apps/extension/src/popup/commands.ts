import { Effect, Option, Schema } from 'effect'
import { Command } from 'effect/ui'
import { type Filling, type PageOrder, PopupAsk, View } from '../wire.ts'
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
    Effect.promise(() => navigator.clipboard.writeText(text)).pipe(
      Effect.as(Message.Copied({ name })),
    ),
)

export const Close = Command.make('popup/Close', {}, () =>
  Effect.sync(() => {
    window.close()
    return Message.Ticked()
  }),
)
