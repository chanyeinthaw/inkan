import CoreImage.CIFilterBuiltins
import SwiftUI

/// The app before it has a vault.
struct Setup: View {
    private enum Way: Hashable { case create, recover, join, invited(String), goOn }

    @Environment(Vault.self) private var vault
    @State private var path: [Way] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 20) {
                Seal(side: 104)
                Text("Inkan").font(.largeTitle.weight(.semibold))
            }
            .padding(.bottom, 60)
            .footer {
                WideButton("Create Vault") { path = [.create] }
                WideButton("Join a Vault", look: .quiet) { path = [.join] }
                WideButton("Recover", look: .link) { path = [.recover] }
            }
            .navigationDestination(for: Way.self) { way in
                switch way {
                case .create: ServerPage(needsCode: true) { url, code in
                    PhrasePage { phrase in try await start { try await vault.core.create(url: url, code: code, phrase: phrase, name: UIDevice.current.name) } }
                }
                case .recover: ServerPage { url, _ in
                    TypePhrasePage(title: "Recover") { phrase in try await start { try await vault.core.recover(url: url, phrase: phrase, name: UIDevice.current.name) } }
                }
                case .join: ServerPage(takesInvite: true) { url, _ in JoinPage(url: url) }
                case .invited(let link): JoinPage(url: link)
                case .goOn: JoinPage(url: nil)
                }
            }
        }
        .onChange(of: vault.invite, initial: true) {
            guard let link = vault.invite else { return }
            vault.invite = nil
            path = [.invited(link)]
        }
        .onAppear { if path.isEmpty, vault.status?.stage == .joining { path = [vault.status?.isLetIn == true ? .goOn : .join] } }
    }

    /// Asks for Face ID first, so that a vault is only made when its keys can be kept.
    private func start(_ make: () async throws -> String) async throws {
        try await Keys.turnOn()
        try await vault.keys.keep(make())
        await vault.refresh()
    }
}

private struct ServerPage<Next: View>: View {
    var needsCode = false
    /// Scanning another device's code takes the place of an address.
    var takesInvite = false
    @ViewBuilder let next: (_ url: String, _ code: String) -> Next
    @Environment(Vault.self) private var vault
    @State private var url = ""
    @State private var code = ""
    @State private var isScanning = false
    @State private var hasScanned = false
    @State private var goesOn = false

    var body: some View {
        CardPage {
            Card {
                FieldLine(label: "Address", text: $url, prompt: "vault.example.com", keyboard: .URL)
                if needsCode { FieldLine(label: "Setup code", text: $code, prompt: "K7QX-M2PD", keyboard: .asciiCapable, caps: .characters, isMono: true) }
            }
        }
        .footer { WideButton("Continue") { goesOn = true }.disabled(url.isEmpty || needsCode && code.isEmpty) }
        .navigationTitle("Server").navigationBarTitleDisplayMode(.inline)
        .toolbar { if needsCode || takesInvite { ToolbarItem(placement: .primaryAction) { IconButton("Scan", "scan") { isScanning = true } } } }
        .sheet(isPresented: $isScanning) {
            ScanSheet { text in
                if takesInvite {
                    guard isInvite(text) else { throw CoreError(message: "That is not a code to join a vault") }
                    return vault.invite = text
                }
                guard var parts = URLComponents(string: text), parts.host != nil, let found = parts.fragment else { throw CoreError(message: "That is not a setup code") }
                parts.fragment = nil
                (url, code) = (parts.string ?? "", found)
            }
        }
        .navigationDestination(isPresented: $goesOn) { next(address(url), code.trimmingCharacters(in: .whitespaces)) }
        .onAppear {
            if url.isEmpty { url = vault.status?.url ?? "" }
            // The code is the way that needs no typing.
            if takesInvite, !hasScanned { (isScanning, hasScanned) = (true, true) }
        }
    }
}

// MARK: Phrase

/// Shows a new phrase, then checks that it was written down. `done` gets the phrase.
struct PhrasePage: View {
    let done: (String) async throws -> Void
    @Environment(Vault.self) private var vault
    @State private var words: [String] = []
    @State private var action = Action()
    @State private var isChecking = false
    @State private var isTyping = false

