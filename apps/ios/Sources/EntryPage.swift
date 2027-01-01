import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// What a field is called.
func fieldName(_ name: String) -> String {
    switch name {
    case "otp": "Code"
    case "cvv": "CVV"
    case "urls": "Website"
    case "title": "Name"
    case "trashed": "Trash"
    case _ where name.hasPrefix("file:"): "File"
    case _ where name.hasPrefix("part:") || name.hasPrefix("x:"): String(name.drop { $0 != ":" }.dropFirst())
    case _ where name.hasPrefix("format:"): "\(fieldName(String(name.dropFirst(7)))) Format"
    default: name.capitalized
    }
}

struct EntryPage: View {
    private enum Sheet: Identifiable {
        case edit([String: String]), devices
        var id: Bool { if case .edit = self { true } else { false } }
    }

    let id: String
    @Environment(Vault.self) private var vault
    @Environment(Navigator.self) private var navigator
    @State private var action = Action()
    @State private var sheet: Sheet?
    @State private var isImporting = false
    @State private var isErasing = false
    @State private var file: URL?

    private static let sealed = ["holder", "number", "expiry", "cvv", "password", "otp", "value", "note"]

    var body: some View {
        Group { if let entry = vault.entry(id) { page(entry) } else { Color.clear } }
            .onPage()
            .onChange(of: vault.entry(id) == nil) { _, isGone in if isGone { navigator.back() } }
    }

    private func page(_ entry: Entry) -> some View {
        CardPage {
            if !entry.conflicts.isEmpty {
                Card { ForEach(entry.conflicts, id: \.self) { field in link(entry, "Conflict", fieldName(field), dot: true) } }
            }
            Card {
                if !entry.key.isEmpty { open("Key", entry.key) }
                if !entry.username.isEmpty { open("Username", entry.username) }
                if let brand = entry.fields.first(where: { $0.name == "brand" })?.open, !brand.isEmpty { open("Brand", brand) }
                ForEach(sealed(entry), id: \.self) { field in
                    SealedLine(entry: entry, field: field)
                    if !entry.format(field).isEmpty { Line("Format", entry.format(field)) }
                }
            }
            // Fields of one's own that have nothing to hide.
            let own = entry.fields.filter { $0.name.hasPrefix("x:") && !$0.isSealed && ($0.open ?? "").contains(":") }
            if !own.isEmpty {
                Card {
                    ForEach(own, id: \.name) { field in
                        let open = field.open ?? ""
                        let value = String(open.drop { $0 != ":" }.dropFirst())
                        Line(fieldName(field.name), open.hasPrefix("boolean:") ? (value == "true" ? "Yes" : "No") : "Linked to \(value.capitalized)")
                    }
                }
            }
            if !entry.urls.isEmpty || !entry.files.isEmpty || !entry.tags.isEmpty {
                Card {
                    ForEach(entry.urls, id: \.self) { url in
                        Line(label: "Website") { if let page = URL(string: url.contains("://") ? url : "https://\(url)") { Link(url, destination: page).tint(.secondary) } else { Text(url) } }
                    }
                    if !entry.tags.isEmpty { Line("Tags", entry.tags.joined(separator: ", ")) }
                    ForEach(entry.files) { fileRow(entry, $0) }
                }
            }
            Card {
                if let device = entry.addedBy { Line("Added by", device) }
                AgentsLine(entry: entry, action: action) { sheet = .devices }
                link(entry, "History", entry.versions.formatted())
            }
        }
        .acting(action)
        .navigationTitle(entry.title)
        .toolbar { if vault.keys.isHere { ToolbarItem(placement: .primaryAction) { Menu { menu(entry) } label: { IconLabel(name: "Actions", icon: "dots") } } } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit(let values): EntryForm(entry: entry, values: values)
            case .devices: UnattendedSheet(entry: entry)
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
        // An alert: a dialog would point at the menu, which has closed by then.
        .alert("Erase \(entry.title) and its history?", isPresented: $isErasing) {
            Button("Cancel", role: .cancel) {}
            Button("Erase", role: .destructive) { vault.act { $0.entries.removeAll { $0.id == entry.id } } _: { try await $0.erase(entry.id) } }
        }
    }

    /// The known fields in their order, then any other.
    private func sealed(_ entry: Entry) -> [String] {
        let names = entry.fields.filter { $0.isSealed && !$0.name.hasPrefix("file:") }.map(\.name)
        return Self.sealed.filter(names.contains) + names.filter { !Self.sealed.contains($0) }.sorted()
    }

    private func open(_ label: String, _ value: String) -> some View {
        Line(label: label) {
            Text(value).textSelection(.enabled)
            CopyButton(label: label) { value }
        }
    }

    private func link(_ entry: Entry, _ label: String, _ value: String, dot: Bool = false) -> some View {
        NavigationLink(value: Navigator.Page.history(entry.id)) {
            Line(label: label) {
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
            Button("Restore") { vault.act { $0.entry(entry.id) { $0.isTrashed = false } } _: { try await $0.untrash(entry.id) } }
            Button("Erase", role: .destructive) { isErasing = true }
        } else {
            Button("Edit") {
                action.run {
                    let names = sealed(entry)
                    sheet = .edit(names.isEmpty ? [:] : try await vault.read(entry.id, names, reason: "Edit \(entry.title)"))
                }
            }
            Button("Add File") { isImporting = true }
            Button("Move to Trash", role: .destructive) { vault.act { $0.entry(entry.id) { $0.isTrashed = true } } _: { try await $0.trash(entry.id) } }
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
    private var hint: String? { field.hasPrefix("x:") ? nil : entry.fields.first { $0.name == field }?.open }
    private var isLong: Bool { value.map { $0.count + label.count > 24 || $0.contains("\n") } == true && field != "otp" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Line(label: label) {
                if field == "otp", let value { CodeText(address: value) } else if !isLong {
                    if let value { Text(value).font(.callout.monospaced()).foregroundStyle(.primary) } else { Text(hint ?? (label.count > 16 ? "•••" : "•••••••••")).accessibilityLabel("Hidden") }
                }
                if vault.keys.isHere { controls }
            }
            if isLong, let value {
                Text(value).font(.callout.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 14)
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
                Text("\(code.code.prefix(3)) \(code.code.dropFirst(3))").font(.body.monospaced()).foregroundStyle(.primary)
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
        case .unattended: "Unattended: \(access(devices.computers).map(\.name).joined(separator: ", "))"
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
        Line(label: "Agents") {
            Text(entry.effectiveAccess.text(vault.devices))
            if icon { Icon(name: "sort", side: 17) }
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
                            Text(version.open ?? "•••••••••").accessibilityLabel("Hidden")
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
