import SwiftUI

struct VaultPlace: View {
    fileprivate enum Filter: Hashable {
        case all, kind(EntryKind), collections

        var name: String {
            switch self {
            case .all: "All"
            case .kind(let kind): kind.plural
            case .collections: "Collections"
            }
        }
        var icon: String {
            switch self {
            case .all: "vault"
            case .kind(let kind): kind.icon
            case .collections: "files"
            }
        }
    }

    @Environment(Vault.self) private var vault
    @State private var filter = Filter.all
    @State private var search = ""
    @State private var new: EntryKind?
    @State private var isCollecting = false
    @State private var isChoosing = false
    /// Whether entries are under the bar, which then has a line below it.
    @State private var isScrolled = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        Pages(place: .vault) {
            Group {
                if filter == .collections {
                    let names = vault.entries.collectionNames.filter { search.isEmpty || $0.localizedStandardContains(search) }
                    CollectionList(names: names).overlay { if names.isEmpty { empty } }
                } else {
                    let entries = vault.entries.found(search).filter(fits)
                    EntryList(entries: entries).overlay { if entries.isEmpty { empty } }
                }
            }
                .refreshable { await vault.pull() }
                // What is on top is solid, with a line under it.
                .scrollEdgeEffectHidden(true, for: .top)
                .scrollDismissesKeyboard(.immediately)
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { _, isUnder in isScrolled = isUnder }
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        if let progress = vault.progress {
                            VStack(spacing: 8) {
                                HStack { Text("Updating"); Spacer(); Text(progress.text).monospacedDigit() }.font(.footnote).foregroundStyle(.secondary)
                                ProgressBar(share: progress.share, height: 3)
                            }
                            .padding(.horizontal, 18).padding(.vertical, 8)
                        }
                        if vault.isOffline, vault.progress == nil {
                            Button { Task { await vault.pull() } } label: {
                                HStack(spacing: 8) {
                                    Circle().fill(.orange).frame(width: 7, height: 7)
                                    Text("Server unreachable")
                                    Spacer()
                                    if vault.unsent > 0 { Text("\(vault.unsent) to send").monospacedDigit() }
                                }
                                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 8).contentShape(.rect)
                            }
                            .buttonStyle(.plain).accessibilityHint("Tries again")
                        }
                        if let host = tailnetHost(vault.status?.moving) { TailscaleCard(title: "New Address", host: host) } else if vault.isOffline, let host = tailnetHost(vault.status?.url) { TailscaleCard(title: "Needs Tailscale", host: host) }
                    }
                        .background { Color.page.ignoresSafeArea(edges: .top) }
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.edge).frame(height: 1 / scale).opacity(isScrolled ? 1 : 0) }
                }
                .background(Color.page.ignoresSafeArea())
                .dock {
                    if search.isEmpty { WaitingCard() }
                    SearchField(text: $search)
                }
                .navigationTitle(filter.name)
                .toolbar {
                    ToolbarItem(placement: .principal) { title }
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            ForEach(EntryKind.allCases, id: \.self) { kind in Button(kind.name, image: ImageResource(name: "line-\(kind.icon)", bundle: .main)) { new = kind } }
                            if vault.keys.isHere { Section { Button("Collection", image: ImageResource(name: "line-files", bundle: .main)) { isCollecting = true } } }
                        } label: { IconLabel(name: "New", icon: "plus") }
                    }
                }
                .sheet(item: $new) { EntryForm(kind: $0) }
                .sheet(isPresented: $isCollecting) { SecretPicker(.newCollection) }
        }
    }

    /// What shows, and a menu of everything there is.
    private var title: some View {
        Button { isChoosing = true } label: {
            HStack(spacing: 5) {
                Text(filter.name).font(.headline)
                Icon(name: "chev", side: 15).foregroundStyle(.secondary).rotationEffect(.degrees(90))
            }
            .padding(.horizontal, 12).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isChoosing) {
            FilterMenu(filter: $filter).presentationCompactAdaptation(.popover)
        }
    }

    @ViewBuilder private var empty: some View {
        // The entries may still be on their way.
        if vault.progress != nil {} else if filter == .collections {
            if !search.isEmpty { EmptyPage("No “\(search)”", "search") } else {
                EmptyPage(title: "No Collections", icon: "files", style: .color) { if vault.keys.isHere { WideButton("New Collection", icon: "plus", fits: true) { isCollecting = true } } }
            }
        } else if !search.isEmpty { NothingFound(search: search) } else if case .kind(let kind) = filter {
            EmptyPage(title: "No \(kind.plural)", icon: kind.icon, style: kind == .secret || kind == .key ? .color : .line) { WideButton("New \(kind.name)", icon: "plus", fits: true) { new = kind } }
        } else {
            EmptyPage(title: "Empty Vault", icon: "secrets", style: .color) {
                Card {
                    Button { new = .login } label: { Line(label: "New Login", icon: "browser", style: .color) { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                    Button { new = .secret } label: { Line(label: "New Secret", icon: "secrets", style: .color) { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                    NavigationLink(value: Navigator.Page.importing) { Line(label: "Import Passwords", icon: "backups", style: .color) { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
        }
    }

    private func fits(_ entry: Entry) -> Bool {
        guard case .kind(let kind) = filter else { return true }
        return entry.kind == kind
    }
}

extension EntryKind: Identifiable { var id: Self { self } }

/// The kinds of entries with how many there are, and the collections.
private struct FilterMenu: View {
    @Binding var filter: VaultPlace.Filter
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close

    var body: some View {
        let entries = vault.entries.filter { !$0.isTrashed }
        VStack(spacing: 0) {
            row(.all, entries.count)
            Divider().padding(.vertical, 5)
            ForEach(EntryKind.allCases) { kind in row(.kind(kind), entries.count { $0.kind == kind }) }
            Divider().padding(.vertical, 5)
            row(.collections, vault.entries.collectionNames.count)
        }
        .padding(.vertical, 8).frame(width: 250)
    }

    private func row(_ to: VaultPlace.Filter, _ count: Int) -> some View {
        Button {
            filter = to
            close()
        } label: {
            HStack(spacing: 11) {
                Icon(name: "check", side: 17).opacity(filter == to ? 1 : 0)
                Icon(name: to.icon, side: 21)
                Text(to.name)
                Spacer()
                Text(count, format: .number).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(filter == to ? .isSelected : [])
    }
}

/// Entries, with what people do most behind a swipe, and everything behind a long press.
struct EntryList: View {
    private struct Editing: Identifiable { let entry: Entry, values: [String: String]; var id: String { entry.id } }

    let entries: [Entry]
    @Environment(Vault.self) private var vault
    @Environment(\.openURL) private var openURL
    @State private var editing: Editing?
    @State private var copies = 0
    @State private var action = Action()

    var body: some View {
        List(entries) { entry in
            NavigationLink(value: Navigator.Page.entry(entry.id)) { EntryRow(entry: entry, showsArrow: true) }
                .buttonStyle(.plain)
                .navigationLinkIndicatorVisibility(.hidden)
                .cardRow(entry, of: entries)
                .swipeActions(edge: .leading) {
                    if vault.keys.isHere, let main = entry.main { button("Copy", "copy") { copy(entry, main) }.tint(Color.swipe).accessibilityLabel("Copy \(fieldName(main))") }
                    if let page = entry.page { button("Open", "globe") { openURL(page) }.tint(.gray).accessibilityLabel("Open Website") }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if vault.keys.isHere {
                        button("Trash", "trash", role: .destructive) { trash(entry) }.tint(.red).accessibilityLabel("Move to Trash")
                        button("Edit", "note") { edit(entry) }.tint(.gray)
                    }
                }
                .contextMenu { menu(entry) }
        }
        .cardList()
        .sheet(item: $editing) { EntryForm(entry: $0.entry, values: $0.values) }
        .sensoryFeedback(.success, trigger: copies)
        .acting(action)
    }

    @ViewBuilder private func menu(_ entry: Entry) -> some View {
        Section {
            if vault.keys.isHere { ForEach(entry.copied, id: \.self) { field in button("Copy \(fieldName(field))", "copy") { copy(entry, field) } } }
            if !entry.username.isEmpty { button("Copy Username", "copy") { copyText(entry.username); copies += 1 } }
            if !entry.key.isEmpty { button("Copy Key", "copy") { copyText(entry.key); copies += 1 } }
            if let page = entry.page { button("Open Website", "globe") { openURL(page) } }
        }
        if vault.keys.isHere {
            Section { button("Edit", "note") { edit(entry) } }
            Section { button("Move to Trash", "trash", role: .destructive) { trash(entry) } }
        }
    }

    private func button(_ name: String, _ icon: String, role: ButtonRole? = nil, _ work: @escaping () -> Void) -> some View {
        Button(name, image: ImageResource(name: "line-\(icon)", bundle: .main), role: role, action: work)
    }

    /// Copies an encrypted field, after Face ID. Of a one-time code it copies the code of now.
    private func copy(_ entry: Entry, _ field: String) {
        action.run {
            let value = try await vault.read(entry.id, [field], reason: "Copy \(fieldName(field))")[field] ?? ""
            copyText(field == "otp" ? try await vault.core.code(value).code : value)
            copies += 1
        }
    }

    private func edit(_ entry: Entry) {
        action.run {
            let names = entry.secrets
            editing = Editing(entry: entry, values: names.isEmpty ? [:] : try await vault.read(entry.id, names, reason: "Edit \(entry.title)"))
        }
    }

    private func trash(_ entry: Entry) { vault.act { $0.entry(entry.id) { $0.isTrashed = true } } _: { try await $0.trash(entry.id) } }
}

extension Entry {
    /// What people copy of it, the most wanted first.
    var copied: [String] {
        let names = secrets
        return ["password", "value", KeyNote.field, "number", "otp", "passphrase", "cvv"].filter(names.contains) + names.filter { $0.hasPrefix("part:") }.sorted()
    }
    var main: String? { copied.first ?? (fields.contains { $0.name == "note" && $0.isSealed } ? "note" : nil) }

    /// Its first website, as an address to open.
    var page: URL? {
        guard let url = urls.first?.replacing(/^(host|exact|never):/, with: "") else { return nil }
        return URL(string: url.contains("://") ? url : "https://\(url)").flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil }
    }
}

/// Words to choose from over a page. A dot marks one that wants to be seen.
struct PillTabs<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(id: Value, name: String)]
    var dotted: Value?

    var body: some View {
        // A strip that scrolls stays empty when its tab of the app opens for the first time, so only a long one does.
        ViewThatFits(in: .horizontal) {
            words
            ScrollView(.horizontal) { words }
                .scrollIndicators(.hidden)
                // It lies under the bar without scrolling there, and would stay blurred.
                .scrollEdgeEffectHidden(true, for: .all)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 6)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var words: some View { HStack(spacing: 0) { ForEach(options, id: \.id) { tab($0.id, $0.name) } }.padding(.horizontal, 10) }

    private func tab(_ value: Value, _ label: String) -> some View {
        Button { withAnimation(.snappy(duration: 0.2)) { selection = value } } label: {
            HStack(spacing: 6) {
                Text(label).font(.subheadline.weight(.medium)).monospacedDigit()
                if value == dotted, value != selection { Circle().fill(Color.seal).frame(width: 7, height: 7) }
            }
            .foregroundStyle(selection == value ? Color.page : .secondary)
            .padding(.horizontal, 13).frame(minHeight: 34)
            .background(selection == value ? Color.primary : .clear, in: .capsule)
            .frame(minHeight: 44)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}

/// The first request that waits for the owner.
private struct WaitingCard: View {
    @Environment(Vault.self) private var vault

    var body: some View {
        if let request = vault.requests.waiting.first {
            Button { vault.asked = .request(request) } label: {
                RequestRow(title: request.title, note: "\(request.device) · \(request.at.formatted(.relative(presentation: .named)))") { Seal(side: 38) }.outlined(22)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16).padding(.bottom, 10)
            .transition(.opacity)
        }
    }
}

struct TrashPage: View {
    @Environment(Vault.self) private var vault
    @State private var editMode = EditMode.inactive
    @State private var selection = Set<String>()
    /// What is about to be erased for good, until the owner says yes.
    @State private var erasing: [Entry] = []
    @State private var action = Action()

    private var entries: [Entry] { vault.entries.filter(\.isTrashed).sorted { $0.changedAt > $1.changedAt } }
    private var isSelecting: Bool { editMode.isEditing }

    var body: some View {
        List(selection: $selection) {
            ForEach(entries) { entry in
                NavigationLink(value: Navigator.Page.entry(entry.id)) { EntryRow(entry: entry) }
                    .buttonStyle(.plain)
                    // Without the list's own arrow, a row is the same as in the vault.
                    .navigationLinkIndicatorVisibility(.hidden)
                    .cardRow(entry, of: entries)
                    .swipeActions(edge: .leading) { Button("Restore", systemImage: "arrow.uturn.backward") { restore([entry]) }.tint(.green) }
                    .swipeActions(edge: .trailing) { Button("Erase", systemImage: "trash", role: .destructive) { erasing = [entry] } }
            }
        }
        .cardList()
        .environment(\.editMode, $editMode)
        .overlay { if entries.isEmpty { EmptyPage("Trash Is Empty", "trash", .color) } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting {
                HStack(spacing: 10) {
                    WideButton("Erase", look: .quiet) { erasing = chosen }
                    WideButton("Restore") { restore(chosen) }
                }
                .disabled(chosen.isEmpty)
                .padding(.horizontal, 16).padding(.vertical, 8).background(Color.page)
            }
        }
        .onPage()
        .acting(action)
        .navigationTitle("Trash")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if isSelecting { IconButton("Done", "check") { finish() } } else { Menu {
                    Button("Select", systemImage: "checkmark.circle") { withAnimation { editMode = .active } }
                    Button("Restore All", systemImage: "arrow.uturn.backward") { restore(entries) }
                    Button("Erase All", systemImage: "trash", role: .destructive) { erasing = entries }
                } label: { IconLabel(name: "Actions", icon: "dots") }
                .disabled(entries.isEmpty) }
            }
        }
        // An alert, because a dialog would point at a menu that has closed.
        .alert(erasing.count == 1 ? "Erase \(erasing[0].title) and its history?" : "Erase \(erasing.count) entries and their history?", isPresented: .init { !erasing.isEmpty } set: { if !$0 { erasing = [] } }) {
            Button("Cancel", role: .cancel) {}
            Button("Erase", role: .destructive) { erase(erasing) }
        }
    }

    private var chosen: [Entry] { entries.filter { selection.contains($0.id) } }

    private func finish() {
        selection = []
        withAnimation { editMode = .inactive }
    }

    private func restore(_ entries: [Entry]) {
        let ids = entries.map(\.id)
        vault.act { shown in for id in ids { shown.entry(id) { $0.isTrashed = false } } } _: { core in for id in ids { try await core.untrash(id) } }
        finish()
    }

    private func erase(_ entries: [Entry]) {
        let ids = Set(entries.map(\.id))
        vault.act { $0.entries.removeAll { ids.contains($0.id) } } _: { core in for id in ids { try await core.erase(id) } }
        finish()
    }
}
