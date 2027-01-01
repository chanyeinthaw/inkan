import SwiftUI

/// The tabs, and over them what a request or a new device asks.
struct Shell: View {
    @Environment(Vault.self) private var vault
    @State private var navigator = Navigator()

    var body: some View {
        @Bindable var navigator = navigator
        @Bindable var vault = vault
        // The system's own bar cannot look like this one, which stays while pages open and close above it.
        TabView(selection: $navigator.place) {
            Tab(value: .vault) { VaultPlace().toolbarVisibility(.hidden, for: .tabBar) }
            Tab(value: .codes) { CodesPlace().toolbarVisibility(.hidden, for: .tabBar) }
            Tab(value: .approvals) { ApprovalsPlace().toolbarVisibility(.hidden, for: .tabBar) }
            Tab(value: .more) { MorePlace().toolbarVisibility(.hidden, for: .tabBar) }
        }
        .overlay(alignment: .bottom) { if !navigator.isTyping { TabBar().transition(.opacity) } }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .environment(navigator)
        .acting(vault.linkAction)
        .alert(vault.failure, isPresented: .init { !vault.failure.isEmpty } set: { if !$0 { vault.failure = "" } }) { Button("OK") {} }
        .sheet(item: $vault.asked) { asked in
            switch asked {
            case .request(let request): ApproveSheet(request: request)
            case .join(let link, let device): AddDeviceSheet(link: link, device: device)
            case .setUp(let url, let code): SetUpSheet(url: url, code: code)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in withAnimation(.snappy(duration: 0.25)) { navigator.isTyping = true } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in withAnimation(.snappy(duration: 0.25)) { navigator.isTyping = false } }
    }
}

/// A tab's pages, over its first one.
struct Pages<First: View>: View {
    let place: Navigator.Place
    @ViewBuilder let first: First
    @Environment(Navigator.self) private var navigator

    var body: some View {
        NavigationStack(path: navigator.path(place)) {
            first.navigationBarTitleDisplayMode(.inline).navigationDestination(for: Navigator.Page.self) { page in
                Group {
                    switch page {
                    case .entry(let id): EntryPage(id: id)
                    case .history(let id): HistoryPage(id: id)
                    case .session(let id): SessionPage(id: id)
                    case .collection(let name): CollectionPage(name: name)
                    case .activity(let entry): ActivityPage(entry: entry)
                    case .health: HealthPage()
                    case .devices: DevicesPage()
                    case .generator: GeneratorPage()
                    case .generatorHistory: GeneratorHistoryPage()
                    case .unattended: UnattendedPage()
                    case .trash: TrashPage()
                    case .settings: SettingsPage()
                    case .backup: BackupPage()
                    case .importing: ImportPage()
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

/// The tabs. What marks the chosen one lies flat and grey, and turns to glass while it moves:
/// from tab to tab after a tap, or under a finger that is dragged along.
private struct TabBar: View {
    @Environment(Navigator.self) private var navigator
    @Environment(Vault.self) private var vault
    /// Where the mark is while a finger moves it, from the left.
    @State private var held: CGFloat?
    @State private var isGlass = false
    /// Counts moves, so that only the end of the last one lays the mark flat again.
    @State private var moves = 0

    private static let places: [Navigator.Place] = [.vault, .codes, .approvals, .more]
    private static let size = CGSize(width: 70, height: 46)
    private static let step: CGFloat = 84

    private var chosen: Int { Self.places.firstIndex(of: navigator.place) ?? 0 }
    private var over: Int { held.map(Self.nearest) ?? chosen }

    private static func nearest(_ x: CGFloat) -> Int { min(max(Int((x / step).rounded()), 0), places.count - 1) }

    var body: some View {
        HStack(spacing: Self.step - Self.size.width) {
            tab(0, "Vault") { _ in Icon(name: "vault", side: 25) }
            tab(1, "Codes") { _ in Icon(name: "codes", side: 25) }
            tab(2, "Approvals", waiting: vault.requests.waiting.count) { _ in Icon(name: "stamp", side: 25) }
            tab(3, "More") { Icon(name: "more", style: $0 ? .solid : .line, side: 25) }
        }
        .background(alignment: .leading) { mark }
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let x = min(max(drag.location.x - Self.size.width / 2, 0), Self.step * CGFloat(Self.places.count - 1))
                    // A finger that only taps moves the mark when it lets go.
                    guard held != nil || abs(drag.translation.width) > 8 else { return }
                    moves += 1
                    withAnimation(.spring(duration: 0.25, bounce: 0.2)) { (held, isGlass) = (x, true) }
                }
                .onEnded { choose(Self.nearest($0.location.x - Self.size.width / 2)) }
        )
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: over)
    }

    private var mark: some View {
        ZStack {
            Capsule().fill(Color.fill).opacity(isGlass ? 0 : 1)
            if isGlass { Color.clear.glassEffect(.regular.interactive(), in: .capsule).transition(.opacity) }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .scaleEffect(x: isGlass ? 1.16 : 1, y: isGlass ? 1.1 : 1)
        .offset(x: held ?? CGFloat(chosen) * Self.step)
    }

    private func choose(_ index: Int) {
        // A tap on the tab one is in goes back to its first page.
        if held == nil, index == chosen { return withAnimation { navigator.paths[navigator.place] = [] } }
        moves += 1
        let move = moves
        withAnimation(.easeOut(duration: 0.12)) { isGlass = true }
        withAnimation(.spring(duration: 0.38, bounce: 0.25)) {
            held = nil
            navigator.place = Self.places[index]
        } completion: {
            guard move == moves else { return }
            withAnimation(.easeOut(duration: 0.2)) { isGlass = false }
        }
    }

    private func tab(_ index: Int, _ name: String, waiting: Int = 0, @ViewBuilder _ picture: (Bool) -> some View) -> some View {
        let isOn = over == index
        return picture(isOn)
            .foregroundStyle(isOn ? .primary : .secondary)
            .frame(width: Self.size.width, height: Self.size.height)
            .overlay(alignment: .topTrailing) { if waiting > 0, !isOn { Circle().fill(Color.seal).frame(width: 9, height: 9).offset(x: -16, y: 8) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(waiting > 0 ? "\(waiting) waiting" : "")
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { choose(index) }
    }
}

/// The room that the tabs take.
private struct TabSpace: View {
    @Environment(Navigator.self) private var navigator
    var body: some View { if !navigator.isTyping { Color.clear.frame(height: 58) } }
}

extension View {
    /// The page's colour, and room for the tabs, which lie over every page.
    func onPage() -> some View { background(Color.page.ignoresSafeArea()).modifier(BottomBar()) }

    /// Controls above the tabs, which the page fades out behind.
    func dock(@ViewBuilder _ controls: () -> some View) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                controls()
                TabSpace()
            }
            .frame(maxWidth: .infinity)
            .background { Veil().ignoresSafeArea(edges: .bottom) }
        }
    }

    /// Buttons at the end of a page without tabs.
    func footer(@ViewBuilder _ buttons: () -> some View) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 10, content: buttons).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10) }
            .background(Color.page.ignoresSafeArea())
    }
}

