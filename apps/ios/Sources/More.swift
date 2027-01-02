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
        let devices = vault.devices.filter { allowed.contains($0.id) }
        let filter = devices.first { $0.id == selected }
        let results = entries.found(search).filter { filter == nil || $0.effectiveAccess.allowed.contains(filter!.id) }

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
    @State private var isLeaving = false
    @State private var action = Action()

    /// What is lost when this iPhone forgets the vault.
    private var loss: String {
        if !vault.devices.contains(where: { $0.isApprover && !$0.isThis }) { return "No other device can open this vault. Without a backup and your recovery phrase, everything in it is gone." }
        let stays = "Your entries stay on your other devices. Remove this iPhone there too."
        return vault.unsent == 0 ? stays : "\(vault.unsent == 1 ? "1 entry is" : "\(vault.unsent) entries are") only on this iPhone and will be gone. \(stays)"
    }

    var body: some View {
        CardPage {
            Card {
                Line("Name", vault.status?.name ?? "")
            }
            if vault.keys.isHere {
                Card {
                    Button { isChanging = true } label: { Line(label: "Change Phrase") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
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
            Card { Button { isLeaving = true } label: { Line(label: "Leave Vault") {}.foregroundStyle(Color.seal) }.buttonStyle(.plain) }
        }
        .onPage()
        .navigationTitle("Settings")
        .acting(action)
        .alert("Leave this vault?", isPresented: $isLeaving) {
            Button("Cancel", role: .cancel) {}
            Button("Leave", role: .destructive) {
                action.run {
                    if vault.keys.isHere { _ = try await vault.keys.open("Leave this vault") }
                    try await vault.startAgain()
                }
            }
        } message: { Text(loss) }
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
}
