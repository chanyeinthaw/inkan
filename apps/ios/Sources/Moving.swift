import SwiftUI
import UniformTypeIdentifiers

extension URL {
    /// A copy in the app's own folder of a file that was chosen elsewhere, which the core can read.
    func imported() throws -> URL {
        let isScoped = startAccessingSecurityScopedResource()
        defer { if isScoped { stopAccessingSecurityScopedResource() } }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: lastPathComponent)
        try FileManager.default.copyItem(at: self, to: copy)
        return copy
    }
}

/// A copy that `imported` made, which goes once nothing holds this anymore. A page that disappears may come back.
private nonisolated final class Temporary: Hashable, Sendable {
    let url: URL

    init(_ url: URL) { self.url = url }
    deinit { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    static func == (one: Temporary, other: Temporary) -> Bool { one === other }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

// MARK: Import

struct ImportPage: View {
    private struct Chosen: Hashable { let file: Temporary, preview: ImportPreview }

    @Environment(Vault.self) private var vault
    @State private var programs: [ImportProgram] = []
    @State private var shown: ImportProgram?
    @State private var isChoosing = false
    @State private var chosen: Chosen?
    @State private var action = Action()

    var body: some View {
        CardPage {
            LazyVGrid(columns: [GridItem(spacing: 10), GridItem()], spacing: 10) {
                ForEach(programs) { program in
                    Button { shown = program } label: {
                        HStack(spacing: 10) {
                            ProgramTile(program: program)
                            Text(program.title).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .padding(12).outlined(18).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            WideButton("Choose File") { isChoosing = true }
        }
        .onPage()
        .navigationTitle("Import")
        .acting(action)
        .task { programs = (try? await vault.core.programs()) ?? [] }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.item]) { result in
            action.run {
                let file = Temporary(try result.get().imported())
                chosen = Chosen(file: file, preview: try await vault.core.readImport(file.url))
            }
        }
        .sheet(item: $shown) { StepsSheet(program: $0) }
        .navigationDestination(item: $chosen) { chosen in
            ImportPreviewPage(file: chosen.file, preview: chosen.preview, title: programs.first { $0.id == chosen.preview.app }?.title ?? chosen.preview.app)
        }
    }
}

private struct ProgramTile: View {
    let program: ImportProgram

    private static let colors: [String: UInt32] = ["bitwarden": 0x175DDC, "1password": 0x0572EC, "lastpass": 0xD32D27, "dashlane": 0x0E353D, "proton-pass": 0x6D4AFF, "keepass": 0x4D7F2A, "chrome": 0xE8A33D, "safari": 0x3B9BE8]

    var body: some View {
        let color = Self.colors[program.id] ?? 0x777777
        Text(program.title.prefix(1)).font(.subheadline.weight(.semibold)).foregroundStyle(.white).frame(width: 30, height: 30)
            .background(Color(red: Double(color >> 16 & 255) / 255, green: Double(color >> 8 & 255) / 255, blue: Double(color & 255) / 255), in: .rect(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

/// How to get an export out of a program.
private struct StepsSheet: View {
    let program: ImportProgram

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) { ProgramTile(program: program); Text(program.title).font(.title3.weight(.semibold)) }
            Card {
                ForEach(Array(program.steps.enumerated()), id: \.offset) { at, step in
                    HStack(spacing: 12) {
                        Text("\(at + 1)").monospacedDigit().foregroundStyle(.secondary)
                        Text(step)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 13)
                }
            }
        }
        .padding(20).frame(maxHeight: .infinity, alignment: .top).background(Color.page)
        .presentationDetents([.medium])
    }
}

/// What an export adds, before it does.
private struct ImportPreviewPage: View {
    let file: Temporary
    let preview: ImportPreview
    let title: String
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var dismiss
    @State private var added: Imported?
    @State private var action = Action()

    var body: some View {
        CardPage {
            if let added {
                Card {
                    Line("Imported", added.ids.count.formatted())
                    Line("Tagged", added.tag)
                }
                Text("The export file has every password in plain text. Delete it in Files.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14)
            } else {
                Card {
                    count("Logins", preview.logins)
                    count("Cards", preview.cards)
                    count("Secrets", preview.secrets)
                    count("Notes", preview.notes)
                    count("Files", preview.files)
                }
                if preview.already > 0 || !preview.left.isEmpty {
                    Card {
                        if preview.already > 0 { Line("Already there", "\(preview.already) skipped") }
                        ForEach(preview.left, id: \.self) { Line($0.what, $0.isKept ? "\($0.count) as \($0.count == 1 ? "a note" : "notes")" : "\($0.count) not imported") }
                    }
                }
            }
        }
        .footer {
            if let added {
                WideButton("Done") { dismiss() }
                WideButton("Undo Import", look: .quiet) {
                    action.run {
                        try await vault.change { try await $0.undoImport(added.ids) }
                        dismiss()
                    }
                }
            } else {
                WideButton(action.isBusy ? "Importing…" : preview.total == 0 ? "Nothing to Import" : "Import \(preview.total)") {
                    action.run { try await vault.change { added = try await $0.addImport(file.url) } }
                }
                .disabled(preview.total == 0)
            }
        }
        .onPage()
        .acting(action)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(action.isBusy)
    }

    @ViewBuilder private func count(_ name: String, _ number: Int) -> some View { if number > 0 { Line(name, number.formatted()) } }
}

// MARK: Backup

/// The folder for a backup every week. iOS lets the app back in by a bookmark.
enum WeeklyFolder {
    private static let key = "backup-folder"

    static var url: URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var isStale = false
        return try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
    }

    static func choose(_ url: URL?) throws {
        guard let url else { return UserDefaults.standard.removeObject(forKey: key) }
        guard url.startAccessingSecurityScopedResource() else { throw CoreError(message: "This folder cannot be used") }
        defer { url.stopAccessingSecurityScopedResource() }
        UserDefaults.standard.set(try url.bookmarkData(), forKey: key)
    }

    /// Saves one there when the last is a week old.
    static func save(_ core: Core) async throws {
        guard let url else { return }
        guard url.startAccessingSecurityScopedResource() else { throw CoreError(message: "The backup folder is gone") }
        defer { url.stopAccessingSecurityScopedResource() }
        _ = try await core.weeklyBackup(in: url)
    }
}

struct BackupPage: View {
    private struct Opened: Hashable { let file: Temporary, info: BackupInfo, phrase: String }

    @Environment(Vault.self) private var vault
    @State private var last: Date?
    @State private var folder = WeeklyFolder.url
    @State private var isChoosingFolder = false
    @State private var isChoosingFile = false
    /// A backup that was saved here, until the owner chose its place.
    @State private var saved: URL?
    /// One that needs another phrase.
    @State private var locked: Temporary?
    @State private var opened: Opened?
    @State private var action = Action()

    var body: some View {
        CardPage {
            Card {
                Line("Last one", last?.formatted(.relative(presentation: .named)) ?? "Never")
                Line("Opens with", "Your recovery phrase")
            }
            Card {
                Toggle("Every week", isOn: Binding { folder != nil } set: { if $0 { isChoosingFolder = true } else { try? WeeklyFolder.choose(nil); folder = nil } })
                    .tint(.green).padding(.horizontal, 16).padding(.vertical, 9)
                if let folder {
                    Button { isChoosingFolder = true } label: { Line("Folder", folder.lastPathComponent) }.buttonStyle(.plain)
                }
            }
            // Two importers on one view would leave only the last one working.
            .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
                action.run {
                    try WeeklyFolder.choose(result.get())
                    folder = WeeklyFolder.url
                    try await WeeklyFolder.save(vault.core)
                    await look()
                }
            }
        }
        .footer {
            WideButton(action.isBusy ? "Saving…" : "Save a Copy") {
                action.run {
                    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let file = folder.appending(path: "Inkan \(Date.now.formatted(.iso8601.year().month().day())).inkan")
                    let done = try await vault.core.saveBackup(to: file)
                    saved = file
                    await look()
                    if done.missing > 0 { throw CoreError(message: "\(done.missing) files are only on other devices. The backup does not have them") }
                }
            }
            WideButton("Restore", look: .quiet) { isChoosingFile = true }
                .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.item]) { result in
                    action.run {
                        let file = Temporary(try result.get().imported())
                        let info = try await vault.core.readBackup(file.url, keys: vault.keys.open("Read the backup"))
                        if info.isOpen { opened = Opened(file: file, info: info, phrase: "") } else { locked = file }
                    }
                }
                .disabled(!vault.keys.isHere)
        }
        .onPage()
        .navigationTitle("Backup")
        .acting(action)
        .task { await look() }
        .fileMover(isPresented: Binding { saved != nil } set: { if !$0 { saved = nil } }, file: saved) { result in
            if case .failure(let error) = result { action.problem = error.localizedDescription }
        }
        .navigationDestination(item: $opened) { RestorePage(file: $0.file, info: $0.info, phrase: $0.phrase) }
        .navigationDestination(item: $locked) { file in
            TypePhrasePage(title: "Its Recovery Phrase") { phrase in
                let info = try await vault.core.readBackup(file.url, keys: "", phrase: phrase)
                guard info.isOpen else { throw CoreError(message: "This phrase does not open the backup") }
                locked = nil
                opened = Opened(file: file, info: info, phrase: phrase)
            }
            .onPage()
        }
    }

    private func look() async { last = try? await vault.core.weeklyBackup(in: nil) }
}

/// What a backup brings back, before it does.
private struct RestorePage: View {
    let file: Temporary
    let info: BackupInfo
    let phrase: String
    @Environment(Vault.self) private var vault
    @Environment(\.dismiss) private var dismiss
    @State private var action = Action()

    var body: some View {
        CardPage {
            Card {
                if info.at.timeIntervalSince1970 > 0 { Line("Saved", info.at.formatted(date: .abbreviated, time: .shortened)) }
                Line("From", info.isSame ? "This vault" : "Another vault")
                Line("Entries", info.entries.formatted())
            }
            Card {
                Line(info.isSame ? "Deleted since then" : "Not in this vault", info.gone == 1 ? "1 comes back" : "\(info.gone) come back")
                if info.changed > 0 { Line("Changed since then", info.changed == 1 ? "1 stays as it is" : "\(info.changed) stay as they are") }
            }
        }
        .footer {
            WideButton(info.gone == 0 ? "Nothing to Bring Back" : "Bring Back \(info.gone)") {
                action.run {
                    try await vault.change("Restore the backup") { try await $0.restoreBackup(file.url, keys: $1, phrase: phrase) }
                    dismiss()
                }
            }
            .disabled(info.gone == 0)
        }
        .onPage()
        .acting(action)
        .navigationTitle("Restore").navigationBarTitleDisplayMode(.inline)
    }
}
