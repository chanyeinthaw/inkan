import SwiftUI

/// One value of a secret. Its name is its environment variable, which a single value can leave to the secret's key.
private struct Part: Identifiable {
    let id = UUID()
    var name = ""
    var value = ""
    var format = ""
    var isGenerating = false

    var field: String { name.isEmpty ? "value" : "part:\(name)" }
}

/// A field of the owner's own, `x:<name>`.
private struct Extra: Identifiable, Equatable {
    let id = UUID()
    var name = ""
    var value = ""
    /// Anyone may see what it is: `text` and `hidden` keep the value encrypted, a `boolean` is `true` or `false`, and a
    /// `linked` field points to `username` or `password`.
    var kind = "text"

    static let kinds = [("text", "Text"), ("hidden", "Hidden"), ("boolean", "Checkbox"), ("linked", "Linked")]
}

/// Makes an entry, or changes one.
struct EntryForm: View {
    let kind: EntryKind
    /// The entry that changes.
    private let id: String?
    /// The fields as they are in the vault, of which only changed ones are saved.
    @State private var before: [String: String]
    @State private var wasExtras: [Extra]
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var fields: [String: String]
    @State private var websites: [String]
    @State private var parts: [Part]
    @State private var extras: [Extra]
    @State private var isGenerating: Bool
    @State private var action = Action()
    @State private var isScanning = false
    @State private var isImporting = false
    @State private var isChoosingKey = false
    /// What the key file says of itself.
    @State private var keyAbout = ""
    @State private var files: [URL] = []
    /// The entry once it is made, so that a file that fails does not make it again.
    @State private var made: String?

    /// Is told of the entry once it is there.
    private let saved: (String) -> Void

    /// `fields` are those that are known already.
    init(kind: EntryKind, fields known: [String: String] = [:], saved: @escaping (String) -> Void = { _ in }) {
        self.kind = kind
        id = nil
        before = [:]
        fields = known
        self.saved = saved
        websites = [""]
        parts = [Part()]
        extras = []
        wasExtras = []
        isGenerating = kind == .login
    }

    /// `values` are the sealed fields.
    init(entry: Entry, values: [String: String]) {
        kind = entry.kind
        saved = { _ in }
        id = entry.id
        let formats = entry.fields.filter { $0.name.hasPrefix("format:") }.map { ($0.name, $0.open ?? "") }
        let open = ["title": entry.title, "key": entry.key, "username": entry.username, "urls": entry.urls.joined(separator: "\n"), "tags": entry.tags.joined(separator: "\n"),
                    "brand": entry.fields.first { $0.name == "brand" }?.open ?? ""]
        let was = values.merging(formats) { $1 }.merging(open) { $1 }
        before = was
        fields = was.merging(["tags": entry.tags.joined(separator: ", ")]) { $1 }
        websites = entry.urls + [""]
        let found = values.keys.filter { $0 == "value" || $0.hasPrefix("part:") }.sorted().map { Part(name: $0 == "value" ? "" : String($0.dropFirst(5)), value: values[$0] ?? "", format: entry.format($0)) }
        parts = found.isEmpty ? [Part()] : found
        // One that was removed is still there, but empty.
        let own = entry.fields.filter { $0.name.hasPrefix("x:") && ($0.isSealed || $0.open?.isEmpty == false) }.map { field -> Extra in
            let open = field.open ?? ""
            let name = String(field.name.dropFirst(2))
            if open.hasPrefix("boolean:") { return Extra(name: name, value: String(open.dropFirst(8)), kind: "boolean") }
            if open.hasPrefix("linked:") { return Extra(name: name, value: String(open.dropFirst(7)), kind: "linked") }
            return Extra(name: name, value: values[field.name] ?? "", kind: open == "hidden" ? "hidden" : "text")
        }
        .sorted { $0.name < $1.name }
        extras = own
        wasExtras = own
        isGenerating = false
    }

