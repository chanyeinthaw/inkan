import SwiftUI

struct DurationPicker: View {
    let renewable: Bool
    @Binding var hours: Int

    var body: some View {
        Picker("Duration", selection: $hours) {
            ForEach(renewable ? [24, 168, 720] : [1, 4, 8, 24], id: \.self) { value in
                Text(renewable ? "\(value / 24) d" : "\(value) h")
            }
        }.pickerStyle(.segmented)
    }
}

private extension [Entry] {
    var collectionNames: [String] { Set(flatMap { ($0.collections ?? []).map(\.name) }).sorted() }
    func members(of name: String) -> [Entry] { filter { $0.collections?.contains { $0.name == name } == true } }
}

struct CollectionsPage: View {
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var editing: String?

    var body: some View {
        NavigationStack {
            List(vault.entries.collectionNames, id: \.self) { name in
                Button { editing = name } label: {
                    Line(label: name, icon: "files", style: .color) {
                        Text("\(vault.entries.members(of: name).count)")
                        Icon(name: "chev", side: 16)
                    }
                }.buttonStyle(.plain).listRowInsets(.init())
            }
            .overlay { if vault.entries.collectionNames.isEmpty { Text("No collections").foregroundStyle(.secondary) } }
            .navigationTitle("Collections").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { IconButton("Close", "x") { close() } }
                ToolbarItem(placement: .primaryAction) { IconButton("New Collection", "plus") { editing = "" } }
            }
            .navigationDestination(item: $editing) { name in AccessEditor(.collection(name), saved: { editing = nil }) }
        }
    }
}

struct AccessEditor: View {
    enum Mode {
        case new, edit(Request), collection(String)

        var title: String {
            switch self {
            case .new: "New Session"
            case .edit: "Edit Session"
            case .collection(let name): name.isEmpty ? "New Collection" : name
            }
        }
    }

    let mode: Mode
    let saved: () -> Void
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var action = Action()
    @State private var title = ""
    @State private var search = ""
    @State private var device = ""
    @State private var devices: Set<String> = []
    @State private var selected: Set<String> = []
    @State private var renewable = false
    @State private var snapshot = false
    @State private var hours = 1
    @State private var extend = false
    @State private var confirm = false

    init(_ mode: Mode, saved: @escaping () -> Void = {}) {
        self.mode = mode
        self.saved = saved
    }

    var body: some View {
        Group {
            if case .collection = mode { editor }
            else { NavigationStack { editor } }
        }
        .task {
            switch mode {
            case .new: break
            case .edit(let request):
                selected = Set(request.members ?? [])
                renewable = request.want == .renewable
                hours = renewable ? 168 : 1
            case .collection(let name):
                title = name
                let members = vault.entries.members(of: name)
                selected = Set(members.map(\.id))
                devices = Set(members.flatMap { ($0.collections ?? []).filter { $0.name == name }.flatMap(\.devices) })
            }
        }
    }

    private var editor: some View {
        List {
            if search.isEmpty {
                switch mode {
                case .collection(let name):
                    if name.isEmpty { TextField("Collection name", text: $title) }
                    Section("Unattended") {
                        Picker("Membership", selection: $snapshot) {
                            Text("Live").tag(false)
                            Text("Snapshot").tag(true)
                        }
                        ForEach(vault.devices.filter { !$0.isThis }) { item in
                            selection(item.id, in: $devices) {
                                DeviceLabel(name: item.twin == nil ? item.name : "\(item.name) · \(item.kind.name)", kind: item.kind)
                            }
                        }
                    }
                case .new:
                    TextField("Session name", text: $title)
                    Picker("Computer", selection: $device) {
                        Text("Select").tag("")
                        ForEach(vault.devices.filter { $0.kind == .cli }) { Text($0.name).tag($0.id) }
                    }
                    Toggle("Renewable", isOn: $renewable).onChange(of: renewable) { _, on in hours = on ? 168 : 1 }
                    DurationPicker(renewable: renewable, hours: $hours)
                    collections
                case .edit(let request):
                    Text(request.title).font(.headline)
                    if renewable { Toggle("Renew session", isOn: $extend) }
                    if extend { DurationPicker(renewable: renewable, hours: $hours) }
                    collections
                }
            }
            Section("Secrets · \(selected.count)") {
                ForEach(vault.entries.found(search).filter { $0.fields.contains { $0.isSealed } }) { entry in
                    selection(entry.id, in: $selected) { EntryRow(entry: entry) }
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))
                }
            }
        }
        .navigationTitle(mode.title).navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search)
        .toolbar {
            if !isCollection {
                ToolbarItem(placement: .cancellationAction) { IconButton("Close", "x") { close() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                IconButton("Save", "check") {
                    if case .collection = mode, !devices.isEmpty || selected.isEmpty { confirm = true }
                    else { save() }
                }.disabled(!valid)
            }
        }
        .confirmationDialog(selected.isEmpty ? "Delete collection?" : "Grant unattended access to \(selected.count) entries on \(devices.count) devices?", isPresented: $confirm, titleVisibility: .visible) {
            Button(selected.isEmpty ? "Delete Collection" : "Grant Access", action: save)
        }
        .acting(action)
    }

    @ViewBuilder private var collections: some View {
        if !vault.entries.collectionNames.isEmpty {
            Menu("Add Collection") {
                ForEach(vault.entries.collectionNames, id: \.self) { name in
                    Button(name) { selected.formUnion(vault.entries.members(of: name).filter { !$0.isTrashed }.map(\.id)) }
                }
            }
        }
    }

    private func selection(_ id: String, in ids: Binding<Set<String>>, @ViewBuilder label: () -> some View) -> some View {
        let on = ids.wrappedValue.contains(id)
        return Button {
            if on { ids.wrappedValue.remove(id) } else { ids.wrappedValue.insert(id) }
        } label: {
            HStack {
                label()
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.primary : .secondary)
            }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var isCollection: Bool { if case .collection = mode { true } else { false } }

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var valid: Bool {
        switch mode {
        case .new: !name.isEmpty && !device.isEmpty && !selected.isEmpty
        case .edit: !selected.isEmpty
        case .collection(let old): !old.isEmpty || (!name.isEmpty && !selected.isEmpty && !vault.entries.collectionNames.contains(name))
        }
    }

    private func save() {
        let members = selected.sorted()
        action.run {
            try await vault.change(mode.title) { core, keys in
                switch mode {
                case .new: try await core.createSession(title: name, device: device, members: members, renewable: renewable, hours: hours, keys: keys)
                case .edit(let request): try await core.editSession(request, members: members, hours: extend ? hours : 0, keys: keys)
                case .collection: try await core.setCollection(name, members: members, devices: devices.sorted(), snapshot: snapshot, keys: keys)
                }
            }
            close()
            saved()
        }
    }
}
