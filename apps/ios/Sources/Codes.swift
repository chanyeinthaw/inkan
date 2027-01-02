import SwiftUI

/// One-time codes of all logins. Face ID opens them once, and they hide again when the owner leaves or is idle. What makes
/// them is only here, in memory.
struct CodesPlace: View {
    /// A code and when the next one comes.
    private struct Running { let code: Code, until: Date }

    @Environment(Vault.self) private var vault
    @State private var addresses: [String: String] = [:]
    @State private var running: [String: Running] = [:]
    @State private var now = Date.now
    @State private var search = ""
    @State private var copied: String?
    @State private var copies = 0
    /// Counts what the owner does, to know when they are idle.
    @State private var touches = 0
    /// The entry that just got a code, which the website asks for next.
    @State private var fresh: String?
    @State private var isAdding = false
    @State private var action = Action()

    private static let idle = Duration.seconds(60)

    private var entries: [Entry] { vault.entries.found(search).filter { $0.has("otp") && $0.secrets.contains("otp") } }
    private var isOpen: Bool { !addresses.isEmpty }

    var body: some View {
        Pages(place: .codes) {
            let entries = entries, top = entries.filter { $0.id == fresh }, rest = entries.filter { $0.id != fresh }
            List {
                ForEach(top) { row($0).cardRow() }
                if !top.isEmpty { Color.clear.frame(height: 12).bareRow() }
                ForEach(rest) { row($0).cardRow($0, of: rest) }
            }
            .cardList()
            .scrollDismissesKeyboard(.immediately)
            .onScrollPhaseChange { _, _ in touches += 1 }
            .overlay { if entries.isEmpty { empty } }
            .background(Color.page.ignoresSafeArea())
            .dock {
                if vault.keys.isHere, entries.contains(where: { addresses[$0.id] == nil }) { WideButton("Show Codes", icon: "face", action: open).padding(.horizontal, 16).padding(.bottom, 10) }
                SearchField(text: $search)
            }
            .navigationTitle("Codes")
            .toolbar { if vault.keys.isHere { ToolbarItem(placement: .primaryAction) { IconButton("Add Code", "scan") { isAdding = true } } } }
        }
        .sheet(isPresented: $isAdding) { AddCode { id, address in show(id, address) } }
        .acting(action)
        .sensoryFeedback(.success, trigger: copies)
        .onAppear { if vault.keys.isHere, !isOpen, !entries.isEmpty { open() } }
        .onDisappear(perform: hide)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in if !Keys.isAsking { hide() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in hide() }
        // What was still being read meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in hide() }
        .onChange(of: search) { touches += 1 }
        .task(id: isOpen) { await run() }
        .task(id: touches) {
            try? await Task.sleep(for: Self.idle)
            if !Task.isCancelled, !isAdding { hide() }
        }
        .task(id: copies) {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = nil }
        }
    }

    private func row(_ entry: Entry) -> some View {
        Button { copy(entry) } label: {
            HStack(spacing: 0) {
                EntryRow(entry: entry).layoutPriority(-1)
                if let code = running[entry.id] {
                    HStack(spacing: 12) {
                        Text(copied == entry.id ? "Copied" : code.code.text)
                            .font(copied == entry.id ? .subheadline : .title3.monospaced().weight(.semibold)).foregroundStyle(copied == entry.id ? .secondary : .primary)
                        CountdownRing(left: code.until.timeIntervalSince(now), of: code.code.period)
                    }
                } else { Text("••• •••").foregroundStyle(.tertiary).accessibilityLabel("Hidden") }
            }
            .lineLimit(1).padding(.trailing, 16).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { NavigationLink("Show Login", value: Navigator.Page.entry(entry.id)) }
    }

    @ViewBuilder private var empty: some View {
        if !search.isEmpty { EmptyPage("No “\(search)”", "search") } else {
            EmptyPage(title: "No Codes", icon: "codes") { if vault.keys.isHere { WideButton("Add Code", icon: "scan", fits: true) { isAdding = true } } }
        }
    }

    private func open() {
        action.run {
            let all = try await vault.core.codes(keys: vault.keys.open("Show Codes"))
            addresses = Dictionary(all.map { ($0.entry, $0.address) }) { $1 }
            touches += 1
        }
    }

    private func hide() { (addresses, running, fresh) = ([:], [:], nil) }

    private func show(_ id: String, _ address: String) {
        addresses[id] = address
        running[id] = nil
        fresh = id
        search = ""
        touches += 1
    }

    private func copy(_ entry: Entry) {
        guard let code = running[entry.id] else { return open() }
        copyText(code.code.code)
        (copied, copies, touches) = (entry.id, copies + 1, touches + 1)
        Task { try? await vault.core.copiedCode(entry.id) }
    }

    /// Keeps the codes going, and asks for another only when one has ended.
    private func run() async {
        while !Task.isCancelled, isOpen {
            now = .now
            for (id, address) in addresses where (running[id]?.until ?? .distantPast) <= now {
                // One that cannot be read stays hidden. Its login says what is wrong with it.
                guard let code = try? await vault.core.code(address), addresses[id] == address else { continue }
                running[id] = Running(code: code, until: now.addingTimeInterval(Double(code.secondsLeft)))
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

/// How much of its time a code has left. It moves once a second.
private struct CountdownRing: View {
    let left: TimeInterval
    let of: Int

    var body: some View {
        ZStack {
            Circle().stroke(Color.fill, lineWidth: 3)
            Circle().trim(from: 0, to: min(max(left / Double(of), 0), 1)).stroke(.primary, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: 20, height: 20)
        .accessibilityElement().accessibilityLabel("\(Int(max(left, 0))) seconds left")
    }
}

/// Scans a code, and then asks which login gets it.
private struct AddCode: View {
    private struct Scanned { let address: String, code: Code }

    let added: (String, String) -> Void
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var scanned: Scanned?

    var body: some View {
        if let scanned { CodeLogins(address: scanned.address, first: scanned.code) { added($0, scanned.address); close() } } else {
            ScanSheet(stays: true) { text in
                let address = try codeAddress(text)
                scanned = Scanned(address: address, code: try await vault.core.code(address))
            }
        }
    }
}

/// The logins that can take a scanned code: those that fit it first, then all others.
private struct CodeLogins: View {
    let address: String
    let added: (String) -> Void
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var close
    @State private var code: Code
    @State private var search = ""
    @State private var replacing: Entry?
    @State private var isMaking = false
    @State private var action = Action()

    init(address: String, first: Code, added: @escaping (String) -> Void) {
        self.address = address
        self.added = added
        _code = State(initialValue: first)
    }

    var body: some View {
        NavigationStack {
            let all = vault.entries.found(search).filter { $0.kind == .login }
            let matches = search.isEmpty ? all.filter(fits).sorted { isSame($0) && !isSame($1) } : []
            let others = all.filter { entry in !matches.contains { $0.id == entry.id } }
            List {
                scanned.bareRow()
                if !matches.isEmpty {
                    CardHeading("Matches")
                    ForEach(matches) { row($0).cardRow($0, of: matches) }
                }
                if !others.isEmpty {
                    CardHeading("Logins")
                    ForEach(others) { row($0).cardRow($0, of: others) }
                }
                if all.isEmpty {
                    EmptyPage(title: search.isEmpty ? "No Logins" : "No “\(search)”", icon: search.isEmpty ? "globe" : "search") { WideButton("New Login", icon: "plus", fits: true) { isMaking = true } }
                        .padding(.top, 40).bareRow()
                }
            }
            .cardList().background(Color.page.ignoresSafeArea())
            .searchable(text: $search)
            .navigationTitle("Add Code").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { IconButton("Cancel", "x") { close() } }
                ToolbarItem(placement: .primaryAction) { IconButton("New Login", "plus") { isMaking = true } }
            }
            .acting(action)
            .alert("Replace the code of \(replacing?.title ?? "")?", isPresented: .init { replacing != nil } set: { if !$0 { replacing = nil } }, presenting: replacing) { entry in
                Button("Cancel", role: .cancel) {}
                Button("Replace") { add(to: entry) }
            }
            .sheet(isPresented: $isMaking) { EntryForm(kind: .login, fields: ["title": code.issuer, "username": code.account, "otp": address], saved: added) }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if let next = try? await vault.core.code(address) { code = next }
            }
        }
    }

    private var scanned: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                let names = [code.issuer, code.account].filter { !$0.isEmpty }
                Text(names.first ?? "Code").font(.body.weight(.semibold))
                if names.count > 1 { Text(names[1]).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            Text(code.text).font(.title3.monospaced().weight(.semibold)).layoutPriority(1)
            CountdownRing(left: Double(code.secondsLeft), of: code.period)
        }
        .lineLimit(1).padding(.horizontal, 16).frame(minHeight: 66).background(Color.fill.opacity(0.6), in: .rect(cornerRadius: 22))
    }

    private func row(_ entry: Entry) -> some View {
        let hasCode = entry.secrets.contains("otp")
        return Button { if hasCode { replacing = entry } else { add(to: entry) } } label: {
            HStack(spacing: 0) {
                EntryRow(entry: entry)
                if hasCode { Icon(name: "codes", side: 20).foregroundStyle(.secondary).padding(.trailing, 16).accessibilityElement().accessibilityLabel("Has a code") }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func add(to entry: Entry) {
        action.run {
            try await vault.change { _ = try await $0.save(id: entry.id, fields: [Value(name: "otp", value: address)]) }
            added(entry.id)
        }
    }

    private func isSame(_ entry: Entry) -> Bool { !code.account.isEmpty && entry.username.localizedCaseInsensitiveCompare(code.account) == .orderedSame }

    /// Whether its name or website is that of the website which made the code.
    private func fits(_ entry: Entry) -> Bool {
        func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let issuer = plain(code.issuer), title = plain(entry.title)
        guard issuer.count > 1 else { return isSame(entry) }
        return title.contains(issuer) || title.count > 2 && issuer.contains(title) || (entry.siteHost ?? "").split(separator: ".").contains { plain(String($0)) == issuer }
    }
}