    var body: some View {
        NavigationStack {
            CardPage {
                Card {
                    text("Name", "title", caps: .sentences)
                    switch kind {
                    case .login:
                        ForEach(websites.indices, id: \.self) { at in
                            FieldLine(label: "Website", text: website(at), keyboard: .URL)
                        }
                        text("Username", "username", keyboard: .emailAddress)
                    case .secret: text("Key", "key", prompt: "cloudflare/api-token")
                    case .key: text("Path", "key", prompt: "github/ssh")
                    case .card:
                        text("Holder", "holder", caps: .words)
                        text("Brand", "brand", prompt: "Visa", caps: .words)
                        text("Number", "number", keyboard: .numberPad)
                        text("Expiry", "expiry", prompt: "04/29", keyboard: .numbersAndPunctuation)
                        text("CVV", "cvv", keyboard: .numberPad)
                    case .note: EmptyView()
                    }
                }
                if kind == .login { secret("Password", field("password"), isGenerating: $isGenerating) }
                if kind == .key { keyCard }
                if kind == .secret {
                    ForEach($parts) { $part in
                        if part.isGenerating { GeneratorCard(password: $part.value) { Button("Type It") { part.isGenerating = false } } }
                        Card {
                            if !part.isGenerating {
                                typed("Value", $part.value, isGenerating: $part.isGenerating) {
                                    if parts.count > 1 { RowButton("Remove Value", "x") { parts.removeAll { $0.id == part.id } } }
                                }
                            }
                            FieldLine(label: "Variable", text: $part.name, prompt: parts.count == 1 ? variable : "AWS_ACCESS_KEY_ID", keyboard: .asciiCapable, isMono: true)
                            FieldLine(label: "Format", text: $part.format, prompt: "sk_live_…")
                        }
                    }
                    Card { Button { parts.append(Part()) } label: { Line("Add Value", icon: "plus") }.buttonStyle(.plain) }
                }
                Card { TextField("Note", text: field("note"), axis: .vertical).lineLimit((kind == .note ? 8 : 1)...20).padding(16) }
                Card {
                    text("Tags", "tags", prompt: "work, home")
                    if kind == .login { codeRow }
                    ForEach(files, id: \.self) { file in Line(label: file.lastPathComponent, icon: "clip") { RowButton("Remove \(file.lastPathComponent)", "x") { files.removeAll { $0 == file } } } }
                    Button { isImporting = true } label: { Line("Add File", icon: "clip") }.buttonStyle(.plain)
                }
                Card {
                    ForEach($extras) { extraRow($0) }
                    Button { extras.append(Extra()) } label: { Line("Add Field", icon: "plus") }.buttonStyle(.plain)
                }
            }
            .acting(action)
            .navigationTitle(id == nil ? "New \(kind.name)" : "Edit \(kind.name)").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { IconButton("Cancel", "x") { close() } }
                ToolbarItem(placement: .confirmationAction) { IconButton("Save", "check") { action.run(save) }.disabled(self["title"].isEmpty || kind == .key && self[KeyNote.field].isEmpty || !hasParts || !hasExtras || action.isBusy) }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.item], allowsMultipleSelection: true) { files += (try? $0.get()) ?? [] }
            .sheet(isPresented: $isScanning) {
                ScanSheet { text in
                    let address = try codeAddress(text)
                    _ = try await vault.core.code(address)
                    fields["otp"] = address
                }
            }
        }
        .interactiveDismissDisabled(!self["title"].isEmpty)
    }

    /// The file of a key, chosen or pasted, and what protects it.
    private var keyCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                TextField("Key File", text: field(KeyNote.field), axis: .vertical).lineLimit(1...5).font(self[KeyNote.field].isEmpty ? .body : .footnote.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                if !keyAbout.isEmpty { Text(keyAbout).font(.footnote).foregroundStyle(.secondary) }
            }
            .padding(16)
            Button { isChoosingKey = true } label: { Line("Choose File", icon: "clip") }.buttonStyle(.plain)
                .fileImporter(isPresented: $isChoosingKey, allowedContentTypes: [.item]) { picked in action.run { try takeKey(try picked.get()) } }
            HStack(spacing: 12) {
                Text("Passphrase").accessibilityHidden(true)
                SecureField("Passphrase", text: field("passphrase"), prompt: Text("")).multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, 16).frame(minHeight: 50)
        }
        .task(id: self[KeyNote.field]) { keyAbout = self[KeyNote.field].isEmpty ? "" : (try? await vault.core.keyNote(self[KeyNote.field]))?.text ?? "" }
    }

    private func takeKey(_ url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = String(data: try Data(contentsOf: url), encoding: .utf8) else { throw CoreError(message: "\(url.lastPathComponent) is not a text file") }
        fields[KeyNote.field] = text
        if self["title"].isEmpty { fields["title"] = url.lastPathComponent }
    }

    /// A field of one's own: its name and kind, then a value that fits the kind.
    private func extraRow(_ extra: Binding<Extra>) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Name", text: extra.name).fontWeight(.medium).autocorrectionDisabled()
                Menu {
                    Picker("Type", selection: extra.kind) { ForEach(Extra.kinds, id: \.0) { Text($0.1).tag($0.0) } }
                } label: {
                    HStack(spacing: 4) { Text(Extra.kinds.first { $0.0 == extra.wrappedValue.kind }?.1 ?? ""); Icon(name: "sort", side: 14) }
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                RowButton("Remove Field", "x") { extras.removeAll { $0.id == extra.wrappedValue.id } }
            }
            .padding(.leading, 16).padding(.trailing, 8).frame(minHeight: 50)
            Group {
                switch extra.wrappedValue.kind {
                case "boolean": Toggle("Checked", isOn: .init { extra.wrappedValue.value == "true" } set: { extra.wrappedValue.value = $0 ? "true" : "false" }).tint(.green)
                case "linked": Picker("Linked to", selection: extra.value) { Text("Username").tag("username"); Text("Password").tag("password") }.pickerStyle(.segmented)
                case "hidden": SecureField("Value", text: extra.value)
                default: TextField("Value", text: extra.value, axis: .vertical).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 10).frame(minHeight: 40)
        }
        .onChange(of: extra.wrappedValue.kind) { old, kind in
            let hadText = old == "text" || old == "hidden"
            switch kind {
            case "boolean": extra.wrappedValue.value = "false"
            case "linked": extra.wrappedValue.value = "username"
            default: if !hadText { extra.wrappedValue.value = "" }
            }
        }
    }

    /// Whether every field of one's own has a name that no other has, and a value.
    private var hasExtras: Bool { !extras.contains { $0.name.isEmpty != $0.value.isEmpty } && Set(extras.filter { !$0.name.isEmpty }.map(\.name)).count == extras.filter { !$0.name.isEmpty }.count }

    /// Whether every value is there, and has a name of its own if there are several.
    private var hasParts: Bool {
        kind != .secret || !parts.contains { $0.value.isEmpty || parts.count > 1 && $0.name.isEmpty || $0.name.wholeMatch(of: /([A-Za-z_][A-Za-z0-9_]*)?/) == nil } && Set(parts.map(\.name)).count == parts.count
    }

    /// The variable that commands make of the secret's key.
    private var variable: String { self["key"].isEmpty ? "API_TOKEN" : self["key"].uppercased().replacing(/[^A-Z0-9]/, with: "_") }

    private subscript(_ name: String) -> String { fields[name] ?? "" }
    private func field(_ name: String) -> Binding<String> { .init { fields[name] ?? "" } set: { fields[name] = $0 } }

    /// Keeps an empty row at the end for one more.
    private func website(_ at: Int) -> Binding<String> {
        .init { websites[at] } set: {
            websites[at] = $0
            if websites.last?.isEmpty == false { websites.append("") }
        }
    }

    private func text(_ label: String, _ name: String, prompt: String = "", keyboard: UIKeyboardType = .default, caps: TextInputAutocapitalization = .never) -> some View {
        FieldLine(label: label, text: field(name), prompt: prompt, keyboard: keyboard, caps: caps)
    }

    @ViewBuilder private func secret(_ label: String, _ value: Binding<String>, isGenerating: Binding<Bool>) -> some View {
        if isGenerating.wrappedValue {
            GeneratorCard(password: value) { Button("Type It") { isGenerating.wrappedValue = false } }
        } else {
            Card { typed(label, value, isGenerating: isGenerating) {} }
        }
    }

    /// A secret to type, or to have made. `other` stands at its end.
    private func typed(_ label: String, _ value: Binding<String>, isGenerating: Binding<Bool>, @ViewBuilder other: () -> some View) -> some View {
        HStack {
            TextField(label, text: value, axis: .vertical).font(.body.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
            RowButton("Generate", "refresh") { isGenerating.wrappedValue = true }
            other()
        }
        .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 50)
    }

    @ViewBuilder private var codeRow: some View {
        if self["otp"].isEmpty {
            Button { isScanning = true } label: { Line("Add Code", icon: "scan") }.buttonStyle(.plain)
        } else {
            Line(label: "Code", icon: "scan") { RowButton("Remove Code", "x") { fields["otp"] = "" } }
        }
    }

    private func save() async throws {
        var after = fields
        after["urls"] = websites.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        after["tags"] = self["tags"].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        if kind == .secret {
            // A renamed value is a new field, and its old one is emptied.
            for name in before.keys where name == "value" || name.hasPrefix("part:") || name.hasPrefix("format:") { after[name] = "" }
            for part in parts {
                after[part.field] = part.value
                after["format:\(part.field)"] = part.format
            }
        }
        var changed = after.filter { $0.value != before[$0.key] ?? "" }.map { Value(name: $0.key, value: $0.value) }
        // A renamed or removed field is emptied, and a new or changed one is written.
        for old in wasExtras where !extras.contains(where: { $0.name == old.name }) { changed.append(Value(name: "x:\(old.name)", value: "", kind: "text")) }
        for extra in extras where !extra.name.isEmpty && !wasExtras.contains(extra) { changed.append(Value(name: "x:\(extra.name)", value: extra.value, kind: extra.kind)) }
        if id == nil, made == nil { changed.append(Value(name: "kind", value: kind.rawValue)) }
        try await vault.change { core in
            if !changed.isEmpty {
                made = try await core.save(id: made ?? id, fields: changed)
                (before, wasExtras) = (after, extras)
            } else if made == nil { made = id }
            while let file = files.first, let made {
                try await core.addFile(made, picked: file)
                files.removeFirst()
            }
        }
        if let made { saved(made) }
        close()
    }
}

