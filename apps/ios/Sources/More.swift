import SwiftUI

struct MorePlace: View {
    @Environment(Vault.self) private var vault
    @State private var search = ""

    var body: some View {
        Pages(place: .more) {
            Group {
                if search.isEmpty {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(spacing: 12), GridItem()], spacing: 12) {
                            tile(.devices, "Devices", "devices")
                            tile(.generator, "Generator", "generator")
                            tile(.unattended, "Unattended", "server")
                            tile(.activity(nil), "Activity", "schedules")
                            tile(.health, "Health", "tasks")
                            tile(.trash, "Trash", "trash")
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                } else {
                    let found = vault.entries.found(search)
                    EntryList(entries: found).overlay { if found.isEmpty { NothingFound(search: search) } }
                }
            }
            .background(Color.page.ignoresSafeArea())
            .dock { SearchField(text: $search) }
            .toolbar { ToolbarItem(placement: .primaryAction) { NavigationLink(value: Navigator.Page.settings) { IconLabel(name: "Settings", icon: "settings") }.tint(Color.primary) } }
        }
    }

    private func tile(_ page: Navigator.Page, _ name: String, _ icon: String) -> some View {
        NavigationLink(value: page) {
            VStack(alignment: .leading) {
                Text(name).fontWeight(.medium).frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                Icon(name: icon, style: .color, side: 30)
            }
            .padding(17).frame(height: 108).outlined(24).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Each entry appears once, even when several devices have access.
struct UnattendedPage: View {
    @Environment(Vault.self) private var vault
    @State private var opened: Entry?
    @State private var selected: String?
    @State private var search = ""

    var body: some View {
        let entries = vault.entries.filter { !$0.isTrashed && !$0.effectiveAccess.allowed.isEmpty }
        let allowed = Set(entries.flatMap { $0.effectiveAccess.allowed })
        let devices = vault.devices.computers.filter { $0.hasAccess(allowed) }
        let filter = devices.first { $0.id == selected }
        let results = entries.found(search).filter { filter?.hasAccess($0.effectiveAccess.allowed) ?? true }

        List(results) { entry in
            Button { opened = entry } label: {
                EntryRow(entry: entry, showsArrow: true) {
                    access(entry.effectiveAccess, devices)
                }
            }
            .buttonStyle(.plain)
            .cardRow(entry, of: results)
        }
        .cardList()
        .overlay { if results.isEmpty { EmptyPage(search.isEmpty ? "Nothing Unattended" : "No “\(search)”", search.isEmpty ? "server" : "search", search.isEmpty ? .color : .line) } }
        .refreshable { await vault.pull() }
        .scrollDismissesKeyboard(.immediately)
        .scrollEdgeEffectHidden(true, for: .top)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !devices.isEmpty {
                PillTabs(selection: $selected, options: [(nil, "All")] + devices.map { ($0.id, $0.name) })
                    .background { Color.page.ignoresSafeArea(edges: .top) }
            }
        }
        .onChange(of: filter?.id) { _, id in selected = id }
        .background(Color.page.ignoresSafeArea())
        .dock { SearchField(text: $search) }
        .navigationTitle("Unattended")
        .sheet(item: $opened) { UnattendedSheet(entry: $0) }
    }

    private func access(_ agents: Agents, _ devices: [Device]) -> some View {
        let names = agents.access(devices)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                ForEach(names, id: \.id) { device in
                    HStack(spacing: 4) {
                        if let icon = device.icon { Icon(name: icon, style: .color, side: 16) }
                        Text(device.name)
                    }
                }
            }.fixedSize()
            Text(names.map(\.name).joined(separator: ", ")).fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}

struct SettingsPage: View {
    @Environment(Vault.self) private var vault
    @State private var isChanging = false
    /// Computers that do not answer. A stolen one has to go before the phrase changes.
    @State private var away: [Device] = []
    @State private var isAsking = false
    @State private var action = Action()

    var body: some View {
        CardPage {
            Card {
                Line("Name", vault.status?.name ?? "")
                Line("Server", vault.status?.url.flatMap { URL(string: $0)?.host() } ?? "")
                Line("Last synced", !vault.isOffline ? "Now" : vault.status?.syncedAt.flatMap { $0.timeIntervalSince1970 > 0 ? $0.formatted(.relative(presentation: .named)) : nil } ?? "Never")
            }
            if vault.keys.isHere {
                Card {
                    Button { action.run { try await start() } } label: { Line(label: "Change Phrase") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                    if let waiting = vault.status?.waiting, !waiting.isEmpty { Line("Waiting for", waiting.formatted(.list(type: .and))) }
                }
            }
            Card {
                NavigationLink(value: Navigator.Page.backup) { Line(label: "Backup") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                NavigationLink(value: Navigator.Page.importing) { Line(label: "Import Passwords") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
            }
            Card {
                Line("Version", Bundle.main.object(forInfoDictionaryKey: "InkanVersion") as? String ?? "")
                if vault.status?.hasNewer == true { Line("Update Inkan", "") }
                if FileManager.default.fileExists(atPath: vault.core.log.path) {
                    ShareLink(item: vault.core.log) { Line(label: "Share Log") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                }
            }
        }
        .onPage()
        .navigationTitle("Settings")
        .acting(action)
        .alert("Cannot reach \(away.first?.name ?? ""). Is it still yours?", isPresented: $isAsking, presenting: away.first) { device in
            // Afterwards, because an alert that closes would take the next question with it.
            Button("Yes") { Task { next() } }
            Button("Remove", role: .destructive) {
                action.run {
                    try await vault.act("Remove \(device.name)") { $0.remove(device: device.id) } _: { try await $0.removeDevice(device.id, keys: $1) }
                    next()
                }
            }
        }
        .sheet(isPresented: $isChanging) {
            NavigationStack {
                PhrasePage { phrase in
                    try await vault.change("Change Phrase") { core, keys in try await vault.keys.keep(core.changePhrase(phrase, keys: keys)) }
                    isChanging = false
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { IconButton("Cancel", "x") { isChanging = false } } }
            }
            .interactiveDismissDisabled()
        }
    }

    private func start() async throws {
        let ids = try await vault.core.away()
        away = vault.devices.filter { ids.contains($0.id) }
        ask()
    }

    private func next() {
        away.removeFirst()
        ask()
    }

    private func ask() { if away.isEmpty { isChanging = true } else { isAsking = true } }
}
