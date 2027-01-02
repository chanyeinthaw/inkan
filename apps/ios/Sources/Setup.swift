import CoreImage.CIFilterBuiltins
import SwiftUI

/// The app before it has a vault.
struct Setup: View {
    private enum Way: Hashable { case create, recover(URL), join(String), goOn }

    @Environment(Vault.self) private var vault
    @State private var path: [Way] = []
    @State private var isScanning = false
    @State private var isChoosing = false
    @State private var action = Action()

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 20) {
                Seal(side: 104)
                Text("Inkan").font(.largeTitle.weight(.semibold))
            }
            .padding(.bottom, 60)
            .footer {
                WideButton("New Vault") { path = [.create] }
                WideButton("Join a Vault", look: .quiet) { isScanning = true }
                WideButton("Recover", look: .link) { isChoosing = true }
            }
            .navigationDestination(for: Way.self) { way in
                switch way {
                case .create: PhrasePage(note: "Your vault is only on your devices") { phrase in try await start { try await vault.core.create(phrase: phrase, name: UIDevice.current.name) } }
                case .recover(let backup): TypePhrasePage(title: "Recover") { phrase in try await start { try await vault.core.recover(backup, phrase: phrase, name: UIDevice.current.name) } }
                case .join(let link): JoinPage(link: link)
                case .goOn: JoinPage(link: nil)
                }
            }
        }
        .acting(action)
        .sheet(isPresented: $isScanning) { ScanSheet { try vault.open(link: $0) } }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.item]) { result in action.run { path = [.recover(try result.get().imported())] } }
        .onChange(of: vault.invite, initial: true) {
            guard let link = vault.invite else { return }
            vault.invite = nil
            path = [.join(link)]
        }
        .onAppear { if path.isEmpty, vault.status?.stage == .joining { path = [.goOn] } }
    }

    /// Asks for Face ID first, so that a vault is only made when its keys can be kept.
    private func start(_ make: () async throws -> String) async throws {
        try await Keys.turnOn()
        vault.isSettling = true
        defer { vault.isSettling = false }
        try await vault.keys.keep(make())
        vault.isSettling = false
        await vault.refresh()
        if vault.status?.relay == nil { vault.asked = .reach }
    }
}

// MARK: Phrase

/// Shows a new phrase, then checks that it was written down. `done` gets the phrase.
struct PhrasePage: View {
    var note = ""
    let done: (String) async throws -> Void
    @Environment(Vault.self) private var vault
    @State private var words: [String] = []
    @State private var action = Action()
    @State private var isChecking = false
    @State private var isTyping = false

    var body: some View {
        ScrollView { WordGrid(count: words.count) { Text(words[$0]).fontWeight(.medium) } }
            .footer {
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
                WideButton("I Wrote It Down") { isChecking = true }.disabled(words.isEmpty)
                WideButton("Use My Own", look: .link) { isTyping = true }
            }
            .acting(action)
            .navigationTitle("Recovery Phrase").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $isChecking) { CheckPage(words: words, done: done) }
            .navigationDestination(isPresented: $isTyping) { TypePhrasePage(title: "Recovery Phrase", done: done) }
            .onAppear { if words.isEmpty { action.run { words = try await vault.core.newPhrase() } } }
    }
}

/// Numbered words in two columns.
private struct WordGrid<Word: View>: View {
    let count: Int
    var now: Int?
    @ViewBuilder let word: (Int) -> Word

