import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// What a field is called.
func fieldName(_ name: String) -> String {
    switch name {
    case "otp": "Code"
    case "cvv": "CVV"
    case _ where name.hasPrefix(Passkey.prefix): "Passkey"
    case "urls": "Website"
    case "title": "Name"
    case KeyNote.field: "Key File"
    case "trashed": "Trash"
    case _ where name.hasPrefix("file:"): "File"
    case _ where name.hasPrefix("part:") || name.hasPrefix("x:"): String(name.drop { $0 != ":" }.dropFirst())
    case _ where name.hasPrefix("format:"): "\(fieldName(String(name.dropFirst(7)))) Format"
    default: name.capitalized
    }
}

struct EntryPage: View {
    private enum Sheet: Identifiable {
        case edit([String: String]), devices, session
        var id: Int {
            switch self {
            case .edit: 0
            case .devices: 1
            case .session: 2
            }
        }
    }

    let id: String
    @Environment(Vault.self) private var vault
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL
    @State private var action = Action()
    @State private var sheet: Sheet?
    @State private var isImporting = false
    @State private var isErasing = false
    /// A passkey that is about to go, until the owner says yes.
    @State private var leaving: Passkey?
    @State private var file: URL?

    private static let sealed = ["holder", "number", "expiry", "cvv", "password", "otp", KeyNote.field, "passphrase", "value", "note"]

    var body: some View {
        Group { if let entry = vault.entry(id) { page(entry) } else { Color.clear } }
            .onPage()
            .onChange(of: vault.entry(id) == nil) { _, isGone in if isGone { navigator.back() } }
    }