    var body: some View {
        ScrollView { WordGrid(count: words.count) { Text(words[$0]).fontWeight(.medium) } }
            .footer {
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
        let asked = Array(words.indices.shuffled().prefix(3)).sorted()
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

/// Waits to be let in. Without an invite it shows the link that a device in the vault scans.
private struct JoinPage: View {
    /// An address or an invite. Nil to go on with a vault that was on its way when the app closed.
    let url: String?
    @Environment(Vault.self) private var vault
    @State private var joining: Joining?
    @State private var progress: Progress?
    @State private var isStuck = false
    @State private var problem = ""
    @State private var copies = 0
    /// Got from the vault, and kept once Face ID is on.
    @State private var keys: String?
    @State private var action = Action()
    /// Counts how often the owner had it try again.
    @State private var turn = 0

    var body: some View {
        VStack(spacing: 24) {
            if let progress {
                Seal(side: 62)
                Text(isStuck ? "Connection Lost" : "Getting Your Vault").font(.title3.weight(.semibold))
                ProgressBar(share: progress.share).frame(width: 200)
                Text(progress.text).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            } else if let joining, let url, isInvite(url) {
                Seal(side: 62)
                Text(keys == nil ? "Approve on Your Mac" : "Approved").font(.title3.weight(.semibold))
                Text(joining.fingerprint).font(.body.monospaced()).foregroundStyle(.secondary).accessibilityLabel("Key \(joining.fingerprint)")
            } else if let joining {
                QRCode(text: joining.link).frame(width: 232, height: 232).padding(16)
                    .background(.white, in: .rect(cornerRadius: 20)).overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.edge, lineWidth: .hairline) }
                Text("Scan with Inkan").font(.title3.weight(.semibold))
                Text(joining.fingerprint).font(.body.monospaced()).foregroundStyle(.secondary).accessibilityLabel("Key \(joining.fingerprint)")
            } else if joining == nil, !problem.isEmpty, let host = tailnetHost(url) {
                Text("Cannot Reach Your Mac").font(.title3.weight(.semibold))
                Card {
                    Line("Address", host)
                    Line("Needs", "Tailscale")
                }
            } else if !problem.isEmpty { Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
        .padding(.horizontal, 24)
        .footer {
            if keys != nil { WideButton("Turn On Face ID", icon: "face") { action.run(finish) } } else if progress != nil {
                if isStuck { WideButton("Try Again") { isStuck = false; turn += 1 } }
            } else if let joining, !isInvite(url ?? "") {
                WideButton("Copy Link", icon: "link", look: .quiet) {
                    // Not only for this iPhone, because the link is for another device.
                    UIPasteboard.general.string = joining.link
                    copies += 1
                }
                .sensoryFeedback(.success, trigger: copies)
            } else if joining == nil, !problem.isEmpty {
                if tailnetHost(url) != nil { WideButton("Open Tailscale", action: openTailscale) }
                WideButton("Try Again", look: tailnetHost(url) == nil ? .main : .link) { Task { await start() } }
            }
        }
        .acting(action)
        .navigationTitle(progress == nil ? "Join a Vault" : "").navigationBarTitleDisplayMode(.inline)
        // SwiftUI may build the page once more while the vault takes its place.
        .task { if vault.status?.stage != .ready { await start() } }
        .task(id: Turn(joining: joining, turn: turn)) { await poll() }
    }

    private struct Turn: Equatable { let joining: Joining?, turn: Int }

    private func start() async {
        problem = ""
        guard let url else { return progress = Progress(done: 0, total: 0) }
        do { joining = try await vault.core.startJoining(url: url, name: UIDevice.current.name) } catch { problem = error.localizedDescription }
    }

    private func poll() async {
        guard joining != nil || url == nil else { return }
        while !Task.isCancelled {
            do {
                let reply = try await vault.core.pollJoining()
                if reply.isDone {
                    progress = nil
                    keys = reply.keys
                    if keys == nil { await vault.refresh() } else { action.run(finish) }
                    return
                }
                isStuck = false
                if let now = reply.progress {
                    progress = now
                    continue
                }
            } catch { isStuck = progress != nil }
            // Offline for a moment is no reason to stop.
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func finish() async throws {
        guard let keys else { return }
        try await Keys.turnOn()
        try await vault.keys.keep(keys)
        await vault.refresh()
    }
}

private struct QRCode: View {
    let text: String

    var body: some View {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        let image = filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
        return Group { if let image { Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit() } }
            .accessibilityElement().accessibilityLabel("QR code")
    }
}