/// The solid end of a page, with room for the tabs. A line marks its top while more of the page is under it.
private struct BottomBar: ViewModifier {
    @State private var hasMore = false
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height + $0.contentInsets.bottom - $0.contentOffset.y - $0.containerSize.height > 1 } action: { _, more in hasMore = more }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                TabSpace()
                    .frame(maxWidth: .infinity)
                    .background { Color.page.ignoresSafeArea(edges: .bottom) }
                    .overlay(alignment: .top) { Rectangle().fill(Color.edge).frame(height: 1 / scale).opacity(hasMore ? 1 : 0) }
            }
    }
}

/// Clear at its top, where the page scrolls in under it, and solid at the end of the screen.
private struct Veil: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .page.opacity(0), location: 0), .init(color: .page.opacity(0.9), location: 0.3), .init(color: .page, location: 0.5)], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
    }
}

/// A page of cards.
struct CardPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        // Full width, so that a page without rows is not a thin column that its empty message is squeezed into.
        ScrollView { VStack(spacing: 18) { content }.frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 20) }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.page.ignoresSafeArea())
    }
}

/// The host of an address in a tailnet, which this iPhone reaches only through Tailscale.
func tailnetHost(_ url: String?) -> String? {
    guard let parts = URLComponents(string: url ?? ""), let host = parts.host, host.hasSuffix(".ts.net") else { return nil }
    return host + (parts.port.map { ":\($0)" } ?? "")
}

/// Opens Tailscale, or its page in the App Store where it is not installed.
func openTailscale() {
    Task { if await !UIApplication.shared.open(URL(string: "tailscale://")!) { await UIApplication.shared.open(URL(string: "https://apps.apple.com/app/id1470499037")!) } }
}

/// The vault is, or is about to be, where only Tailscale leads.
struct TailscaleCard: View {
    let title: String
    let host: String

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(host).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            Button(action: openTailscale) { Text("Open Tailscale").font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 36).background(.fill.tertiary, in: .capsule) }
                .buttonStyle(.plain).fixedSize()
        }
        .padding(.leading, 16).padding(.trailing, 11).padding(.vertical, 11).outlined(18)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}

/// The search field above the tabs. While it is in use an X beside it ends that.
struct SearchField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    private var isInUse: Bool { isFocused || !text.isEmpty }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 12) {
                Icon(name: "search", side: 23)
                TextField("Search", text: $text, prompt: Text(isInUse ? "Search" : "")).focused($isFocused)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            }
            .padding(.horizontal, 16).frame(height: 48)
            .overlay { if !isInUse { Text("Search").foregroundStyle(.secondary).allowsHitTesting(false).accessibilityHidden(true) } }
            .contentShape(.capsule)
            .onTapGesture { isFocused = true }
            .glassEffect(.regular.interactive(), in: .capsule)
            if isInUse {
                Button {
                    text = ""
                    isFocused = false
                } label: { Icon(name: "x").frame(width: 48, height: 48).contentShape(.circle) }
                .buttonStyle(.plain).accessibilityLabel("End Search")
                .glassEffect(.regular.interactive(), in: .circle)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
        .animation(.snappy(duration: 0.25), value: isInUse)
    }
}