    private func page(_ entry: Entry) -> some View {
        CardPage {
            VStack(spacing: 6) {
                EntryTile(entry: entry, side: 72).padding(.bottom, 6)
                Text(entry.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                if let about = entry.siteHost ?? entry.keyNote?.about ?? (entry.key.isEmpty ? nil : entry.key) { Text(about).font(.subheadline).foregroundStyle(.secondary) }
            }
            quick(entry)
            if !entry.conflicts.isEmpty {
                Card { ForEach(entry.conflicts, id: \.self) { field in link(entry, "Conflict", fieldName(field), dot: true) } }
            }
            Card {
                if !entry.key.isEmpty { open(entry.kind == .key ? "Path" : "Key", entry.key) }
                if !entry.username.isEmpty { open("Username", entry.username) }
                if let brand = entry.fields.first(where: { $0.name == "brand" })?.open, !brand.isEmpty { open("Brand", brand) }
                ForEach(sealed(entry), id: \.self) { field in
                    SealedLine(entry: entry, field: field)
                    if !entry.format(field).isEmpty { Stacked(label: "Format", value: entry.format(field)) {} }
                }
            }
            if let note = entry.keyNote, note.fingerprint != nil || note.public != nil {
                Card {
                    if let until = note.until { Stacked(label: "Until", value: until.formatted(date: .long, time: .omitted)) {} }
                    if let text = note.public { Stacked(label: "Public Key", value: text, lines: 2) { CopyButton(label: "Public Key") { text } } }
                    if let text = note.fingerprint { Stacked(label: "Fingerprint", value: text, lines: 2) { CopyButton(label: "Fingerprint") { text } } }
                }
            }
            if !entry.passkeys.isEmpty {
                Card {
                    ForEach(entry.passkeys) { passkey in
                        Stacked(label: "Passkey", value: [passkey.user, passkey.rp].filter { !$0.isEmpty }.joined(separator: " · ")) { Icon(name: "face", side: 19).foregroundStyle(.secondary).frame(width: 32) }
                            .contextMenu { if vault.keys.isHere { Button("Remove", role: .destructive) { leaving = passkey } } }
                    }
                }
            }
            // Fields of one's own that have nothing to hide.
            let own = entry.fields.filter { $0.name.hasPrefix("x:") && !$0.isSealed && ($0.open ?? "").contains(":") }
            if !own.isEmpty {
                Card {
                    ForEach(own, id: \.name) { field in
                        let open = field.open ?? ""
                        let value = String(open.drop { $0 != ":" }.dropFirst())
                        Stacked(label: fieldName(field.name), value: open.hasPrefix("boolean:") ? (value == "true" ? "Yes" : "No") : "Linked to \(value.capitalized)") {}
                    }
                }
            }
            if !entry.urls.isEmpty || !entry.files.isEmpty || !entry.tags.isEmpty {
                Card {
                    ForEach(entry.urls, id: \.self) { url in
                        if let page = URL(string: url.contains("://") ? url : "https://\(url)") { Link(destination: page) { Stacked(label: "Website", value: url) { Icon(name: "globe", side: 19).foregroundStyle(.secondary).frame(width: 32) } }.buttonStyle(.plain) } else { Stacked(label: "Website", value: url) {} }
                    }
                    if !entry.tags.isEmpty { Stacked(label: "Tags", value: entry.tags.joined(separator: ", ")) {} }
                    ForEach(entry.files) { fileRow(entry, $0) }
                }
            }
            Card {
                AgentsLine(entry: entry, action: action) { sheet = .devices }
                if entry.hasSecret, !vault.entries.collectionNames.isEmpty { CollectionsLine(entry: entry, action: action) }
                if !entry.secrets.isEmpty || !entry.passkeys.isEmpty {
                    NavigationLink(value: Navigator.Page.activity(entry.id)) { Line(label: "Activity", icon: "devices") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
                }
                link(entry, "History", entry.versions.formatted(), icon: "schedules")
            }
            if let device = entry.addedBy { Text("Added by \(device)").font(.footnote).foregroundStyle(.secondary) }
        }
        .acting(action)
        .navigationTitle(entry.title)
        // The page has it in large.
        .toolbar(removing: .title)
        .toolbar { if vault.keys.isHere { ToolbarItem(placement: .primaryAction) { Menu { menu(entry) } label: { IconLabel(name: "Actions", icon: "dots") } } } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit(let values): EntryForm(entry: entry, values: values)
            case .devices: UnattendedSheet(entry: entry)
            case .session: SecretPicker(.newSession(name: "", members: [entry.id]))
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.item]) { picked in
            action.run {
                let url = try picked.get()
                try await vault.change { try await $0.addFile(entry.id, picked: url) }
            }
        }
        .quickLookPreview($file)
        .onChange(of: file) { old, _ in if let old { try? FileManager.default.removeItem(at: old) } }
        .alert("Remove this passkey? You cannot sign in with it anymore.", isPresented: .init { leaving != nil } set: { if !$0 { leaving = nil } }, presenting: leaving) { passkey in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { vault.act { $0.entry(entry.id) { $0.fields.removeAll { $0.name == passkey.field } } } _: { try await $0.save(id: entry.id, fields: [Value(name: passkey.field, value: "")]) } }
        }
        // An alert: a dialog would point at the menu, which has closed by then.
        .alert("Erase \(entry.title) and its history?", isPresented: $isErasing) {
            Button("Cancel", role: .cancel) {}
            Button("Erase", role: .destructive) { vault.act { $0.entries.removeAll { $0.id == entry.id } } _: { try await $0.erase(entry.id) } }
        }
    }

    /// The known fields in their order, then any other.
    private func sealed(_ entry: Entry) -> [String] {
        let names = entry.secrets
        return Self.sealed.filter(names.contains) + names.filter { !Self.sealed.contains($0) }.sorted()
    }

    private func open(_ label: String, _ value: String) -> some View {
        Stacked(label: label, value: value) { CopyButton(label: label) { value } }
    }

    /// What people do most with it, in reach at once.
    private func quick(_ entry: Entry) -> some View {
        HStack(spacing: 10) {
            if vault.keys.isHere, !entry.isTrashed {
                ForEach(entry.copied.filter { !$0.hasPrefix("part:") }.prefix(2), id: \.self) { field in
                    QuickButton(label: fieldName(field), icon: "copy") {
                        let value = try await vault.read(entry.id, [field], reason: "Copy \(fieldName(field))")[field] ?? ""
                        copyText(field == "otp" ? try await vault.core.code(value).code : value)
                        return true
                    }
                }
            }
            if let text = entry.keyNote?.public { QuickButton(label: "Public Key", icon: "copy") { copyText(text); return true } } else if !entry.key.isEmpty { QuickButton(label: entry.kind == .key ? "Path" : "Key", icon: "copy") { copyText(entry.key); return true } } else if !entry.username.isEmpty, !entry.copied.contains("otp") {
                QuickButton(label: "Username", icon: "copy") { copyText(entry.username); return true }
            }
            if let page = entry.page { QuickButton(label: "Open", icon: "globe") { openURL(page); return false } }
            if entry.kind == .secret, vault.keys.isHere, !entry.isTrashed { QuickButton(label: "Session", icon: "stamp") { sheet = .session; return false } }
        }
    }

    private func link(_ entry: Entry, _ label: String, _ value: String, icon: String? = nil, dot: Bool = false) -> some View {
        NavigationLink(value: Navigator.Page.history(entry.id)) {
            Line(label: label, icon: icon) {
                if dot { Circle().fill(Color.seal).frame(width: 9, height: 9) }
                Text(value)
                Icon(name: "chev", side: 17)
            }
        }
        .buttonStyle(.plain)
    }

    private func fileRow(_ entry: Entry, _ item: Entry.File) -> some View {
        Button {
            action.run { file = try await vault.core.openFile(entry.id, item.id, keys: vault.keys.open("Open \(item.name)")) }
        } label: { Line(item.name, item.size.formatted(.byteCount(style: .file)), icon: "clip") }
        .buttonStyle(.plain)
        .contextMenu { if vault.keys.isHere { Button("Remove", role: .destructive) { vault.act { $0.entry(entry.id) { $0.files.removeAll { $0.id == item.id } } } _: { try await $0.removeFile(entry.id, item.id) } } } }
    }

    @ViewBuilder private func menu(_ entry: Entry) -> some View {
        if entry.isTrashed {
            Button("Restore", image: ImageResource(name: "line-restore", bundle: .main)) { vault.act { $0.entry(entry.id) { $0.isTrashed = false } } _: { try await $0.untrash(entry.id) } }
            Button("Erase", image: ImageResource(name: "line-trash", bundle: .main), role: .destructive) { isErasing = true }
        } else {
            Button("Edit", image: ImageResource(name: "line-pencil", bundle: .main)) {
                action.run {
                    let names = sealed(entry)
                    sheet = .edit(names.isEmpty ? [:] : try await vault.read(entry.id, names, reason: "Edit \(entry.title)"))
                }
            }
            Button("Add File", image: ImageResource(name: "line-clip", bundle: .main)) { isImporting = true }
            Button("Move to Trash", image: ImageResource(name: "line-trash", bundle: .main), role: .destructive) { vault.act { $0.entry(entry.id) { $0.isTrashed = true } } _: { try await $0.trash(entry.id) } }
        }
    }
}

extension Core {
    /// Adds a file from the file picker.
    func addFile(_ id: String, picked url: URL) async throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        try await addFile(id, at: url, name: url.lastPathComponent)
    }
}

