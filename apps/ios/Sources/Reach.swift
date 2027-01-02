import AuthenticationServices
import SwiftUI

/// The account at the Inkan relay, only to show it.
enum Account {
    private static let key = "relay-account"
    static var email: String? { UserDefaults.standard.string(forKey: key) }
    static func keep(_ email: String) { UserDefaults.standard.set(email, forKey: key) }
}

/// Choosing the relay that connects the devices: Inkan's, or one on the owner's own Cloudflare account.
struct ReachSheet: View {
    private enum Way { case inkan, cloudflare }

    @Environment(Vault.self) private var vault
    @Environment(\.webAuthenticationSession) private var browser
    @State private var way = Way.inkan
    @State private var token = ""
    @State private var found: TokenFound?
    @State private var account: CloudAccount?
    @State private var isExplaining = false
    @State private var action = Action()

    /// Whether the vault has none yet, which is how the setup ends.
    private var isFirst: Bool { vault.status?.relay == nil }

    var body: some View {
        NavigationStack {
            CardPage {
                choice(.inkan, Relay.name(Relay.inkan)) { Seal(side: 25) } rows: {
                    Line("It can read", "Nothing")
                    Line("It stores", "Nothing of your vault")
                }
                choice(.cloudflare, "My Cloudflare") { Icon(name: "cloud", side: 25) } rows: {
                    HStack(spacing: 0) {
                        FieldLine(label: "API token", text: $token, prompt: "Paste your token", keyboard: .asciiCapable)
                        if let found { mark(found).padding(.trailing, 14) }
                    }
                    if let found, found.isReady, let account {
                        if found.accounts.count == 1 { Line("Account", account.name) } else {
                            Menu { ForEach(found.accounts) { one in Button(one.name) { self.account = one } } } label: {
                                Line(label: "Account") {
                                    Text(account.name)
                                    Icon(name: "sort", side: 17)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        if !account.address.isEmpty { Line("Address", account.address) }
                    }
                    Line("Devices", "No limit")
                }
            }
            .footer {
                if way == .inkan { WideButton("Sign In") { action.run(signIn) } } else {
                    WideButton(action.isBusy ? "Connecting…" : "Connect") { action.run(connect) }.disabled(found?.isReady != true)
                }
                WideButton(isFirst ? "Not Now" : "Cancel", look: .link) { vault.asked = nil }
            }
            .navigationTitle("Connect Your Devices").navigationBarTitleDisplayMode(.inline)
        }
        .acting(action)
        .interactiveDismissDisabled(action.isBusy)
        .task(id: token) { await look() }
    }

    /// One of the two, which is open while it is chosen.
    private func choice(_ one: Way, _ name: String, @ViewBuilder icon: () -> some View, @ViewBuilder rows: () -> some View) -> some View {
        Card {
            Button { withAnimation(.snappy) { way = one } } label: {
                HStack(spacing: 12) {
                    icon()
                    Text(name).fontWeight(.medium)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).frame(minHeight: 54).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(way == one ? .isSelected : [])
            if way == one { rows() }
        }
        .overlay { if way == one { RoundedRectangle(cornerRadius: 24).strokeBorder(.primary, lineWidth: 1.5).allowsHitTesting(false) } }
    }

    /// Whether the token is enough, and behind a tap what it lacks.
    @ViewBuilder private func mark(_ found: TokenFound) -> some View {
        if found.isReady { Icon(name: "check", side: 20).foregroundStyle(.green).accessibilityLabel("Token works") } else {
            Button { isExplaining = true } label: { Icon(name: "alert", side: 21).foregroundStyle(Color.seal).frame(width: 30, height: 44).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel("The token lacks something")
                .popover(isPresented: $isExplaining) {
                    VStack(alignment: .leading, spacing: 11) {
                        ForEach(found.checks, id: \.self) { check in
                            HStack(spacing: 10) {
                                Icon(name: check.isOk ? "check" : "x", side: 17).foregroundStyle(check.isOk ? .green : Color.seal)
                                Text(check.name).font(.subheadline)
                            }
                            .accessibilityElement(children: .ignore).accessibilityLabel(check.name).accessibilityValue(check.isOk ? "Yes" : "Missing")
                        }
                    }
                    .padding(16).presentationCompactAdaptation(.popover)
                }
        }
    }

    private func look() async {
        (found, account) = (nil, nil)
        let text = token.trimmingCharacters(in: .whitespacesAndNewlines)
        // Typing goes on, or it is only a part of one.
        guard text.count >= 20, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
        do {
            let reply = try await vault.core.look(token: text)
            guard !Task.isCancelled else { return }
            (found, account) = (reply, reply.accounts.first)
        } catch { action.problem = error.localizedDescription }
    }

    private func connect() async throws {
        guard let account else { return }
        // First, so that nothing is made when the owner says no.
        let keys = try await vault.keys.open("Connect your devices")
        try await use(vault.core.makeRelay(token: token.trimmingCharacters(in: .whitespacesAndNewlines), account: account), keys)
    }

    private func signIn() async throws {
        let begun = try await vault.core.signIn()
        let back: URL
        do { back = try await browser.authenticate(using: begun.page, callbackURLScheme: "inkan") } catch ASWebAuthenticationSessionError.canceledLogin { return }
        let got = try await vault.core.signedIn(begun, link: back.absoluteString)
        try await use(got.place, vault.keys.open("Connect your devices"))
        Account.keep(got.email)
    }

    private func use(_ room: Room, _ keys: String) async throws {
        let wasFirst = isFirst
        try await vault.change { try await $0.use(room, keys: keys) }
        vault.asked = wasFirst ? .invite : nil
    }
}
