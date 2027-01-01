import SwiftUI

extension Entry {
    var hasSecret: Bool { fields.contains { $0.isSealed && !$0.name.hasPrefix("file:") } }
    func isIn(_ collection: String) -> Bool { collections?.contains { $0.name == collection } == true }
}

extension [Entry] {
    var collectionNames: [String] { Set(flatMap { ($0.collections ?? []).map(\.name) }).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    /// The entries of a collection by title, without those in the trash.
    func members(of name: String) -> [Entry] { found("").filter { $0.isIn(name) } }
    /// Which devices read a collection without asking.
    func devices(of name: String) -> Set<String> { Set(flatMap { ($0.collections ?? []).filter { $0.name == name }.flatMap(\.devices) }) }
}

extension Shown {
    mutating func collection(_ name: String, members: [String], devices: [String]) {
        for at in entries.indices {
            var list = (entries[at].collections ?? []).filter { $0.name != name }
            if members.contains(entries[at].id) { list.append(.init(name: name, devices: devices)) }
            if list != entries[at].collections ?? [] { entry(entries[at].id) { $0.collections = list } }
        }
    }
}

extension Vault {
    /// Changes a collection. Members in the trash stay in it, unless it is deleted.
    func setCollection(_ name: String, members: [String], devices: Set<String>, reason: String) async throws {
        let hidden = members.isEmpty ? [] : entries.filter { $0.isTrashed && $0.isIn(name) }.map(\.id)
        let members = members + hidden
        // One that was removed since does not count.
        let devices = devices.filter { id in self.devices.contains { $0.id == id } }.sorted()
        try await act(reason) { $0.collection(name, members: members, devices: devices) } _: { try await $0.setCollection(name, members: members, devices: devices, keys: $1) }
    }
}

// MARK: Session

/// A session that goes on.
struct SessionPage: View {
    let id: String
    @Environment(Vault.self) private var vault
    @Environment(Navigator.self) private var navigator
    @State private var action = Action()
    @State private var isPicking = false

    var body: some View {
        TimelineView(.everyMinute) { clock in
            let session = vault.requests.sessions.first { $0.id == id && $0.isActive(clock.date) }
            Group { if let session { page(session, clock.date) } else { Color.clear } }
                .onChange(of: session == nil) { _, isOver in if isOver { navigator.back() } }
        }
        .onPage()
    }