/// A row to type in.
struct FieldLine: View {
    let label: String
    @Binding var text: String
    var prompt = ""
    var keyboard = UIKeyboardType.default
    var caps = TextInputAutocapitalization.never
    var isMono = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(label).accessibilityHidden(true)
            TextField(label, text: $text, prompt: Text(prompt)).focused($isFocused)
                .font(isMono ? .body.monospaced() : .body).multilineTextAlignment(.trailing)
                .keyboardType(keyboard).textInputAutocapitalization(caps).autocorrectionDisabled()
                .accessibilityLabel(label)
        }
        .padding(.horizontal, 16).frame(minHeight: 50)
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
    }
}

/// A new password and what it is made of. `other` stands beside the button that makes another.
struct GeneratorCard<Other: View>: View {
    private struct Options: Hashable {
        var length = 20.0
        var hasNumbers = true
        var hasSymbols = true
        /// Counts how often another was asked for.
        var turn = 0
    }

    @Binding var password: String
    @ViewBuilder let other: Other
    @Environment(Vault.self) private var vault
    @State private var options = Options()

    var body: some View {
        Card {
            Text(Self.colored(password)).font(.title3.monospaced()).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 60).padding(.horizontal, 16).padding(.vertical, 8)
            HStack(spacing: 14) {
                Text("Length").accessibilityHidden(true)
                Slider(value: .init { options.length } set: { options.length = $0.rounded() }, in: 8...64) { Text("Length") }.tint(.primary)
                Text(options.length, format: .number).monospacedDigit().frame(width: 26, alignment: .trailing).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).frame(minHeight: 50)
            Toggle("Numbers", isOn: $options.hasNumbers).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
            Toggle("Symbols", isOn: $options.hasSymbols).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
            HStack(spacing: 0) {
                Button { options.turn += 1 } label: { HStack(spacing: 8) { Icon(name: "refresh", side: 19); Text("Regenerate") }.frame(maxWidth: .infinity, minHeight: 50).contentShape(.rect) }
                other.frame(maxWidth: .infinity, minHeight: 50).contentShape(.rect)
            }
            .fontWeight(.medium).foregroundStyle(Color.link).buttonStyle(.plain)
        }
        .task(id: options) {
            // It only fails without a source of random bytes, and then there is no password to show.
            password = (try? await vault.core.generate(length: Int(options.length), hasNumbers: options.hasNumbers, hasSymbols: options.hasSymbols)) ?? ""
        }
    }

    /// Digits and symbols stand out from letters.
    private static func colored(_ password: String) -> AttributedString {
        password.reduce(into: AttributedString()) { text, character in
            var part = AttributedString(String(character))
            if character.isNumber { part.foregroundColor = .link } else if !character.isLetter { part.foregroundColor = .orange }
            text += part
        }
    }
}

