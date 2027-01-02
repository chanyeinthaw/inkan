import SwiftUI
import UniformTypeIdentifiers

/// The vault as the app shows it.
@Observable
final class Vault {
    /// What lies over the tabs.
    enum Asked: Identifiable {
        case request(Request), guest(Guest), reach, invite

        var id: String {
            switch self {
            case .request(let request): request.id
            case .guest(let guest): guest.id
            case .reach: "reach"
            case .invite: "invite"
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
    private(set) var now = News.Now()
    var standing: Standing { now.standing }
    /// Devices that want to join and were not turned down.
    private(set) var guests: [Guest] = []
    var unsent: Int { entries.count { $0.isUnsent } }
    var asked: Asked?
    /// The link that this iPhone joins a vault with.
    var invite: String?
    /// While the setup still has to keep the keys, the vault does not take its place.
    var isSettling = false
    /// Opening a link.
    let linkAction = Action()
    private var isRunning = false

    init(core: Core) {
        self.core = core
        keys = Keys(core)
    }

    func isOnline(_ device: Device) -> Bool { device.isThis ? standing.isConnected : standing.there.contains(device.id) }
    /// Why nothing gets to the other devices now.
    var note: String? {
        guard status?.relay != nil, relayed > 1 else { return nil }
        if !now.problem.isEmpty { return now.problem }
        return standing.isConnected && standing.there.isEmpty ? "No devices online" : nil
    }

    /// The devices that use the relay themselves.
    var relayed: Int { devices.count { $0.through == nil } }

    func refresh() async {
        guard !isSettling else { return }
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
        guard status?.stage == .ready else { return }
        if let fresh = try? await core.requests(), fresh != known.requests {
            known.requests = fresh
            show()
        }
        guard keys.isHere, let all = try? await core.guests() else { return }
        withAnimation(.snappy) { guests = all }
        // Whoever shows a link waits for this. Anyone else finds the guest in the vault and among the devices.
        if case .invite = asked, let first = all.first { asked = .guest(first) }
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
            show()
            await refresh()
            await refreshRequests()
            Task {
                // The others get it meanwhile.
                try? await Task.sleep(for: .seconds(5))
                UIApplication.shared.endBackgroundTask(stay)
            }
        }
    }

    /// The same for what needs Face ID, which comes first. Returns as soon as the change shows.
    func act(_ reason: String, _ change: @escaping (inout Shown) -> Void, _ work: @escaping (Core, String) async throws -> Void) async throws {
        let keys = try await keys.open(reason)
        act(change) { try await work($0, keys) }
    }

    /// Looks for news now, because someone pulled or opened the app.
    func pull() async {
        try? await core.wake()
        await refresh()
        await refreshRequests()
    }

    /// Says goodbye once the last action reached the others, because iOS stops the app soon after it is put away.
    func rest() async {
        let stay = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(stay) }
        if let last {
            await last.value
            try? await Task.sleep(for: .seconds(5))
        }
        guard UIApplication.shared.applicationState == .background else { return }
        try? await core.rest()
        // The engine does it on its own thread.
        try? await Task.sleep(for: .seconds(1))
    }

    /// Keeps the vault alike with the other devices, and shows what changed, until the app ends.
    func run() async {
        guard !isRunning else { return }
        isRunning = true
        core.follow()
        Task { [core] in try? await WeeklyFolder.save(core) }
        var count = 0
        while true {
            do {
                let news = try await core.news(after: count)
                count = news.count
                guard let next = news.now else { continue }
                let before = now
                now = next
                if next.items != before.items || next.standing != before.standing { await refresh() }
                if next.items != before.items || next.letters != before.letters { await refreshRequests() }
            } catch { try? await Task.sleep(for: .seconds(5)) }
        }
    }

    /// Makes a change on this iPhone and shows it.
    func change(_ work: (Core) async throws -> Void) async throws {
        try await work(core)
        await refresh()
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

    /// Whether a device's place at the relay can be freed. One that is online would take it again at once.
    func canFree(_ device: Device) -> Bool { standing.isConnected && standing.placed.contains(device.id) && !isOnline(device) }

    /// Does not let a device in.
    func refuse(_ guest: Guest) async throws {
        try await core.refuse(guest.device)
        await refreshRequests()
    }

    /// Opens a link to join a vault, `https` as another device shows it or `inkan` for this app.
    func open(link: String) throws {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines).replacing(/^inkan:/, with: "https:")
        guard isInvite(link) else { throw CoreError(message: "That is not an Inkan link") }
        guard status?.stage != .ready else { throw CoreError(message: "This iPhone has a vault already") }
        invite = link
    }

    /// Clears what a removed device still holds.
    func startAgain() async throws {
        try await core.forget()
        try keys.forget()
        (known, ahead, guests, asked) = (Shown(), [], [], nil)
        show()
        await refresh()
    }
}

/// `https://<relay>/i/<room>/<device>#<secrets>`
func isInvite(_ link: String) -> Bool { URL(string: link)?.pathComponents.dropLast(2).last == "i" }

/// Copies a value for this iPhone only, and for a minute.
func copyText(_ text: String) {
    UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(60)])
}
