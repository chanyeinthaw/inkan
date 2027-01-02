/** The two pages that people see of a relay. */
import { Effect } from 'effect'
import { HttpServerResponse } from 'effect/http'
import { connect, open } from './browser.ts'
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

/** Where the owner signs in and the vault gets its room. */
export const makeConnectPage = Effect.gen(function* () {
  const clerk = yield* clerkUrlOf
  const key = yield* clerkKeyOf
  // Where Clerk finds out whether a robot signs up. It uses other ports too.
  const robots = 'https://challenges.cloudflare.com https://*.protect.clerk.com'
  return page(
    'Connect Inkan',
    `<h1 id="title">Connect Your Devices</h1>
<form id="email"><input name="email" type="email" autocomplete="email" placeholder="Email" aria-label="Email" required autofocus><div id="clerk-captcha"></div><button>Continue</button></form>
<form id="code" hidden><input name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="6" aria-label="Code" required><div id="check"></div><button>Sign In</button><button type="button" class="quiet" id="again">Other Email</button></form>
<form id="replace" hidden><button>Replace</button></form>
<a class="go" id="open" hidden>Open Inkan</a>
<p id="problem" role="alert"></p>
<script src="${clerk}/npm/@clerk/clerk-js@6/dist/clerk.browser.js" data-clerk-publishable-key="${key}" crossorigin="anonymous"></script>
<script>(${connect})()</script>`,
    ` ${clerk} ${robots}; connect-src 'self' ${clerk} https://*.protect.clerk.com:*; frame-src ${robots}; img-src data: https://img.clerk.com; worker-src blob:`,
  )
})