/// Makes passwords and passphrases on its own, with the choices that people look for.
struct GeneratorPage: View {
    @Environment(Vault.self) private var vault
    @AppStorage("generator.isPassphrase") private var isPassphrase = false
    @AppStorage("generator.length") private var length = 20
    @AppStorage("generator.numbers") private var hasNumbers = true
    @AppStorage("generator.symbols") private var hasSymbols = true
    @AppStorage("generator.lookalikes") private var avoidsLookalikes = false
    @AppStorage("generator.minNumbers") private var minNumbers = 1
    @AppStorage("generator.minSymbols") private var minSymbols = 1
    @AppStorage("generator.words") private var words = 6
    @AppStorage("generator.separator") private var separator = "-"
    @AppStorage("generator.capitalized") private var isCapitalized = true
    @AppStorage("generator.wordNumber") private var hasWordNumber = false
    @State private var made = ""
    @State private var turn = 0
    /// What went into the history last, so that copying again does not add it twice.
    @State private var kept = ""
    @State private var copies = 0

    private struct Choices: Hashable { var mode: Bool, length: Int, numbers: Bool, symbols: Bool, lookalikes: Bool, minNumbers: Int, minSymbols: Int, words: Int, separator: String, capitalized: Bool, wordNumber: Bool, turn: Int }
    private var choices: Choices { .init(mode: isPassphrase, length: length, numbers: hasNumbers, symbols: hasSymbols, lookalikes: avoidsLookalikes, minNumbers: minNumbers, minSymbols: minSymbols, words: words, separator: separator, capitalized: isCapitalized, wordNumber: hasWordNumber, turn: turn) }

