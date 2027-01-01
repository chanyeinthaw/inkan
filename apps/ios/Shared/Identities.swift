#if INKAN_AUTOFILL
import AuthenticationServices

/// Tells the system which logins and passkeys there are, so that it offers them over the keyboard. It learns names and
/// websites, which are not secret, and asks the AutoFill extension for the rest.
enum Identities {
    private static var last: [Entry] = []

    static func update(_ entries: [Entry]) async {
        let entries = entries.filter { $0.kind == .login && !$0.isTrashed }
        let store = ASCredentialIdentityStore.shared
        guard entries != last, await store.state().isEnabled else { return }
        var all: [any ASCredentialIdentity] = []
        for entry in entries {
            if entry.secrets.contains("password"), !entry.username.isEmpty {
                all += entry.urls.map { ASPasswordCredentialIdentity(serviceIdentifier: .init(identifier: $0, type: .URL), user: entry.username, recordIdentifier: entry.id) }
            }
            all += entry.passkeys.compactMap { passkey in
                Data(base64url: passkey.id).map { ASPasskeyCredentialIdentity(relyingPartyIdentifier: passkey.rp, userName: passkey.user, credentialID: $0, userHandle: Data(), recordIdentifier: entry.id) }
            }
        }
        do {
            try await store.replaceCredentialIdentities(all)
            last = entries
        } catch { last = [] }
    }
}
#endif
