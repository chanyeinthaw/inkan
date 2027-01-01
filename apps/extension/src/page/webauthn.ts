/**
 * Runs in the page's own world, in place of the browser's passkeys. It asks `passkeys.ts`, which the page cannot look
 * into, and leaves to the browser what Inkan has no passkey for. All that it says is public, and the background checks
 * the page's address itself.
 */
import { ANSWER, ASK, type PasskeyAnswer, type PasskeyAsk, toText } from './channel.ts'

const toBytes = (text: string) =>
  Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), letter =>
    letter.charCodeAt(0),
  ).buffer

const ES256 = -7

/** An object that the page takes for one of the browser's own. */
const like = <T extends object>(kind: { prototype: T }, fields: object): T =>
  Object.create(kind.prototype, Object.getOwnPropertyDescriptors(fields))

const tell = (ask: PasskeyAsk) =>
  document.dispatchEvent(new CustomEvent(ASK, { detail: JSON.stringify(ask) }))

let asked = 0

/** Asks Inkan. Nothing means that the browser should do it. */
function askInkan(what: PasskeyAsk['what'], signal: AbortSignal | undefined) {
  const id = `${Date.now()}-${(asked += 1)}`
  return new Promise<PasskeyAnswer | undefined>((resolve, reject) => {
    const end = () => document.removeEventListener(ANSWER, hear)
    const hear = (event: Event) => {
      if (!(event instanceof CustomEvent)) return
      const answer: PasskeyAnswer = JSON.parse(event.detail)
      if (answer.id !== id) return
      end()
      if (answer.is === 'refused') reject(new DOMException(answer.message, answer.name))
      else resolve(answer.is === 'browser' ? undefined : answer)
    }
    signal?.addEventListener(
      'abort',
      () => {
        end()
        tell({ id, what: { kind: 'cancel' } })
        reject(signal.reason)
      },
      { once: true },
    )
    document.addEventListener(ANSWER, hear)
    tell({ id, what })
  })
}

function credentialOf(answer: PasskeyAnswer, wantsProps: boolean) {
  if (answer.is !== 'made' && answer.is !== 'used') return null
  const { credential, client_data, auth_data } = answer
  const clientDataJSON = toBytes(client_data)
  const authenticatorData = toBytes(auth_data)
  const extensions = answer.is === 'made' && wantsProps ? { credProps: { rk: true } } : {}
  const response =
    answer.is === 'made'
      ? like(AuthenticatorAttestationResponse, {
          clientDataJSON,
          attestationObject: toBytes(answer.attestation),
          getAuthenticatorData: () => authenticatorData,
          getPublicKey: () => toBytes(answer.public_key),
          getPublicKeyAlgorithm: () => ES256,
          getTransports: () => ['internal', 'hybrid'],
        })
      : like(AuthenticatorAssertionResponse, {
          clientDataJSON,
          authenticatorData,
          signature: toBytes(answer.signature),
          userHandle: answer.handle === '' ? null : toBytes(answer.handle),
        })
  const shared = { clientDataJSON: client_data, authenticatorData: auth_data }
  return like(PublicKeyCredential, {
    id: credential,
    rawId: toBytes(credential),
    type: 'public-key',
    authenticatorAttachment: 'platform',
    response,
    getClientExtensionResults: () => extensions,
    toJSON: () => ({
      id: credential,
      rawId: credential,
      type: 'public-key',
      authenticatorAttachment: 'platform',
      clientExtensionResults: extensions,
      response:
        answer.is === 'made'
          ? {
              ...shared,
              attestationObject: answer.attestation,
              publicKey: answer.public_key,
              publicKeyAlgorithm: ES256,
              transports: ['internal', 'hybrid'],
            }
          : { ...shared, signature: answer.signature, userHandle: answer.handle || undefined },
    }),
  })
}

/** Frames of another website stay with the browser, which knows whether they may. */
function isOwnPage() {
  try {
    return window.top?.location.origin === location.origin
  } catch {
    return false
  }
}

function replace(credentials: CredentialsContainer) {
  const create = credentials.create.bind(credentials)
  const get = credentials.get.bind(credentials)

  credentials.create = async options => {
    const key = options?.publicKey
    const takes = key?.pubKeyCredParams ?? []
    if (
      key === undefined ||
      (takes.length > 0 && !takes.some(({ alg }) => alg === ES256)) ||
      key.authenticatorSelection?.authenticatorAttachment === 'cross-platform'
    ) {
      return create(options)
    }
    options?.signal?.throwIfAborted()
    const answer = await askInkan(
      {
        kind: 'create',
        rp: key.rp.id ?? location.hostname,
        title: key.rp.name,
        user: key.user.name,
        handle: toText(key.user.id),
        challenge: toText(key.challenge),
        exclude: (key.excludeCredentials ?? []).map(({ id }) => toText(id)),
      },
      options?.signal,
    )
    if (answer === undefined) return create(options)
    return credentialOf(answer, key.extensions?.credProps === true)
  }

  credentials.get = async options => {
    const key = options?.publicKey
    if (key === undefined) return get(options)
    options?.signal?.throwIfAborted()
    const isConditional = options?.mediation === 'conditional'
    const what = {
      kind: 'get',
      rp: key.rpId ?? location.hostname,
      challenge: toText(key.challenge),
      allow: (key.allowCredentials ?? []).map(({ id }) => toText(id)),
      is_conditional: isConditional,
    } as const
    if (!isConditional) {
      const answer = await askInkan(what, options?.signal)
      return answer === undefined ? get(options) : credentialOf(answer, false)
    }
    // Both offer theirs in the login field. Whichever is chosen first ends the other.
    const ending = new AbortController()
    const signals = options?.signal ? [options.signal, ending.signal] : [ending.signal]
    const signal = AbortSignal.any(signals)
    const ours = askInkan(what, signal).then(answer =>
      answer === undefined ? new Promise<never>(() => {}) : credentialOf(answer, false),
    )
    try {
      return await Promise.race([ours, get({ ...options, signal })])
    } finally {
      ending.abort()
      ours.catch(() => undefined)
    }
  }

  // Websites offer passkeys only where these say yes.
  PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable = async () => true
}

if (isSecureContext && 'PublicKeyCredential' in window && isOwnPage()) {
  replace(navigator.credentials)
}