    /// Bits of choice in what is made, which says how long it takes to guess.
    private var bits: Double {
        if isPassphrase { return Double(words) * 11 }
        let pool = 52 - (avoidsLookalikes ? 6 : 0) + (hasNumbers ? (avoidsLookalikes ? 8 : 10) : 0) + (hasSymbols ? 13 : 0)
        return Double(length) * log2(Double(pool))
    }
    private var strength: (bars: Int, word: String) {
        switch bits { case ..<45: (1, "Weak"); case ..<65: (2, "Fair"); case ..<90: (3, "Good"); default: (4, "Strong") }
    }

    var body: some View {
        CardPage {
            VStack(spacing: 0) {
                Text(isPassphrase ? AttributedString(made) : Self.colored(made)).font(.title2.monospaced()).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 96).padding(.horizontal, 18).padding(.vertical, 10)
                    .contentTransition(.opacity).animation(.snappy(duration: 0.15), value: made)
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { Capsule().fill($0 < strength.bars ? Color.green : Color.primary.opacity(0.1)).frame(width: 34, height: 4) }
                    Text(strength.word).font(.footnote.weight(.medium)).foregroundStyle(.green).padding(.leading, 6)
                }
                .padding(.bottom, 14)
                HStack(spacing: 10) {
                    WideButton("Copy", icon: "copy") { use() }.sensoryFeedback(.success, trigger: copies)
                    WideButton("Regenerate", look: .quiet) { turn += 1 }
                }
                .padding(14)
            }
            .outlined(24)
            Picker("Type", selection: $isPassphrase) { Text("Password").tag(false); Text("Passphrase").tag(true) }.pickerStyle(.segmented).controlSize(.large)
            if isPassphrase { passphraseChoices } else { passwordChoices }
            Card {
                NavigationLink(value: Navigator.Page.generatorHistory) { Line(label: "History", icon: "schedules") { Icon(name: "chev", side: 17) } }.buttonStyle(.plain)
            }
        }
        .onPage()
        .navigationTitle("Generator")
        .task(id: choices) { made = await make() }
    }

    /// It only fails without a source of random bytes, and then there is nothing to show.
    private func make() async -> String {
        do {
            if isPassphrase { return try await vault.core.passphrase(count: words, separator: separator, isCapitalized: isCapitalized, hasNumber: hasWordNumber) }
            return try await vault.core.generate(length: length, hasNumbers: hasNumbers, hasSymbols: hasSymbols, avoidsLookalikes: avoidsLookalikes, minNumbers: minNumbers, minSymbols: minSymbols)
        } catch { return "" }
    }

    private var passwordChoices: some View {
        Card {
            HStack(spacing: 14) {
                Text("Length").accessibilityHidden(true)
                Slider(value: .init { Double(length) } set: { length = Int($0.rounded()) }, in: 8...64) { Text("Length") }.tint(.primary)
                Text(length, format: .number).monospacedDigit().frame(width: 28, alignment: .trailing).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).frame(minHeight: 50)
            Toggle("Numbers", isOn: $hasNumbers).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
            Toggle("Symbols", isOn: $hasSymbols).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
            Toggle("Avoid Look-alikes", isOn: $avoidsLookalikes).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
            if hasNumbers { Stepper("At Least \(minNumbers) Number\(minNumbers == 1 ? "" : "s")", value: $minNumbers, in: 0...9).padding(.horizontal, 16).frame(minHeight: 50) }
            if hasSymbols { Stepper("At Least \(minSymbols) Symbol\(minSymbols == 1 ? "" : "s")", value: $minSymbols, in: 0...9).padding(.horizontal, 16).frame(minHeight: 50) }
        }
    }

    private var passphraseChoices: some View {
        Card {
            Stepper("\(words) Words", value: $words, in: 3...12).padding(.horizontal, 16).frame(minHeight: 50)
            Picker("Separator", selection: $separator) { Text("Hyphen").tag("-"); Text("Dot").tag("."); Text("Space").tag(" "); Text("Underscore").tag("_"); Text("None").tag("") }
                .padding(.horizontal, 16).frame(minHeight: 50)
            Toggle("Capitalize", isOn: $isCapitalized).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
            Toggle("Include a Number", isOn: $hasWordNumber).tint(.green).padding(.horizontal, 16).frame(minHeight: 50)
        }
    }

    /// Copying is using, and what was used is kept in the history.
    private func use() {
        guard !made.isEmpty else { return }
        copyText(made)
        copies += 1
        guard made != kept else { return }
        kept = made
        let password = made
        Task { try? await vault.core.keepGenerated(password) }
    }

    /// Digits and symbols stand out from letters.
    static func colored(_ password: String) -> AttributedString {
        password.reduce(into: AttributedString()) { text, character in
            var part = AttributedString(String(character))
            if character.isNumber { part.foregroundColor = .link } else if !character.isLetter { part.foregroundColor = .orange }
            text += part
        }
    }
}

