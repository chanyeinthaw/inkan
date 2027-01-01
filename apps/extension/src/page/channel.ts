/** What `webauthn.ts` and `passkeys.ts` tell each other, as JSON in events of the document. Bytes are in base64url. */
export const ASK = 'inkan-passkey-ask'
export const ANSWER = 'inkan-passkey-answer'

export interface CreatePasskey {
  readonly kind: 'create'
  readonly rp: string
  /** What the website calls itself and the user. */
  readonly title: string
  readonly user: string
  readonly handle: string
  readonly challenge: string
  readonly exclude: ReadonlyArray<string>
}

export interface GetPasskey {
  readonly kind: 'get'
  readonly rp: string
  readonly challenge: string
  /** Only these, unless it is empty. */
  readonly allow: ReadonlyArray<string>
  /** Offered in the login field, without asking. */
  readonly is_conditional: boolean
}

export interface PasskeyAsk {
  readonly id: string
  readonly what: CreatePasskey | GetPasskey | Readonly<{ kind: 'cancel' }>
}

interface Signed {
  readonly credential: string
  readonly client_data: string
  readonly auth_data: string
}

export type MadePasskey = Signed & Readonly<{ is: 'made'; attestation: string; public_key: string }>
export type UsedPasskey = Signed & Readonly<{ is: 'used'; signature: string; handle: string }>

export type PasskeyAnswer = Readonly<{ id: string }> &
  (
    | MadePasskey
    | UsedPasskey
    /** The browser should do it. */
    | Readonly<{ is: 'browser' }>
    | Readonly<{ is: 'refused'; name: string; message: string }>
  )

/** Bytes in base64url. */
export const toText = (bytes: BufferSource) =>
  btoa(
    Array.from(
      ArrayBuffer.isView(bytes)
        ? new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength)
        : new Uint8Array(bytes),
      byte => String.fromCharCode(byte),
    ).join(''),
  )
    .replaceAll('+', '-')
    .replaceAll('/', '_')
    .replaceAll('=', '')
