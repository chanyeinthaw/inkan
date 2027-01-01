import SwiftUI
import UniformTypeIdentifiers

/// The vault as the app shows it.
@Observable
final class Vault {
    /// What a scanned or opened link asks for.
    enum Asked: Identifiable {
        case request(Request), join(link: String, Newcomer)

        var id: String {
            switch self {
            case .request(let request): request.id
            case .join(let link, _): link
            }
        }
    }

    let core: Core
    let keys: Keys
    private(set) var status: Status?
    private(set) var entries: [Entry] = []
    private(set) var requests = Requests()
    private(set) var devices: [Device] = []
    /// Why the vault could not be read.
    private(set) var problem = ""
    /// How far it is with many changes, after this iPhone was away for a while.
    private(set) var progress: Progress?
    private(set) var isOffline = false
    var unsent: Int { entries.count { $0.isUnsent } }
    var asked: Asked?
    private var waiting: Task<Void, any Error>?
    /// Opening a link.
    let linkAction = Action()

    init(core: Core) {
        self.core = core
        keys = Keys(core)
    }

    func refresh() async {
        do {
            let status = try await core.status()
            if status.stage == .ready {
                entries = try await core.entries()
                devices = try await core.devices()
            }
            self.status = status
            problem = ""
        } catch { problem = error.localizedDescription }
    }

    private func refreshRequests() async {
        // Offline, what is known stays.
        if let fresh = try? await core.requests(), fresh != requests { withAnimation(.snappy) { requests = fresh } }
    }

    /// Waits for the primary to tell of a change. A wait goes on while the app is away, so there is only ever one.
    private func hear() async throws {
        let wait = waiting ?? Task { [core] in _ = try await core.wait() }
        waiting = wait
        defer { waiting = nil }
        try await wait.value
    }

    /// Sends and takes what there is, and learns whether the primary is there.
    func send(_ report: @MainActor (Progress?) -> Void = { _ in }) async {
        do {
            try await core.sync(report)
            isOffline = false
        } catch { isOffline = true }
    }

    /// Keeps up with the primary until the task ends.
    func follow() async {
        defer { progress = nil }
        var hasCaughtUp = false
        while !Task.isCancelled {
            if status?.stage == .ready {
                if !hasCaughtUp {
                    hasCaughtUp = true
                    await send { self.progress = $0 }
                    progress = nil
                    await refresh()
                    Task { [core] in try? await WeeklyFolder.save(core) }
                }
                await refreshRequests()
                do {
                    try await hear()
                    isOffline = false
                } catch {
                    isOffline = true
                    // What was written while the connection was gone goes first.
                    hasCaughtUp = false
                    try? await Task.sleep(for: .seconds(5))
                }
                await refresh()
            } else { try? await Task.sleep(for: .seconds(1)) }
        }
    }

    /// Makes a change and shows it.
    func change(_ work: (Core) async throws -> Void) async throws {
        try await work(core)
        await refresh()
        // Sends it now. Offline, `follow` does that later.
        Task {
            await send()
            await refresh()
        }
        await refreshRequests()
    }

    /// Makes a change that needs Face ID.
    func change(_ reason: String, _ work: (Core, String) async throws -> Void) async throws {
        let keys = try await keys.open(reason)
        try await change { try await work($0, keys) }
    }

    func read(_ entry: String, _ names: [String], version: String? = nil, reason: String) async throws -> [String: String] {
        let values = try await core.read(entry, names, version: version, keys: keys.open(reason))
        return Dictionary(values.map { ($0.name, $0.value) }) { $1 }
    }

    func entry(_ id: String) -> Entry? { entries.first { $0.id == id } }

    /// Opens a link to a request or to join, `https` as the server makes them or `inkan` for this app.
    func open(link: String) async throws {
        guard status?.stage == .ready else { return }
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines).replacing(/^inkan:/, with: "https:")
        switch URL(string: link)?.pathComponents.dropLast().last {
        case "r": asked = .request(try await core.openRequest(link))
        case "j": asked = .join(link: link, try await core.openJoin(link))
        default: throw CoreError(message: "That is not an Inkan link")
        }
    }

    /// Clears what a removed device still holds.
    func startAgain() async throws {
        try await core.forget()
        try keys.forget()
        (entries, devices, requests) = ([], [], Requests())
        await refresh()
    }
}

/// Copies a value for this iPhone only, and for a minute.
func copy(_ text: String) {
    UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(60)])
}