/// What was made and used, with the words locked until the owner opens one.
struct GeneratorHistoryPage: View {
    @Environment(Vault.self) private var vault
    @State private var items: [PastPassword] = []
    @State private var shown: [String: String] = [:]
    @State private var isClearing = false
    @State private var action = Action()

    var body: some View {
        CardPage {
            if !items.isEmpty {
                Card {
                    ForEach(items) { item in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(shown[item.id] ?? "••••••••••••").font(.body.monospaced()).lineLimit(1).minimumScaleFactor(0.6)
                                Text(item.at, format: .dateTime.day().month().hour().minute()).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if let word = shown[item.id] {
                                RowButton("Copy", "copy") { copyText(word) }
                                RowButton("Hide", "eye") { shown[item.id] = nil }
                            } else {
                                RowButton("Show", "eye") { reveal(item) }
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 11)
                    }
                }
            }
        }
        .overlay { if items.isEmpty { EmptyPage("No History", "generator", .color) } }
        .onPage()
        .acting(action)
        .navigationTitle("History")
        .toolbar { ToolbarItem(placement: .primaryAction) { IconButton("Clear", "trash") { isClearing = true }.disabled(items.isEmpty) } }
        .alert("Clear the history?", isPresented: $isClearing) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) { action.run { try await vault.core.clearGenerated(); items = [] } }
        }
        .task { items = (try? await vault.core.pastGenerated()) ?? [] }
        // What was shown goes back after 30 seconds, or when the app or this page leaves the screen.
        .task(id: shown.count) {
            guard !shown.isEmpty else { return }
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { shown = [:] }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in if !Keys.isAsking { shown = [:] } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in shown = [:] }
        .onDisappear { shown = [:] }
    }

    private func reveal(_ item: PastPassword) {
        action.run {
            let keys = try await vault.keys.open("Show password")
            shown[item.id] = try await vault.core.revealGenerated(item.id, keys: keys)
        }
    }
}
