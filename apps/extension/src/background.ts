import { Effect, Layer, ManagedRuntime, Option, Schema, Context } from 'effect'
import { Core } from './core/core.ts'
import { type Hub, makeHub } from './hub.ts'
import { Icons } from './icons.ts'
import { Store } from './store.ts'
import { type Filling, PageAsk, PopupAsk } from './wire.ts'

class Background extends Context.Service<Background, Hub>()('@inkan/extension/background') {
  static readonly layer = Layer.effect(this, makeHub).pipe(
    Layer.provide([Core.layer, Icons.layer, Store.layer]),
  )
}

const runtime = ManagedRuntime.make(Background.layer)
const run = <A, E>(work: (hub: Hub) => Effect.Effect<A, E>) =>
  runtime.runPromise(Effect.flatMap(Background, work))
const start = <E>(work: (hub: Hub) => Effect.Effect<void, E>) =>
  void run(hub => work(hub).pipe(Effect.ignore))

const decodePage = Schema.decodeUnknownOption(PageAsk)
const decodePopup = Schema.decodeUnknownOption(PopupAsk)

const failed = (error: Readonly<{ message: string }>): Filling => ({
  state: 'failed',
  message: error.message,
})

// Chrome only wakes the background for listeners that are there at once.
chrome.runtime.onMessage.addListener((message, sender, respond) => {
  if (sender.id !== chrome.runtime.id) return false
  const { tab, documentId, origin } = sender
  if (sender.url?.startsWith(chrome.runtime.getURL('')) === true) {
    const ask = Option.getOrUndefined(decodePopup(message))
    if (ask === undefined) return false
    void run(hub => hub.popup(ask)).then(respond)
    return true
  }
  const ask = Option.getOrUndefined(decodePage(message))
  // The browser says where a page is from. One that is sandboxed or no website gets nothing.
  if (ask === undefined || tab?.id === undefined || documentId === undefined) return false
  if (origin === undefined || !/^https?:\/\//.test(origin)) return false
  const from = { tab: tab.id, document: documentId, origin }
  void run(hub =>
    hub.page(from, ask).pipe(Effect.catch(error => Effect.succeed(failed(error)))),
  ).then(respond)
  return true
})

chrome.tabs.onRemoved.addListener(id => start(hub => hub.closed(id)))
chrome.commands.onCommand.addListener((command, tab) => {
  const { id, url } = tab ?? {}
  if (command === 'fill' && id !== undefined && url !== undefined) {
    start(hub => hub.shortcut(id, url))
  }
})

void chrome.action.setBadgeBackgroundColor({ color: '#5c5c62' })
void chrome.action.setBadgeTextColor({ color: '#ffffff' })
chrome.tabs.onUpdated.addListener((id, { status }, { url }) => {
  if (status === 'complete' && url !== undefined) start(hub => hub.count(id, url))
})
chrome.tabs.onActivated.addListener(({ tabId }) => {
  void chrome.tabs.get(tabId).then(({ url }) => {
    if (url !== undefined) start(hub => hub.count(tabId, url))
  })
})

chrome.runtime.onStartup.addListener(() => start(hub => hub.tick))

void chrome.alarms.create('tick', { periodInMinutes: 1 })
chrome.alarms.onAlarm.addListener(() => start(hub => hub.tick))

chrome.idle.setDetectionInterval(15 * 60)
chrome.idle.onStateChanged.addListener(state => {
  if (state !== 'active') start(hub => hub.lock)
})
