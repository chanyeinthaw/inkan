import AuthenticationServices
import SwiftUI

/// Offers the vault's logins to other apps and to websites.
final class Provider: ASCredentialProviderViewController {
    override func prepareCredentialList(for services: [ASCredentialServiceIdentifier]) { show(services, field: "password") }
    override func prepareOneTimeCodeCredentialList(for services: [ASCredentialServiceIdentifier]) { show(services, field: "otp") }

    private func show(_ services: [ASCredentialServiceIdentifier], field: String) {
        let page = LoginList(pages: services.map(\.identifier), field: field) { [weak self] in self?.fill($0) } cancel: { [weak self] in
            self?.extensionContext.cancelRequest(withError: ASExtensionError(.userCanceled))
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
        default: break
        }
    }
}

/// The logins that have the wanted field, those for the page first.
private struct LoginList: View {
    let pages: [String]
    let field: String
    let fill: (any ASAuthorizationCredential) -> Void
    let cancel: () -> Void
    @State private var vault = Result { try Core.onDisk() }
    @State private var entries: [Entry] = []
    @State private var matches: Set<String> = []
    @State private var search = ""
    @State private var action = Action()

    var body: some View {
        let found = entries.found(search)
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(found.filter { matches.contains($0.id) }) { row($0) }
                    if !matches.isEmpty { Rectangle().fill(Color.edge).frame(height: .hairline).padding(.horizontal, 18).padding(.vertical, 8) }
                    ForEach(found.filter { !matches.contains($0.id) }) { row($0) }
                }
                .buttonStyle(.plain)
            }
            .background(Color.page.ignoresSafeArea())
            .searchable(text: $search)
            .navigationTitle("Inkan").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { IconButton("Cancel", "x", action: cancel) } }
        }
        .tint(.primary)
        .acting(action)
        .task { action.run(load) }
    }

    private func row(_ entry: Entry) -> some View { Button { action.run { try await choose(entry) } } label: { EntryRow(entry: entry) } }

    private func load() async throws {
        let core = try vault.get()
        let found = try await core.entries().filter { $0.kind == .login && $0.has(field) }
        for page in pages { matches.formUnion(try await core.match(page)) }
        matches.formIntersection(found.map(\.id))
        entries = found
    }

    private func choose(_ entry: Entry) async throws {
        let core = try vault.get()
        let keys = Keys(core)
        guard keys.isHere else { throw CoreError(message: "This iPhone cannot approve") }
        let value = try await core.read(entry.id, [field], keys: keys.open("Fill \(entry.title)")).first?.value ?? ""
        if field == "otp" { fill(ASOneTimeCodeCredential(code: try await core.code(value).code)) } else { fill(ASPasswordCredential(user: entry.username, password: value)) }
    }
}