    private func page(_ session: Request, _ now: Date) -> some View {
        let (number, unit) = left(session.until ?? now, from: now)
        return CardPage {
            VStack(spacing: 6) {
                TimeRing(session: session, now: now, side: 96)
                    .overlay {
                        VStack(spacing: 0) {
                            Text(number, format: .number).font(.title2.weight(.semibold)).monospacedDigit()
                            Text(unit).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.bottom, 8).accessibilityElement(children: .ignore).accessibilityLabel("\(number) \(unit) left")
                Text(session.title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                Text(session.origin).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
            Card {
                ForEach(session.members ?? [], id: \.self) { member in
                    MemberRow(entry: vault.entry(member), fields: session.fields(of: member)) {
                        Group {
                            if let used = session.usage?.first(where: { $0.entry == member }) { Text(used.at.formatted(.relative(presentation: .named))) } else { Text("Not used") }
                        }
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if vault.keys.isHere { AddRow("Add or Remove") { isPicking = true } }
            }
            if vault.keys.isHere { WideButton("End Session", look: .quiet) { vault.end(session) } }
        }
        .acting(action)
        .toolbar {
            if vault.keys.isHere {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Section("From now") { ForEach(DurationPicker.choices, id: \.self) { hours in Button(length(hours)) { extend(session, hours) } } }
                    } label: { IconLabel(name: "Change Duration", icon: "schedules") }
                }
            }
        }
        .sheet(isPresented: $isPicking) { SecretPicker(.session(session)) }
    }

    private func extend(_ session: Request, _ hours: Int) {
        action.run { try await vault.change("Let \(session.title) go on for \(length(hours))") { core, keys in try await core.editSession(session, members: session.members ?? [], hours: hours, keys: keys) } }
    }
}

/// The last row of a card of secrets.
private struct AddRow: View {
    let label: String
    let action: () -> Void

    init(_ label: String, action: @escaping () -> Void) { (self.label, self.action) = (label, action) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Icon(name: "plus", side: 20).frame(width: 38, height: 38).background(Color.link.opacity(0.12), in: .rect(cornerRadius: 11.4))
                Text(label).fontWeight(.semibold)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.link).padding(.horizontal, 14).padding(.vertical, 10).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: Collections

struct CollectionList: View {
    let names: [String]
    @Environment(Vault.self) private var vault

    var body: some View {
        List(names, id: \.self) { name in
            let members = vault.entries.members(of: name)
            let allowed = vault.entries.devices(of: name)
            let computers = vault.devices.filter { allowed.contains($0.id) }.map(\.name)
            NavigationLink(value: Navigator.Page.collection(name)) {
                RequestRow(title: name, note: ([secrets(members.count)] + (computers.isEmpty ? [] : [computers.joined(separator: ", ")])).joined(separator: " · ")) {
                    Icon(name: "files", style: .color, side: 25).frame(width: 38, height: 38).background(Color.link.opacity(0.1), in: .rect(cornerRadius: 11.4))
                }
                .overlay(alignment: .trailing) { TileStack(entries: members, side: 24).padding(.trailing, 42) }
            }
            .buttonStyle(.plain)
            .navigationLinkIndicatorVisibility(.hidden)
            .cardRow(isFirst: name == names.first, isLast: name == names.last)
        }
        .cardList()
        .overlay(alignment: .top) { if names.isEmpty { Text("No Collections").foregroundStyle(.secondary).padding(.top, 60) } }
    }
}

struct CollectionPage: View {
    private enum Sheet: Identifiable { case secrets, session; var id: Self { self } }

    let name: String
    @Environment(Vault.self) private var vault
    @Environment(Navigator.self) private var navigator
    @State private var action = Action()
    @State private var sheet: Sheet?
    @State private var isDeleting = false

    var body: some View {
        let members = vault.entries.members(of: name)
        let allowed = vault.entries.devices(of: name)
        CardPage {
            if vault.keys.isHere, !members.isEmpty { WideButton("Start Session", icon: "stamp") { sheet = .session } }
            Card(title: "Reads without asking") {
                ForEach(vault.devices.filter { !$0.isApprover || allowed.contains($0.id) }) { device in
                    Button { turn(device, allowed, members) } label: {
                        HStack {
                            DeviceLabel(name: device.name, kind: device.kind)
                            Spacer()
                            CheckMark(isOn: allowed.contains(device.id))
                        }
                        .padding(.horizontal, 16).frame(minHeight: 52).contentShape(.rect)
                    }
                    .buttonStyle(.plain).disabled(!vault.keys.isHere).accessibilityAddTraits(allowed.contains(device.id) ? .isSelected : [])
                }
            }
            Card(title: secrets(members.count)) {
                ForEach(members) { entry in NavigationLink(value: Navigator.Page.entry(entry.id)) { EntryRow(entry: entry, showsArrow: true) }.buttonStyle(.plain) }
                if vault.keys.isHere { AddRow("Add or Remove") { sheet = .secrets } }
            }
        }
        .onPage()
        .acting(action)
        .navigationTitle(name)
        .toolbar {
            if vault.keys.isHere { ToolbarItem(placement: .primaryAction) { Menu { Button("Delete Collection", role: .destructive) { isDeleting = true } } label: { IconLabel(name: "Actions", icon: "dots") } } }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .secrets: SecretPicker(.collection(name))
            case .session: SecretPicker(.newSession(name: name, members: members.map(\.id)))
            }
        }
        .alert("Delete \(name)? Its secrets stay.", isPresented: $isDeleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                action.run {
                    try await vault.setCollection(name, members: [], devices: [], reason: "Delete \(name)")
                    navigator.back()
                }
            }
        }
    }

    private func turn(_ device: Device, _ allowed: Set<String>, _ members: [Entry]) {
        let isOn = allowed.contains(device.id)
        action.run {
            try await vault.setCollection(name, members: members.map(\.id), devices: isOn ? allowed.subtracting([device.id]) : allowed.union([device.id]),
                                          reason: isOn ? "Make \(device.name) ask for \(name)" : "Let \(device.name) read \(secrets(members.count)) without asking")
        }
    }
}

// MARK: Choosing

/// Chooses the secrets of a session or a collection, and for a new one what else it needs.
struct SecretPicker: View {
    enum Purpose {
        case newSession(name: String, members: [String]), session(Request), newCollection, collection(String)
    }

    let purpose: Purpose
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var action = Action()
    @State private var name = ""
    @State private var search = ""
    @State private var computer = ""
    @State private var hours = 1
    @State private var selected: Set<String> = []
    /// What was chosen when it opened, which stays on top.
    @State private var first: Set<String> = []

    init(_ purpose: Purpose) { self.purpose = purpose }

    private var computers: [Device] { vault.devices.filter { $0.kind == .cli } }
    private var isNewSession: Bool { if case .newSession = purpose { true } else { false } }
    private var title: String {
        switch purpose {
        case .newSession: "New Session"
        case .newCollection: "New Collection"
        case .session(let session): session.title
        case .collection(let name): name
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty { options }
                let found = vault.entries.found(search).filter(\.hasSecret)
                let rows = found.filter { first.contains($0.id) } + found.filter { !first.contains($0.id) }
                CardHeading(secrets(selected.count))
                ForEach(rows) { entry in
                    choice(selected.contains(entry.id)) { if selected.contains(entry.id) { selected.remove(entry.id) } else { selected.insert(entry.id) } } label: { EntryRow(entry: entry) }
                        .cardRow(entry, of: rows)
                }
            }
            .cardList().background(Color.page.ignoresSafeArea())
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { IconButton("Cancel", "x") { close() } }
                ToolbarItem(placement: .confirmationAction) { IconButton(isNewSession ? "Start" : "Save", "check", action: save).disabled(!isValid) }
            }
            .acting(action)
        }
        .onAppear(perform: start)
    }

