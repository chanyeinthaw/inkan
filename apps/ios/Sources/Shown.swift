import SwiftUI

/// What the app shows of the vault. An action changes it at once, as it will be when the work behind it is done.
struct Shown {
    var entries: [Entry] = []
    var requests = Requests()
    var devices: [Device] = []

    mutating func entry(_ id: String, _ change: (inout Entry) -> Void) {
        guard let at = entries.firstIndex(where: { $0.id == id }) else { return }
        change(&entries[at])
        entries[at].changedAt = .now
        entries[at].isUnsent = true
    }

    mutating func device(_ id: String, _ change: (inout Device) -> Void) {
        if let at = devices.firstIndex(where: { $0.id == id }) { change(&devices[at]) }
    }

    /// Moves a request from those that wait to where it belongs once it is answered.
    mutating func answer(_ id: String, _ state: Request.State, hours: Int = 0, members: [String]? = nil) {
        guard let at = requests.waiting.firstIndex(where: { $0.id == id }) else { return }
        var request = requests.waiting.remove(at: at)
        (request.state, request.answeredAt, request.hours) = (state, .now, hours)
        if let members {
            request.members = members
            request.reads = request.reads?.filter { members.contains($0.entry) }
        }
        if state == .approved, hours > 0 {
            request.until = .now.addingTimeInterval(Double(hours) * 3600)
            requests.sessions.insert(request, at: 0)
        } else { requests.past.insert(request, at: 0) }
    }

    mutating func revoke(_ id: String) {
        guard let at = requests.sessions.firstIndex(where: { $0.id == id }) else { return }
        var request = requests.sessions.remove(at: at)
        (request.state, request.until, request.answeredAt) = (.revoked, nil, .now)
        requests.past.insert(request, at: 0)
    }

    mutating func remove(device id: String) {
        // The server of a Mac goes with it.
        let twin = devices.first { $0.id == id && $0.kind == .mac }?.twin
        devices.removeAll { $0.id == id || $0.id == twin }
    }

    mutating func promote(_ id: String, url: String) {
        for at in devices.indices {
            if devices[at].id == id { (devices[at].isPrimary, devices[at].url) = (true, url) } else if devices[at].isPrimary { (devices[at].isPrimary, devices[at].url) = (false, nil) }
        }
    }
}