/// A field: its name over its value, which has the whole width and wraps, and what to do with it beside them.
struct Stacked<End: View>: View {
    let label: String
    let value: String
    var isMono = false
    /// How many it may take. The middle of a longer value is left out.
    var lines: Int?
    @ViewBuilder let end: End

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.footnote).foregroundStyle(.secondary)
                Text(value).font(isMono ? .callout.monospaced() : .body).multilineTextAlignment(.leading).lineLimit(lines).truncationMode(.middle).textSelection(.enabled)
            }
            Spacer(minLength: 8)
            end
        }
        .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 60)
        .contentShape(.rect)
    }
}

/// A large button over an entry's fields. Its work says whether it copied, which shows as a check for a moment.
private struct QuickButton: View {
    let label: String
    let icon: String
    let work: () async throws -> Bool
    @State private var action = Action()
    @State private var copies = 0
    @State private var isDone = false

    var body: some View {
        Button { action.run { if try await work() { (isDone, copies) = (true, copies + 1) } } } label: {
            VStack(spacing: 5) {
                Icon(name: isDone ? "check" : icon, side: 23)
                Text(label).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).frame(height: 66)
            .background(Color.fill, in: .rect(cornerRadius: 18)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .acting(action)
        .sensoryFeedback(.success, trigger: copies)
        .task(id: copies) {
            guard copies > 0 else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { isDone = false }
        }
    }
}

/// Shows a check for a moment after it copied.
struct CopyButton: View {
    let label: String
    let value: () async throws -> String
    @State private var action = Action()
    @State private var copies = 0
    @State private var isDone = false

    var body: some View {
        RowButton("Copy \(label)", isDone ? "check" : "copy") {
            action.run {
                copyText(try await value())
                (isDone, copies) = (true, copies + 1)
            }
        }
        .acting(action)
        .sensoryFeedback(.success, trigger: copies)
        .task(id: copies) {
            guard copies > 0 else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { isDone = false }
        }
    }
}

/// A sealed field, which Face ID shows for 30 seconds or copies.
struct SealedLine: View {
    let entry: Entry
    let field: String
    @Environment(Vault.self) private var vault
    @State private var action = Action()
    @State private var value: String?

    private var label: String { fieldName(field) }
    /// What anyone may see of the value, such as a card's last digits. Of a field of one's own that is only its kind.
    private var hint: String? { field.hasPrefix("x:") || field == KeyNote.field ? nil : entry.fields.first { $0.name == field }?.open }

    var body: some View {
        Group {
            if field == "otp", let value {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(label).font(.footnote).foregroundStyle(.secondary)
                        HStack { CodeText(address: value) }
                    }
                    Spacer(minLength: 8)
                    if vault.keys.isHere { controls }
                }
                .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 60)
            } else {
                Stacked(label: label, value: value ?? hint ?? "••••••••••", isMono: value != nil) { if vault.keys.isHere { controls } }
            }
        }
        .acting(action)
        .hiding($value)
        .onChange(of: entry.changedAt) { value = nil }
    }

    /// Only a device that can approve can read.
    @ViewBuilder private var controls: some View {
        RowButton(value == nil ? "Show \(label)" : "Hide \(label)", "eye") {
            guard value == nil else { return value = nil }
            action.run { value = try await read("Show \(label)") }
        }
        CopyButton(label: label) {
            let text = if let value { value } else { try await read("Copy \(label)") }
            return field == "otp" ? try await vault.core.code(text).code : text
        }
    }

    private func read(_ reason: String) async throws -> String { try await vault.read(entry.id, [field], reason: reason)[field] ?? "" }
}

