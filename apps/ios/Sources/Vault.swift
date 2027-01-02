import SwiftUI
import UniformTypeIdentifiers

/// The vault as the app shows it.
@Observable
final class Vault {
    /// What a scanned or opened link asks for.
    enum Asked: Identifiable {
        case request(Request), join(link: String, Newcomer), setUp(url: String, code: String)

        var id: String {
            switch self {
            case .request(let request): request.id
            case .join(let link, _): link
            case .setUp(let url, _): url
            }
        }
    }

    let core: Core
    let keys: Keys
    private(set) var status: Status?
    private(set) var shown = Shown()
    var entries: [Entry] { shown.entries }
    var requests: Requests { shown.requests }
    var devices: [Device] { shown.devices }
    /// What the vault holds, without the actions that are not done yet.
    private var known = Shown()
    private var ahead: [(id: UUID, change: (inout Shown) -> Void)] = []
    /// The last action's work. They go one after the other.
    private var last: Task<Void, Never>?
    /// Why an action that showed already did not work after all.
    var failure = ""
    /// Why the vault could not be read.
    private(set) var problem = ""
    /// How far it is with many changes, after this iPhone was away for a while.
    private(set) var progress: Progress?
    private(set) var isOffline = false
    var unsent: Int { entries.count { $0.isUnsent } }
    var asked: Asked?
    /// The code of another device that this iPhone scanned to join its vault.
    var invite: String?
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
                known.entries = try await core.entries()
                #if INKAN_AUTOFILL
                let entries = known.entries
                Task { await Identities.update(entries) }
                #endif
                known.devices = try await core.devices()
                show()
            }
            self.status = status
            problem = ""
        } catch { problem = error.localizedDescription }
    }

    private func refreshRequests() async {
        // Offline, what is known stays.
        guard let fresh = try? await core.requests(), fresh != known.requests else { return }
        known.requests = fresh
        show()
    }

    /// Draws what the vault holds, and over it what is still being done.
    private func show() {
        var next = known
        for action in ahead { action.change(&next) }
        withAnimation(.snappy) { shown = next }
    }

    /// Shows an action as done and then does it. When that fails, the app goes back and says why.
    func act(_ change: @escaping (inout Shown) -> Void, _ work: @escaping (Core) async throws -> Void) {
        let id = UUID(), before = last
        ahead.append((id, change))
        show()
        // Whoever approves something may put the iPhone away at once.
        let stay = UIApplication.shared.beginBackgroundTask()
        last = Task {
            await before?.value
            do {
                try await work(core)
                change(&known)
            } catch { failure = error.localizedDescription }
            ahead.removeAll { $0.id == id }
            await refresh()
            await send()
            await refresh()
            await refreshRequests()
            UIApplication.shared.endBackgroundTask(stay)
        }
    }

    /// The same for what needs Face ID, which comes first. Returns as soon as the change shows.
    func act(_ reason: String, _ change: @escaping (inout Shown) -> Void, _ work: @escaping (Core, String) async throws -> Void) async throws {
        let keys = try await keys.open(reason)
        act(change) { try await work($0, keys) }
    }

    /// Looks for news now, because someone pulled.
    func pull() async {
        await send()
        await refresh()
        await refreshRequests()
    }

    /// Waits for a meeting point to tell of a change. A wait goes on while the app is away, so there is only ever one.
    private func hear() async throws {
        let wait = waiting ?? Task { [core] in _ = try await core.wait() }
        waiting = wait
        defer { waiting = nil }
        try await wait.value
    }

    /// Sends and takes what there is, and learns whether a meeting point is there.
    func send(_ report: @MainActor (Progress?) -> Void = { _ in }) async {
        do {
            try await core.sync(report)
            isOffline = false
        } catch { isOffline = true }
    }

    /// Keeps up with the meeting points until the task ends.
    func follow() async {
        defer { progress = nil }
        var hasCaughtUp = false
        /// A connection also ends when the iPhone sleeps or changes its network, so the first try after that comes at once.
        var hasFailed = false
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
                    (isOffline, hasFailed) = (false, false)
                } catch {
                    // What was written while the connection was gone goes first.
                    hasCaughtUp = false
                    try? await Task.sleep(for: .seconds(hasFailed ? 5 : 1))
                    hasFailed = true
                }
                await refresh()
            } else { try? await Task.sleep(for: .seconds(1)) }
        }
    }

    /// Makes a change on this iPhone and shows it. The server gets it after that, or later when it cannot be reached.
    func change(_ work: (Core) async throws -> Void) async throws {
        try await work(core)
        await refresh()
        Task {
            await send()
            await refresh()
            await refreshRequests()
        }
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

    /// Opens a link to a request or to join, `https` as the server makes them or `inkan` for this app, or a new computer's
    /// setup code, which is an address with the code behind it.
    func open(link: String) async throws {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines).replacing(/^inkan:/, with: "https:")
        guard status?.stage == .ready else {
            if isInvite(link) { invite = link }
            return
        }
        if let parts = URLComponents(string: link), let host = parts.host, let code = parts.fragment, ["", "/"].contains(parts.path) {
            asked = .setUp(url: address(host + (parts.port.map { ":\($0)" } ?? "")), code: code)
            return
        }
        switch URL(string: link)?.pathComponents.dropLast().last {
        case "i": throw CoreError(message: "This iPhone has a vault already")
        case "r": asked = .request(try await core.openRequest(link))
        case "j": asked = .join(link: link, try await core.openJoin(link))
        default: throw CoreError(message: "That is not an Inkan link")
        }
    }

    /// Clears what a removed device still holds.
    func startAgain() async throws {
        try await core.forget()
        try keys.forget()
        (known, ahead) = (Shown(), [])
        show()
        await refresh()
    }
}

func isInvite(_ link: String) -> Bool { URL(string: link)?.pathComponents.dropLast().last == "i" }

/// Copies a value for this iPhone only, and for a minute.
func copyText(_ text: String) {
    UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(60)])
}
