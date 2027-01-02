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

    /// What connects through a device goes with it.
    mutating func remove(device id: String) { devices.removeAll { $0.id == id || $0.through == id } }
}