    var body: some View {
        LazyVGrid(columns: [GridItem(spacing: 9), GridItem()], spacing: 9) {
            ForEach(0..<count, id: \.self) { at in WordCell(number: at + 1, isNow: now == at) { word(at) } }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

private struct WordCell<Word: View>: View {
    let number: Int
    let isNow: Bool
    @ViewBuilder let word: Word

    var body: some View {
        HStack(spacing: 10) {
            Text(number, format: .number).font(.footnote).foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
            word.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 13).frame(height: 46).outlined(14, isNow ? .link : .edge)
    }
}

/// Asks for three words of the phrase.
private struct CheckPage: View {
    let words: [String]
    let done: (String) async throws -> Void
    @State private var asked: [Int]
    @State private var choices: [String]
    @State private var picked: [String] = []
    @State private var action = Action()

    init(words: [String], done: @escaping (String) async throws -> Void) {
        (self.words, self.done) = (words, done)
        // A phrase may have a word twice, which could be picked only once.
        let asked = Array(words.indices.filter { words.firstIndex(of: words[$0]) == $0 }.shuffled().prefix(3)).sorted()
        let right = asked.map { words[$0] }
        self.asked = asked
        choices = (right + Set(words).subtracting(right).shuffled().prefix(3)).shuffled()
    }

    private var isRight: Bool { picked == asked.map { words[$0] } }

    var body: some View {
        ScrollView {
            VStack(spacing: 9) {
                ForEach(asked.indices, id: \.self) { at in
                    Button { picked = Array(picked.prefix(at)) } label: {
                        WordCell(number: asked[at] + 1, isNow: picked.count == at) { Text(at < picked.count ? picked[at] : "").fontWeight(.medium) }
                    }
                    .accessibilityLabel("Word \(asked[at] + 1)").accessibilityValue(at < picked.count ? picked[at] : "Empty")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 9)], spacing: 9) {
                    ForEach(choices, id: \.self) { word in
                        Button { picked.append(word) } label: { Text(word).fontWeight(.medium).frame(maxWidth: .infinity).frame(height: 44).outlined(22).contentShape(.capsule) }
                            .disabled(picked.count == 3 || picked.contains(word)).opacity(picked.contains(word) ? 0.3 : 1)
                    }
                }
                .padding(.top, 20)
                if picked.count == 3, !isRight { Text("Not the right words").foregroundStyle(.secondary).padding(.top, 14) }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .footer { WideButton("Continue") { action.run { try await done(words.joined(separator: " ")) } }.disabled(!isRight) }
        .acting(action)
        .navigationTitle("Check").navigationBarTitleDisplayMode(.inline)
    }
}

/// Takes a phrase of 12 to 24 words, typed or pasted.
struct TypePhrasePage: View {
    let title: String
    let done: (String) async throws -> Void
    @Environment(Vault.self) private var vault
    @State private var words = Array(repeating: "", count: 12)
    @State private var known: [String] = []
    @State private var action = Action()
    @FocusState private var now: Int?

    private var suggestions: [String] {
        guard let now, now < words.count, !words[now].isEmpty else { return [] }
        return Array(known.filter { $0.hasPrefix(words[now]) }.prefix(3))
    }

    var body: some View {
        ScrollView {
            WordGrid(count: words.count, now: now) { at in
                TextField("Word \(at + 1)", text: .init { at < words.count ? words[at] : "" } set: { type($0, at) }, prompt: Text(""))
                    .accessibilityLabel("Word \(at + 1)").fontWeight(.medium).focused($now, equals: at).submitLabel(at == words.count - 1 ? .done : .next)
                    .keyboardType(.asciiCapable).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit { now = at + 1 < words.count ? at + 1 : nil }
            }
        }
        .footer {
            if now == nil {
                WideButton("Continue") {
                    action.run {
                        let phrase = words.joined(separator: " ")
                        try await vault.core.check(phrase: phrase)
                        try await done(phrase)
                    }
                }
                .disabled(words.contains(""))
            } else {
                HStack(spacing: 0) {
                    ForEach(suggestions, id: \.self) { word in
                        Button { pick(word) } label: { Text(word).frame(maxWidth: .infinity).frame(height: 40).contentShape(.rect) }.buttonStyle(.plain)
                    }
                }
                .frame(height: 40)
            }
        }
        .acting(action)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("\(words.count)") { ForEach([12, 15, 18, 21, 24], id: \.self) { count in Button("\(count) Words") { resize(count) } } }.accessibilityLabel("\(words.count) Words")
            }
        }
        .onAppear {
            if known.isEmpty { action.run { known = try await vault.core.words() } }
        }
    }

    /// A space ends a word, and a pasted phrase fills the grid.
    private func type(_ text: String, _ at: Int) {
        let parts = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        if parts.count > 1 {
            if let count = [12, 15, 18, 21, 24].first(where: { $0 >= at + parts.count }), count > words.count { resize(count) }
            for (offset, part) in parts.enumerated() where at + offset < words.count { words[at + offset] = part }
            now = nil
        } else if at < words.count {
            words[at] = parts.first ?? ""
            if text.last?.isWhitespace == true, !parts.isEmpty { now = at + 1 < words.count ? at + 1 : nil }
        }
    }

    private func pick(_ word: String) {
        guard let at = now else { return }
        words[at] = word
        now = at + 1 < words.count ? at + 1 : nil
    }

    private func resize(_ count: Int) { words = Array((words + Array(repeating: "", count: 24)).prefix(count)) }
}

// MARK: Join

/// Waits to be let in.
private struct JoinPage: View {
    /// Nil to go on with what was not done when the app closed.
    let link: String?
    @Environment(Vault.self) private var vault
    @State private var fingerprint = ""
    @State private var progress: Progress?
    @State private var problem = ""
    /// Got from the vault, until they are kept.
    @State private var keys: String?
    @State private var action = Action()

    var body: some View {
        VStack(spacing: 24) {
            if problem.isEmpty { Seal(side: 62) }
            if let progress {
                Text("Getting Your Vault").font(.title3.weight(.semibold))
                ProgressBar(share: progress.share).frame(width: 200)
                Text(progress.text).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            } else if !problem.isEmpty { Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center) } else if !fingerprint.isEmpty {
                Text(keys == nil ? "Approve on Your Mac" : "Approved").font(.title3.weight(.semibold))
                Text(fingerprint).font(.body.monospaced()).foregroundStyle(.secondary).accessibilityLabel("Fingerprint \(fingerprint)")
            }
            if keys == nil, !vault.now.problem.isEmpty { Text(vault.now.problem).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 24)
        .footer {
            if keys != nil { WideButton("Try Again") { action.run(finish) } } else if !problem.isEmpty { WideButton("Try Again") { Task { await join() } } }
        }
        .acting(action)
        .navigationTitle(progress == nil ? "Join a Vault" : "").navigationBarTitleDisplayMode(.inline)
        // SwiftUI may build the page once more while the vault takes its place.
        .task { if vault.status?.stage != .ready { await join() } }
        .onDisappear { vault.isSettling = false }
    }

    private func join() async {
        problem = ""
        vault.isSettling = true
        do {
            // First, because the vault gives its keys only once.
            try await Keys.turnOn()
            fingerprint = if let link { try await vault.core.startJoining(link: link, name: UIDevice.current.name) } else { vault.status?.fingerprint ?? "" }
        } catch { return problem = error.localizedDescription }
        while !Task.isCancelled {
            do {
                let reply = try await vault.core.pollJoining()
                progress = reply.progress
                if reply.isDone {
                    keys = reply.keys
                    return action.run(finish)
                }
            } catch { return problem = error.localizedDescription }
            try? await Task.sleep(for: .seconds(progress == nil ? 1 : 0.3))
        }
    }

    private func finish() async throws {
        if let keys { try await vault.keys.keep(keys) }
        vault.isSettling = false
        await vault.refresh()
    }
}

struct QRCode: View {
    let text: String

    var body: some View {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        let image = filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
        return Group { if let image { Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit() } }
            .accessibilityElement().accessibilityLabel("QR code")
    }
}
