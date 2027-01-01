import AuthenticationServices
import SwiftUI

/// Offers the vault's logins and passkeys to other apps and to websites.
final class Provider: ASCredentialProviderViewController {
    override func prepareCredentialList(for services: [ASCredentialServiceIdentifier]) { show(.list(pages: services.map(\.identifier), field: "password")) }
    override func prepareOneTimeCodeCredentialList(for services: [ASCredentialServiceIdentifier]) { show(.list(pages: services.map(\.identifier), field: "otp")) }
    override func prepareCredentialList(for services: [ASCredentialServiceIdentifier], requestParameters: ASPasskeyCredentialRequestParameters) {
        let want = PasskeyWant(rp: requestParameters.relyingPartyIdentifier, clientHash: requestParameters.clientDataHash, allowed: requestParameters.allowedCredentials.map(\.base64url))
        show(.list(pages: services.map(\.identifier), field: "password", passkey: want))
    }

    /// Everything takes Face ID, so nothing is given without showing anything.
    override func provideCredentialWithoutUserInteraction(for request: any ASCredentialRequest) { extensionContext.cancelRequest(withError: ASExtensionError(.userInteractionRequired)) }

    /// One that the system offered and a person chose.
    override func prepareInterfaceToProvideCredential(for request: any ASCredentialRequest) {
        if let request = request as? ASPasskeyCredentialRequest, let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity {
            show(.passkey(PasskeyWant(rp: identity.relyingPartyIdentifier, clientHash: request.clientDataHash, allowed: [identity.credentialID.base64url])))
        } else if let id = request.credentialIdentity.recordIdentifier { show(.login(id)) } else { extensionContext.cancelRequest(withError: ASExtensionError(.credentialIdentityNotFound)) }
    }

    override func prepareInterface(forPasskeyRegistration request: any ASCredentialRequest) {
        guard let request = request as? ASPasskeyCredentialRequest, let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity, request.supportedAlgorithms.contains(.ES256) else {
            return extensionContext.cancelRequest(withError: ASExtensionError(.failed))
        }
        show(.register(.init(rp: identity.relyingPartyIdentifier, user: identity.userName, handle: identity.userHandle, clientHash: request.clientDataHash, excluded: request.excludedCredentials?.map(\.credentialID.base64url) ?? [])))
    }

    /// A login that was typed or made up. Only a person can say that it is worth keeping.
    @available(iOS 26.2, *)
    override func performWithoutUserInteractionIfPossible(savePasswordRequest request: ASSavePasswordRequest) {
        guard request.event == .generatedPasswordFilled, let core = try? Core.onDisk() else { return extensionContext.cancelRequest(withError: ASExtensionError(.userInteractionRequired)) }
        // It is in the generator's history until the form is sent, which asks to save it.
        Task {
            try? await core.keepGenerated(request.credential.password)
            extensionContext.completeSavePasswordRequest(completionHandler: nil)
        }
    }

    @available(iOS 26.2, *)
    override func prepareInterface(for request: ASSavePasswordRequest) {
        show(.save(.init(page: request.serviceIdentifier.identifier, title: request.title, user: request.credential.user, password: request.credential.password)) { [weak self] in self?.extensionContext.completeSavePasswordRequest(completionHandler: nil) })
    }

    @available(iOS 26.2, *)
    override func performWithoutUserInteraction(generatePasswordsRequest request: ASGeneratePasswordsRequest) {
        let rules = [request.passwordFieldPasswordRules, request.confirmPasswordFieldPasswordRules, request.passwordRulesFromQuirks].compactMap(\.self).joined(separator: ";").lowercased()
        // Rules look like `maxlength: 16; required: digit, lower; allowed: [-_]`.
        let most = rules.firstMatch(of: /maxlength:\s*(\d+)/).flatMap { Int($0.1) } ?? 20
        let hasSymbols = rules.isEmpty || rules.contains("special") || rules.contains("ascii-printable")
        Task {
            do {
                let core = try Core.onDisk()
                let password = try await core.generate(length: min(max(most, 8), 20), hasNumbers: true, hasSymbols: hasSymbols)
                extensionContext.completeGeneratePasswordRequest(results: [ASGeneratedPassword(kind: hasSymbols ? .strong : .alphanumeric, value: password)], completionHandler: nil)
            } catch { extensionContext.cancelRequest(withError: ASExtensionError(.failed)) }
        }
    }

    private func show(_ task: FillTask) {
        let page = FillPage(task: task) { [weak self] in self?.fill($0) } cancel: { [weak self] in
            self?.extensionContext.cancelRequest(withError: ASExtensionError($0))
        }
        let host = UIHostingController(rootView: page)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    private func fill(_ credential: any ASAuthorizationCredential) {
        switch credential {
        case let password as ASPasswordCredential: extensionContext.completeRequest(withSelectedCredential: password)
        case let code as ASOneTimeCodeCredential: extensionContext.completeOneTimeCodeRequest(using: code)
        case let passkey as ASPasskeyAssertionCredential: extensionContext.completeAssertionRequest(using: passkey)
        case let passkey as ASPasskeyRegistrationCredential: extensionContext.completeRegistrationRequest(using: passkey)
        default: break
        }
    }
}

/// What a website wants signed. It may name the passkeys that it knows.
private struct PasskeyWant {
    let rp: String
    let clientHash: Data
    let allowed: [String]