    @ViewBuilder private var options: some View {
        switch purpose {
        case .newSession:
            nameField.cardRow(isLast: false)
            Picker("Computer", selection: $computer) {
                if computer.isEmpty { Text("Choose").tag("") }
                ForEach(computers) { Text($0.name).tag($0.id) }
            }
            .padding(.leading, 16).padding(.trailing, 12).frame(minHeight: 50).cardRow(isFirst: false)
            CardHeading("Duration")
            DurationPicker(hours: $hours).bareRow()
            groups
        case .newCollection: nameField.cardRow()
        case .session: groups
        case .collection: EmptyView()
        }
    }

    private var nameField: some View { TextField("Name", text: $name).padding(.horizontal, 16).frame(minHeight: 50) }

    @ViewBuilder private var groups: some View {
        let names = vault.entries.collectionNames.filter { !vault.entries.members(of: $0).isEmpty }
        if !names.isEmpty {
            CardHeading("Collections")
            ForEach(names, id: \.self) { name in
                let members = Set(vault.entries.members(of: name).map(\.id))
                let isOn = members.isSubset(of: selected)
                choice(isOn) { if isOn { selected.subtract(members) } else { selected.formUnion(members) } } label: {
                    HStack(spacing: 12) {
                        Icon(name: "files", style: .color, side: 25)
                        Text(name)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 50)
                }
                .cardRow(isFirst: name == names.first, isLast: name == names.last)
            }
        }
    }

    private func choice(_ isOn: Bool, _ flip: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: flip) {
            HStack {
                label()
                Spacer(minLength: 0)
                CheckMark(isOn: isOn).padding(.trailing, 16)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func start() {
        guard first.isEmpty, selected.isEmpty else { return }
        switch purpose {
        case .newSession(let name, let members):
            self.name = name
            first = Set(members)
            if computers.count == 1 { computer = computers[0].id }
        case .session(let session): first = Set(vault.members(session).map(\.id))
        case .collection(let name): first = Set(vault.entries.members(of: name).map(\.id))
        case .newCollection: break
        }
        selected = first
    }

    private var typed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isValid: Bool {
        if selected.isEmpty { return false }
        return switch purpose {
        case .newSession: !typed.isEmpty && !computer.isEmpty
        case .newCollection: !typed.isEmpty && !vault.entries.collectionNames.contains(typed)
        case .session, .collection: selected != first
        }
    }

    private func save() {
        let members = selected.sorted(), count = secrets(members.count)
        action.run {
            switch purpose {
            case .newSession:
                let device = computers.first { $0.id == computer }?.name ?? ""
                try await vault.change("Give \(device) \(count) for \(length(hours))") { core, keys in try await core.createSession(title: typed, device: computer, members: members, hours: hours, keys: keys) }
            case .session(let session):
                try await vault.change("Change \(session.title) to \(count)") { core, keys in try await core.editSession(session, members: members, hours: 0, keys: keys) }
            case .newCollection: try await vault.setCollection(typed, members: members, devices: [], reason: "Save \(typed)")
            case .collection(let name):
                let devices = vault.entries.devices(of: name)
                try await vault.setCollection(name, members: members, devices: devices, reason: devices.isEmpty ? "Save \(name)" : "Let \(vault.devices.filter { devices.contains($0.id) }.map(\.name).joined(separator: ", ")) read \(count) without asking")
            }
            close()
        }
    }
}
