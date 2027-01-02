import SwiftUI

/// Where the person is in the app.
@Observable
final class Navigator {
    enum Place { case vault, codes, approvals, more }
    enum Page: Hashable { case entry(String), history(String), session(String), collection(String), activity(String?), health, devices, generator, unattended, generatorHistory, trash, settings, backup, importing }

    var place = Place.vault
    var paths: [Place: [Page]] = [:]
    /// Whether the keyboard is up, which takes the place of the tabs.
    var isTyping = false

    func path(_ place: Place) -> Binding<[Page]> { .init { self.paths[place] ?? [] } set: { self.paths[place] = $0 } }
    /// Opens a page over the one that shows.
    func open(_ page: Page) { paths[place, default: []].append(page) }
    func back() { _ = paths[place]?.popLast() }
}

@main
struct InkanApp: App {
    @State private var cover = Cover()

    var body: some Scene {
        WindowGroup { Root().onAppear { cover.start() } }
    }
}

private struct Root: View {
    @State private var vault = Result { try Vault(core: .onDisk()) }

    var body: some View {
        switch vault {
        case .success(let vault): Home().environment(vault).environment(\.siteIcon) { [core = vault.core] host in await core.siteIcon(host) }.tint(.primary)
        case .failure(let error): ContentUnavailableView(error.localizedDescription, systemImage: "exclamationmark.triangle")
        }
    }
}

private struct Home: View {
    @Environment(Vault.self) private var vault
    @Environment(\.scenePhase) private var scene

    var body: some View {
        @Bindable var vault = vault
        Group {
            switch vault.status?.stage {
            case .new, .joining: Setup()
            case .ready: Shell()
            case .removed: Removed()
            case nil: if vault.problem.isEmpty { Color.page.ignoresSafeArea() } else { ContentUnavailableView(vault.problem, systemImage: "exclamationmark.triangle") }
            }
        }
        .task {
            await vault.refresh()
            await vault.run()
        }
        .onChange(of: scene) { _, now in Task { if now == .active { await vault.pull() } else if now == .background { await vault.rest() } } }
        .onOpenURL { url in vault.linkAction.run { try vault.open(link: url.absoluteString) } }
    }
}

/// Shown once another device has removed this one.
private struct Removed: View {
    @Environment(Vault.self) private var vault
    @State private var action = Action()

    var body: some View {
        VStack(spacing: 20) {
            Seal(side: 104)
            Text("This iPhone Was Removed").font(.title2.weight(.semibold))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .footer { WideButton("Start Again") { action.run { try await vault.startAgain() } } }
        .acting(action)
    }
}

/// Lies over everything, sheets too, while the app is not in use, so that the app switcher shows none of it.
final class Cover {
    private var window: UIWindow?

    func start() {
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: Color.page.ignoresSafeArea().overlay { Seal(side: 104) })
        self.window = window
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(resign), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(show), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(hide), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// Face ID's own sheet also makes the app inactive.
    @objc private func resign() { if !Keys.isAsking { show() } }
    @objc private func show() { window?.isHidden = false }
    @objc private func hide() { window?.isHidden = true }
}