    func passkey(of entry: Entry) -> Passkey? { entry.passkeys.first { $0.rp == rp && (allowed.isEmpty || allowed.contains($0.id)) } }
}

private struct Registration {
    let rp: String
    let user: String
    let handle: Data
    let clientHash: Data
    let excluded: [String]
}

/// A login that someone used on a website.
private struct Typed {
    let page: String
    let title: String?
    let user: String
    let password: String

    /// Without a scheme and path, as people call it.
    var host: String { URL(string: page.contains("://") ? page : "https://\(page)")?.host()?.replacing(/^www\./, with: "") ?? page }
}

private enum FillTask {
    /// The logins that have the wanted field, and passkeys.
    case list(pages: [String], field: String, passkey: PasskeyWant? = nil)
    case login(String), passkey(PasskeyWant), register(Registration)
    case save(Typed, done: () -> Void)
}

private struct FillPage: View {
    let task: FillTask
    let fill: (any ASAuthorizationCredential) -> Void
    let cancel: (ASExtensionError.Code) -> Void
    @State private var vault = Result { try Core.onDisk() }
    @State private var entries: [Entry] = []
    @State private var matches: Set<String> = []
    @State private var search = ""
    @State private var action = Action()

    private var field: String { if case .list(_, let field, _) = task { field } else { "password" } }
    private var wanted: PasskeyWant? {
        switch task {
        case .list(_, _, let want): want
        case .passkey(let want): want
        case .login, .register, .save: nil
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch task {
                case .list: list
                case .login(let id): alone(entries.first { $0.id == id }, "Fill") { try await give(password: $0) }
                case .passkey(let want): alone(entries.first { want.passkey(of: $0) != nil }, "Sign In") { try await give(passkey: want, of: $0) }
                case .register(let want): register(want)
                case .save(let typed, let done): save(typed, done)
                }
            }
            .background(Color.page.ignoresSafeArea())
            .navigationTitle("Inkan").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { IconButton("Cancel", "x") { cancel(.userCanceled) } } }
        }
        .tint(.primary)
        .acting(action)
        .task { action.run(load) }
    }

    private var list: some View {
        let found = entries.found(search)
        let passkeys = found.filter { wanted?.passkey(of: $0) != nil }, logins = found.filter { $0.secrets.contains(field) }
        let here = logins.filter { matches.contains($0.id) }, others = logins.filter { !matches.contains($0.id) }
        return List {
            rows("Passkeys", passkeys) { entry in if let wanted { try await give(passkey: wanted, of: entry) } }
            rows("For this website", here, give)
            rows("Logins", others, give)
        }
        .cardList()
        .searchable(text: $search)
    }

    @ViewBuilder private func rows(_ title: String, _ entries: [Entry], _ work: @escaping (Entry) async throws -> Void) -> some View {
        if !entries.isEmpty {
            CardHeading(title)
            ForEach(entries) { entry in
                Button { action.run { try await work(entry) } } label: { EntryRow(entry: entry) }.buttonStyle(.plain).cardRow(entry, of: entries)
            }
        }
    }

    /// One that was chosen already. Face ID comes at once, and the button asks again.
    @ViewBuilder private func alone(_ entry: Entry?, _ verb: String, _ work: @escaping (Entry) async throws -> Void) -> some View {
        if let entry {
            question(entry.title, entry.username) { EntryTile(entry: entry, side: 72) } answer: { WideButton(verb, icon: "face") { action.run { try await work(entry) } } }
                .task { action.run { try await work(entry) } }
        }
    }

    /// The logins for the website come first, with the one for the same user on top, because the passkey can go into one.
    @ViewBuilder private func register(_ want: Registration) -> some View {
        let about = [want.user, want.rp].filter { !$0.isEmpty }.joined(separator: " · ")
        let here = entries.found("").filter { matches.contains($0.id) }.sorted { $0.username == want.user && $1.username != want.user }
        if here.isEmpty {
            question("Save a passkey?", about) { Seal(side: 72) } answer: { WideButton("Save", icon: "face") { action.run { try await save(want, in: nil) } } }
        } else {
            List {
                VStack(spacing: 6) {
                    Text("Save a passkey?").font(.title3.weight(.semibold))
                    Text(about).font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.top, 12).bareRow()
                rows("Save in", here) { try await save(want, in: $0) }
                CardHeading("Or")
                Button { action.run { try await save(want, in: nil) } } label: {
                    HStack(spacing: 12) {
                        Icon(name: "plus", side: 20).frame(width: 38, height: 38).background(Color.fill.opacity(0.55), in: .rect(cornerRadius: 11.4))
                        Text("New Login").fontWeight(.semibold)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 64).contentShape(.rect)
                }
                .buttonStyle(.plain).cardRow()
            }
            .cardList()
        }
    }

    /// The login that it changes, when there is exactly one for this user.
    @ViewBuilder private func save(_ typed: Typed, _ done: @escaping () -> Void) -> some View {
        let same = entries.filter { matches.contains($0.id) && ($0.username == typed.user || typed.user.isEmpty) }
        let old = same.count == 1 ? same[0] : nil
        question(old == nil ? "Save this login?" : "Change the password?", [typed.user, typed.host].filter { !$0.isEmpty }.joined(separator: " · ")) {
            if let old { EntryTile(entry: old, side: 72) } else { Seal(side: 72) }
        } answer: {
            WideButton(old == nil ? "Save" : "Change") {
                action.run {
                    let core = try vault.get()
                    let password = Value(name: "password", value: typed.password)
                    let all = ["kind": "login", "title": typed.title ?? typed.host, "urls": typed.page, "username": typed.user].filter { !$0.value.isEmpty }.map { Value(name: $0.key, value: $0.value) }
                    try await core.save(id: old?.id, fields: old == nil ? all + [password] : [password])
                    await settle(core)
                    done()
                }
            }
        }
    }

    private func question(_ title: String, _ detail: String, @ViewBuilder picture: () -> some View, @ViewBuilder answer: () -> some View) -> some View {
        VStack(spacing: 6) {
            picture().padding(.bottom, 8)
            Text(title).font(.title3.weight(.semibold))
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center).padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) { answer().padding(.horizontal, 16).padding(.bottom, 10) }
    }

    private func load() async throws {
        let core = try vault.get()
        let logins = try await core.entries().filter { $0.kind == .login && !$0.isTrashed }
        if case .list(let pages, _, _) = task { for page in pages { matches.formUnion(try await core.match(page)) } }
        if case .save(let typed, _) = task { matches = Set(try await core.match(typed.page.contains("://") ? typed.page : "https://\(typed.page)")) }
        if case .register(let want) = task { matches = Set(try await core.match("https://\(want.rp)")) }
        switch task {
        case .login(let id) where !logins.contains { $0.id == id }: cancel(.credentialIdentityNotFound)
        case .passkey(let want) where !logins.contains { want.passkey(of: $0) != nil }: cancel(.credentialIdentityNotFound)
        case .register(let want) where logins.contains { $0.passkeys.contains { want.excluded.contains($0.id) } }: cancel(.matchedExcludedCredential)
        default: break
        }
        entries = logins
    }

    private func keys(_ core: Core, _ reason: String) async throws -> String {
        let keys = Keys(core)
        guard keys.isHere else { throw CoreError(message: "This iPhone cannot approve") }
        return try await keys.open(reason)
    }

    private func give(password entry: Entry) async throws {
        let core = try vault.get()
        let value = try await core.read(entry.id, [field], keys: keys(core, "Fill \(entry.title)")).first?.value ?? ""
        if field == "otp" { fill(ASOneTimeCodeCredential(code: try await core.code(value).code)) } else { fill(ASPasswordCredential(user: entry.username, password: value)) }
    }

    private func give(passkey want: PasskeyWant, of entry: Entry) async throws {
        let core = try vault.get()
        guard let passkey = want.passkey(of: entry), let id = Data(base64url: passkey.id) else { return }
        let secret = try await core.read(entry.id, [passkey.field], keys: keys(core, "Sign in to \(want.rp)")).first?.value ?? ""
        let used = try await core.usePasskey(secret, rp: want.rp, clientHash: want.clientHash)
        guard let handle = Data(base64url: used.handle), let signature = Data(base64url: used.signature), let data = Data(base64url: used.authData) else { throw CoreError(message: "This passkey is damaged") }
        fill(ASPasskeyAssertionCredential(userHandle: handle, relyingParty: want.rp, signature: signature, clientDataHash: want.clientHash, authenticatorData: data, credentialID: id))
    }

    /// Sends what was saved, because a website may ask on another device next, and lets the system offer it.
    private func settle(_ core: Core) async {
        try? await core.sync()
        if let entries = try? await core.entries() { await Identities.update(entries) }
    }

    private func save(_ want: Registration, in login: Entry?) async throws {
        let core = try vault.get()
        _ = try await keys(core, "Save a passkey for \(want.rp)")
        let made = try await core.makePasskey(rp: want.rp, user: want.user, handle: want.handle, entry: login?.id)
        guard let id = Data(base64url: made.id), let attestation = Data(base64url: made.attestation) else { throw CoreError(message: "The passkey was not made") }
        await settle(core)
        fill(ASPasskeyRegistrationCredential(relyingParty: want.rp, clientDataHash: want.clientHash, credentialID: id, attestationObject: attestation))
    }
}
