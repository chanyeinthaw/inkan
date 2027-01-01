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
                            tile(.trash, "Trash", "trash")
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                } else { EntryList(entries: vault.entries.found(search)) }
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

/// What devices may read without asking.
struct UnattendedPage: View {
    @Environment(Vault.self) private var vault
    @State private var opened: Entry?

    private func entries(_ device: Device) -> [Entry] {
        vault.entries.found("").filter { if case .unattended(let ids) = $0.agents { ids.contains(device.id) } else { false } }
    }

    var body: some View {
        let devices = vault.devices.filter { !entries($0).isEmpty }
        CardPage {
            ForEach(devices) { device in
                Card(title: device.name) {
                    ForEach(entries(device)) { entry in
                        Button { opened = entry } label: { Line(label: entry.title) { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                    }
                }
            }
        }
        .overlay { if devices.isEmpty { Text("No Entries").foregroundStyle(.secondary) } }
        .onPage()
        .navigationTitle("Unattended")
        .sheet(item: $opened) { UnattendedSheet(entry: $0) }
    }
}

struct SettingsPage: View {
    @Environment(Vault.self) private var vault
    @State private var isChanging = false

    var body: some View {
        CardPage {
            Card {
                Line("Name", vault.status?.name ?? "")
                Line("Server", vault.status?.url.flatMap { URL(string: $0)?.host() } ?? "")
                Line("Last synced", !vault.isOffline ? "Now" : vault.status?.syncedAt.flatMap { $0.timeIntervalSince1970 > 0 ? $0.formatted(.relative(presentation: .named)) : nil } ?? "Never")
            }
            if vault.keys.isHere {
                Card { Button { isChanging = true } label: { Line(label: "Change Phrase") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain) }
            }
            Card {
                NavigationLink(value: Navigator.Page.backup) { Line(label: "Backup") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                NavigationLink(value: Navigator.Page.importing) { Line(label: "Import Passwords") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
            }
            Card {
                Line("Version", Bundle.main.object(forInfoDictionaryKey: "InkanVersion") as? String ?? "")
                if FileManager.default.fileExists(atPath: vault.core.log.path) {
                    ShareLink(item: vault.core.log) { Line(label: "Share Log") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                }
            }
        }
        .onPage()
        .navigationTitle("Settings")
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