extension View {
    /// Takes a shown value back after 30 seconds, or when the app or the page leaves the screen.
    func hiding(_ value: Binding<String?>) -> some View {
        task(id: value.wrappedValue) {
            guard value.wrappedValue != nil else { return }
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { value.wrappedValue = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in if !Keys.isAsking { value.wrappedValue = nil } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in value.wrappedValue = nil }
        .onDisappear { value.wrappedValue = nil }
    }
}

/// A one-time code and its seconds.
private struct CodeText: View {
    let address: String
    @Environment(Vault.self) private var vault
    @State private var code: Code?
    @State private var problem = ""

    var body: some View {
        Group {
            if let code {
                Text(code.text).font(.body.monospaced()).foregroundStyle(.primary)
                Text(code.secondsLeft, format: .number).font(.footnote.monospacedDigit()).frame(minWidth: 20, alignment: .trailing)
            } else { Text(problem) }
        }
        .task {
            while !Task.isCancelled {
                do { code = try await vault.core.code(address) } catch { problem = error.localizedDescription }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

// MARK: Agents

extension Device {
    func hasAccess(_ ids: Set<String>) -> Bool {
        ids.contains(id) || (twin.map(ids.contains) ?? false)
    }

    func accessName(_ ids: Set<String>) -> String {
        guard let twin, ids.contains(id) != ids.contains(twin) else { return name }
        return name + (ids.contains(id) ? " · App" : " · Server")
    }
}

extension Entry {
    var effectiveAccess: Agents {
        let ids = agents.allowed.union((collections ?? []).flatMap(\.devices))
        return ids.isEmpty ? .ask : .unattended(Array(ids))
    }
}

extension Agents {
    var allowed: Set<String> {
        if case .unattended(let ids) = self { return Set(ids) }
        return []
    }

    func access(_ computers: [Device]) -> [(id: String?, name: String, icon: String?)] {
        let ids = allowed
        var names: [(String?, String, String?)] = computers.filter { $0.hasAccess(ids) }.map { ($0.id, $0.accessName(ids), $0.kind.icon) }
        if ids.contains(where: { id in !computers.contains { $0.id == id || $0.twin == id } }) { names.append((nil, "Removed", nil)) }
        return names
    }

    /// Device names for the ids that it holds.
    func text(_ devices: [Device]) -> String {
        switch self {
        case .ask: "Ask"
        case .unattended: access(devices.computers).map(\.name).joined(separator: ", ")
        }
    }
}

private struct AgentsLine: View {
    let entry: Entry
    let action: Action
    let chooseDevices: () -> Void
    @Environment(Vault.self) private var vault

    var body: some View {
        if vault.keys.isHere {
            Menu {
                Button(entry.collections?.contains { !$0.devices.isEmpty } == true ? "Clear direct access" : "Ask every time") {
                    action.run { try await vault.act("Change Agents") { $0.entry(entry.id) { $0.agents = .ask } } _: { try await $0.setAgents(entry.id, .ask, keys: $1) } }
                }
                Button("Unattended…", action: chooseDevices)
            } label: { line(icon: true) }
            .buttonStyle(.plain)
        } else { line(icon: false) }
    }

    private func line(icon: Bool) -> some View {
        Line(label: "Agents", icon: "stamp") {
            Text(entry.effectiveAccess.text(vault.devices))
            if icon { Icon(name: "sort", side: 17) }
        }
    }
}

/// The collections that an entry is in, and a menu to change that.
private struct CollectionsLine: View {
    let entry: Entry
    let action: Action
    @Environment(Vault.self) private var vault

    var body: some View {
        let names = (entry.collections ?? []).map(\.name).sorted()
        Menu {
            ForEach(vault.entries.collectionNames, id: \.self) { name in
                Button { flip(name) } label: { if names.contains(name) { Label(name, systemImage: "checkmark") } else { Text(name) } }
            }
        } label: {
            Line(label: "Collections", icon: "files") {
                Text(names.isEmpty ? "None" : names.joined(separator: ", "))
                if vault.keys.isHere { Icon(name: "sort", side: 17) }
            }
        }
        .buttonStyle(.plain).disabled(!vault.keys.isHere)
    }

    private func flip(_ name: String) {
        let members = vault.entries.members(of: name).map(\.id), devices = vault.entries.devices(of: name)
        let isIn = members.contains(entry.id)
        action.run {
            try await vault.setCollection(name, members: isIn ? members.filter { $0 != entry.id } : members + [entry.id], devices: devices,
                                          reason: isIn ? "Take \(entry.title) out of \(name)" : "Add \(entry.title) to \(name)")
        }
    }
}

/// Which devices may read an entry without asking.
struct UnattendedSheet: View {
    let entry: Entry
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var chosen: Set<String>
    @State private var expanded: Set<String> = []
    @State private var action = Action()

    init(entry: Entry) {
        self.entry = entry
        _chosen = State(initialValue: entry.agents.allowed)
    }

    var body: some View {
        FittedSheet {
            HStack {
                IconButton("Close", "x") { close() }.buttonStyle(.bordered).buttonBorderShape(.circle)
                Spacer()
                Text("Unattended").font(.headline)
                Spacer()
                IconButton("Save", "check", action: save).buttonStyle(.borderedProminent).buttonBorderShape(.circle)
            }
            EntryRow(entry: entry)
            ForEach(entry.collections ?? [], id: \.name) { group in
                if !group.devices.isEmpty {
                    Line("Via \(group.name)", Agents.unattended(group.devices).text(vault.devices))
                }
            }
            Card {
                ForEach(vault.devices.computers.filter { !$0.isThis }) { device in
                    if let twin = device.twin {
                        computer(device, twin)
                        if expanded.contains(device.id) {
                            choice(device.id, "Mac app")
                            choice(twin, "Server")
                        }
                    } else {
                        choice(device.id, device.name, icon: device.kind.icon)
                    }
                }
            }
            Button(entry.collections?.contains { !$0.devices.isEmpty } == true ? "Clear direct access" : "Ask every time") { chosen.removeAll() }
                .font(.subheadline.weight(.semibold)).tint(.primary).frame(minHeight: 44)
                .disabled(chosen.isEmpty)
        }
        .presentationDragIndicator(.visible)
        .acting(action)
    }

    private func computer(_ device: Device, _ twin: String) -> some View {
        let app = chosen.contains(device.id), server = chosen.contains(twin)
        let open = expanded.contains(device.id)
        return Button {
            withAnimation(.snappy) {
                if open { expanded.remove(device.id) } else { expanded.insert(device.id) }
            }
        } label: {
            HStack(spacing: 12) {
                Icon(name: device.kind.icon, style: .color, side: 25)
                VStack(alignment: .leading, spacing: 3) {
                    Text(device.name)
                    Text(app ? (server ? "Mac app and server" : "Mac app only") : (server ? "Server only" : "No access"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                mark(app || server, partial: app != server)
                Icon(name: "chev", side: 16).foregroundStyle(.secondary).rotationEffect(.degrees(open ? 90 : 0))
            }
            .padding(.horizontal, 16).padding(.vertical, 10).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Expanded" : "Collapsed")
    }

    private func choice(_ id: String, _ name: String, icon: String? = nil) -> some View {
        let selected = chosen.contains(id)
        return Button {
            if selected { chosen.remove(id) } else { chosen.insert(id) }
        } label: {
            HStack(spacing: 12) {
                if let icon { Icon(name: icon, style: .color, side: 25) }
                Text(name).font(icon == nil ? .subheadline : .body)
                Spacer()
                mark(selected)
            }
            .padding(.leading, icon == nil ? 53 : 16).padding(.trailing, 16)
            .frame(minHeight: icon == nil ? 46 : 56).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func mark(_ selected: Bool, partial: Bool = false) -> some View {
        Image(systemName: partial ? "minus.circle.fill" : selected ? "checkmark.circle.fill" : "circle")
            .font(.title2).foregroundStyle(selected ? Color.primary : Color.secondary.opacity(0.4))
            .accessibilityHidden(true)
    }

    private func save() {
        let agents: Agents = chosen.isEmpty ? .ask : .unattended(chosen.sorted())
        action.run {
            try await vault.act("Change Agents") { $0.entry(entry.id) { $0.agents = agents } } _: { try await $0.setAgents(entry.id, agents, keys: $1) }
            close()
        }
    }
}

// MARK: History

struct HistoryPage: View {
    let id: String
    @Environment(Vault.self) private var vault
    @State private var versions: [Version] = []
    @State private var opened: Version?
    @State private var action = Action()

    var body: some View {
        CardPage {
            let conflicts = versions.filter(\.isConflict)
            if !conflicts.isEmpty { Card(title: "Conflict") { rows(conflicts) } }
            if versions.count > conflicts.count { Card(title: conflicts.isEmpty ? nil : "Earlier") { rows(versions.filter { !$0.isConflict }) } }
        }
        .onPage()
        .acting(action)
        .navigationTitle("History")
        .task(id: vault.entry(id)) { action.run { versions = try await vault.core.history(id) } }
        .sheet(item: $opened) { VersionSheet(entry: id, version: $0) }
    }

    private func rows(_ versions: [Version]) -> some View {
        ForEach(versions) { version in
            Button { opened = version } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(fieldName(version.field))
                        Text("\(version.device) · \(version.at.formatted(date: .abbreviated, time: .shortened))").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if version.isConflict { Circle().fill(Color.seal).frame(width: 9, height: 9) } else if version.isCurrent { Icon(name: "check", side: 19).foregroundStyle(.green).accessibilityElement().accessibilityLabel("Current") }
                    Icon(name: "chev", side: 17).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct VersionSheet: View {
    let entry: String
    let version: Version
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var action = Action()
    @State private var value: String?

    /// A sealed field may have open text too, such as a card's last digits.
    private var isSealed: Bool { version.open == nil || vault.entry(entry)?.fields.contains { $0.name == version.field && $0.isSealed } == true }

    var body: some View {
        NavigationStack {
            CardPage {
                Card {
                    if version.field.hasPrefix("file:") {
                        Line("File", vault.entry(entry)?.files.first { version.field == "file:\($0.id)" }?.name ?? "Removed", icon: "clip")
                    } else if let text = value ?? (isSealed ? nil : version.open) {
                        Text(text.isEmpty ? "Empty" : text).font(.callout.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    } else {
                        Line(label: fieldName(version.field)) {
                            Text((version.field == KeyNote.field ? nil : version.open) ?? "•••••••••").accessibilityLabel("Hidden")
                            if vault.keys.isHere { RowButton("Show", "eye") { action.run { value = try await vault.read(entry, [version.field], version: version.version, reason: "Show \(fieldName(version.field))")[version.field] ?? "" } } }
                        }
                    }
                }
                Card {
                    Line("Device", version.device)
                    Line("Changed", version.at.formatted(date: .abbreviated, time: .shortened))
                }
                if vault.keys.isHere, version.isConflict || !version.isCurrent {
                    WideButton(version.isConflict ? "Keep This" : "Roll Back") {
                        action.run {
                            try await vault.change { try await $0.rollBack(entry, field: version.field, to: version.version) }
                            close()
                        }
                    }
                }
            }
            .acting(action)
            .hiding($value)
            .navigationTitle(fieldName(version.field)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { IconButton("Close", "x") { close() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
