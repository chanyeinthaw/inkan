/** The pages that people see of a relay. */
import { Effect } from 'effect'
import { HttpServerResponse } from 'effect/http'
import { account, connect, open, signIn } from './browser.ts'
import { clerkKeyOf, clerkUrlOf } from './settings.ts'

const STYLE = `:root{color-scheme:light dark;--page:#fcfcfc;--ink:#141414;--dim:#6e6e73;--edge:#0000001a;--raised:#fff;--seal:#d5402b}
@media(prefers-color-scheme:dark){:root{--page:#0b0b0c;--ink:#f4f4f4;--dim:#98989d;--edge:#ffffff21;--raised:#1a1a1c;--seal:#e2523c}}
*{box-sizing:border-box}[hidden]{display:none!important}
body{margin:0;min-height:100dvh;display:grid;place-items:center;padding:24px;background:var(--page);color:var(--ink);font:400 16px/1.4 system-ui}
main{width:100%;max-width:340px;display:grid;gap:12px;text-align:center}
svg{width:64px;height:64px;margin:0 auto 4px;border-radius:15px;outline:1px solid var(--edge);outline-offset:-1px}
h1{margin:0 0 12px;font-size:20px;font-weight:600}
form{display:grid;gap:12px}
input,button,a.go{width:100%;height:50px;border-radius:25px;font:inherit;text-align:center}
input{border:1px solid var(--edge);background:var(--raised);color:inherit;outline-offset:2px}
input[name=code]{font-size:20px;letter-spacing:.3em;font-variant-numeric:tabular-nums}
button,a.go{display:grid;place-items:center;border:0;background:var(--ink);color:var(--page);font-weight:600;text-decoration:none;cursor:pointer}
button.quiet{background:none;color:var(--dim)}button:disabled{opacity:.5;cursor:default}
ul{list-style:none;margin:0;padding:0;border:1px solid var(--edge);border-radius:24px;background:var(--raised);text-align:left}ul:empty{display:none}
li{display:flex;align-items:center;gap:12px;min-height:68px;padding:10px 14px 10px 18px}li+li{border-top:1px solid var(--edge)}
li div{flex:1;min-width:0;display:grid}b{font-weight:600}small{font-size:13px;color:var(--dim);font-variant-numeric:tabular-nums}
li button{width:auto;height:36px;padding:0 14px;font-size:14px;background:none;color:inherit;border:1px solid var(--edge)}
#mine{display:grid;gap:12px}dialog{width:min(340px,calc(100% - 48px));padding:24px;border:0;border-radius:28px;background:var(--page);color:inherit;text-align:center}dialog::backdrop{background:#0007}
dialog h2{margin:0 0 8px;font-size:18px;font-weight:600}dialog p{color:var(--dim);margin-bottom:18px}dialog div{display:grid;grid-template-columns:1fr 1fr;gap:10px}dialog #no{background:var(--edge);color:inherit}
p{margin:0;color:var(--seal);font-size:14px;min-height:20px}`

const SEAL = `<svg viewBox="0 0 1024 1024" aria-hidden="true"><path fill="#F8F7F4" d="M0 0H512V1024H0Z"/><path fill="#101011" d="M512 0H1024V1024H512Z"/><path fill="none" stroke="#E5391C" stroke-width="56" d="M512 200A234 234 0 0 0 512 668M512 356H291.4M512 512H291.4M512 356A234 234 0 0 1 512 824M512 512H732.6M512 668H732.6"/></svg>`

/** `allowed` is what the page needs from elsewhere. */
const page = (title: string, body: string, allowed = '') =>
  HttpServerResponse.text(
    `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title><style>${STYLE}</style><main>${SEAL}${body}</main></html>`,
    {
      contentType: 'text/html; charset=utf-8',
      headers: {
        'content-security-policy': `default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'; script-src 'unsafe-inline'${allowed}`,
        'referrer-policy': 'no-referrer',
        'x-content-type-options': 'nosniff',
      },
    },
  )

/** A link to join a vault that was opened in a browser, as an iPhone's camera does. */
export const invitePage = page(
  'Inkan',
  `<h1>Join a Vault</h1><a class="go" id="open">Open Inkan</a><script>(${open})()</script>`,
)

/** The parts of a page where somebody signs in with an email and a code. */
const signInParts = `<form id="email" data-part><input name="email" type="email" autocomplete="email" placeholder="Email" aria-label="Email" required autofocus><div id="clerk-captcha"></div><button>Continue</button></form>
<form id="code" data-part hidden><input name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" aria-label="Code" required><div id="check"></div><button>Sign In</button><button type="button" class="quiet" id="again">Other Email</button></form>`

/** The page where the vault gets its room, and the one that shows who has a place in it. */
export const makeAccountPages = Effect.gen(function* () {
  const clerk = yield* clerkUrlOf
  const key = yield* clerkKeyOf
  // Where Clerk finds out whether a robot signs up. It uses other ports too.
  const robots = 'https://challenges.cloudflare.com https://*.protect.clerk.com'
  const make = (title: string, heading: string, parts: string, work: typeof connect) =>
    page(
      title,
      `<h1 id="title">${heading}</h1>
${signInParts}
${parts}
<p id="problem" role="alert"></p>
<script src="${clerk}/npm/@clerk/clerk-js@6/dist/clerk.browser.js" data-clerk-publishable-key="${key}" crossorigin="anonymous"></script>
<script>(${work})(${signIn})</script>`,
      ` ${clerk} ${robots}; connect-src 'self' ${clerk} https://*.protect.clerk.com:*; frame-src ${robots}; img-src data: https://img.clerk.com; worker-src blob:`,
    )
  return {
    connect: make(
      'Connect Inkan',
      'Connect Your Devices',
      `<form id="replace" data-part hidden><button>Replace</button></form>
<a class="go" id="open" data-part hidden>Open Inkan</a>`,
      connect,
    ),
    account: make(
      'Inkan Relay',
      'Sign In',
      `<div id="mine" data-part hidden><ul id="devices"></ul><small id="mail"></small><button type="button" class="quiet" id="out">Sign Out</button></div>
<dialog id="free"><h2>Free this place?</h2><p>The device stays in your vault and can connect again when a place is free. If you lost it, remove it in Inkan too.</p><div><button type="button" id="no">Cancel</button><button type="button" id="yes">Free Place</button></div></dialog>`,
      account,
    ),
  }
})
