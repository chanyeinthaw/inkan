import Foundation

// The replies of the core, as docs/core.md describes them.

nonisolated enum Stage: String, Codable { case new, joining, ready, removed }
nonisolated enum DeviceKind: String, Codable { case mac, iphone, cli, `extension` }
nonisolated enum EntryKind: String, Codable, CaseIterable {
    case login, secret, key, card, note

    /// A kind from a newer version shows like a secret, because one that is unknown must not hide all others.
    init(from decoder: any Decoder) throws { self = EntryKind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .secret }
}

nonisolated struct Status: Codable, Equatable {
    var stage: Stage
    var device: String? = nil
    var name: String? = nil
    /// Of this iPhone while it joins, which the owner compares.
    var fingerprint: String? = nil
    /// The address of the relay, once the owner chose one.
    var relay: String? = nil
    /// The devices that did not get the new phrase yet.
    var waiting: [String]
    /// Whether the vault holds something that only a newer version can read.
    var hasNewer: Bool
}

nonisolated struct Entry: Codable, Identifiable, Hashable {
    struct Field: Codable, Hashable {
        var name: String
        var open: String?
        var isSealed: Bool
    }

    struct File: Codable, Identifiable, Hashable {
        var id: String
        var name: String
        var size: Int
    }

    var id: String
    var kind: EntryKind
    var title: String
    var key: String
    var username: String
    var hint: String
    var urls: [String]
    var tags: [String]
    var agents: Agents
    var collections: [SecretCollection]?
    var isTrashed: Bool
    /// Whether only this iPhone has its latest changes.
    var isUnsent = false
    var changedAt: Date
    var fields: [Field]
    var files: [File]
    var conflicts: [String]
    var versions: Int
    /// The device that added it, until one that may approve changes it.
    var addedBy: String?

    func has(_ field: String) -> Bool { fields.contains { $0.name == field } }
    /// What a sealed field looks like, which agents may read.
    func format(_ field: String) -> String { fields.first { $0.name == "format:\(field)" }?.open ?? "" }
}

/// What a key file says of itself, as anyone may see it.
nonisolated struct KeyNote: Codable, Hashable {
    static let field = "keyfile"
    /// Such as `SSH, Ed25519`.
    var about: String
    var `public`: String?
    var fingerprint: String?
    /// When a certificate ends.
    var until: Date?

    var text: String { until.map { "\(about), until \($0.formatted(date: .abbreviated, time: .omitted))" } ?? about }
}

extension Entry {
    nonisolated var keyNote: KeyNote? {
        guard let open = fields.first(where: { $0.name == KeyNote.field })?.open else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try? decoder.decode(KeyNote.self, from: Data(open.utf8))
    }
}

/// A passkey of an entry, as anyone may see it.
nonisolated struct Passkey: Hashable, Identifiable {
    static let prefix = "passkey:"
    /// In base64url.
    let id: String
    let rp: String
    let user: String
    var field: String { Self.prefix + id }
}

extension Entry {
    private nonisolated struct Note: Decodable { let rp: String, user: String }

    nonisolated var passkeys: [Passkey] {
        fields.compactMap { field in
            guard field.name.hasPrefix(Passkey.prefix), let note = try? JSONDecoder().decode(Note.self, from: Data((field.open ?? "").utf8)) else { return nil }
            return Passkey(id: String(field.name.dropFirst(Passkey.prefix.count)), rp: note.rp, user: note.user)
        }
    }

    /// The encrypted fields that have a value to read, which files and passkeys do not.
    nonisolated var secrets: [String] { fields.filter { $0.isSealed && !$0.name.hasPrefix("file:") && !$0.name.hasPrefix(Passkey.prefix) }.map(\.name) }
}

/// One time that a device opened an entry.
nonisolated struct Reading: Codable, Hashable, Identifiable {
    enum How: String, Codable { case owner, once, session, unattended }

    var id: String { "\(entry) \(device) \(how) \(at.timeIntervalSince1970)" }
    var entry: String
    var title: String
    var device: String
    var deviceKind: DeviceKind?
    var at: Date
    var how: How
    var fields: [String]
    /// What the device says it was for.
    var command: String
}

nonisolated struct Finding: Codable, Hashable {
    enum Kind: String, Codable, CaseIterable { case reused, weak, expired, expiring, old, noCode = "no_code" }
    var entry: String
    var kind: Kind
}

nonisolated struct SecretCollection: Codable, Hashable {
    var name: String
    var devices: [String]
}

nonisolated enum Agents: Codable, Hashable {
    case ask, unattended([String])

    init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        let parts = text.split(separator: ":", maxSplits: 1)
        switch parts.first {
        case "unattended": self = .unattended(parts.count > 1 ? parts[1].split(separator: ",").map(String.init) : [])
        default: self = .ask
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }

    var text: String {
        switch self {
        case .ask: "ask"
        case .unattended(let devices): "unattended:\(devices.joined(separator: ","))"
        }
    }
}

nonisolated struct Value: Codable, Hashable {
    var name: String
    var value: String
    /// Of a field of one's own: `text`, `hidden`, `boolean` or `linked`.
    var kind: String? = nil
    /// The entry that a request would change.
    var entry: String? = nil
}

nonisolated struct Version: Codable, Identifiable, Hashable {
    private enum CodingKeys: String, CodingKey { case version = "id", field, at, device, open, isCurrent, isConflict }

    /// Fields that were written together share it.
    var version: String
    var id: String { "\(field) \(version)" }
    var field: String
    var at: Date
    var device: String
    var open: String?
    var isCurrent: Bool
    var isConflict: Bool
}

nonisolated struct Request: Codable, Identifiable, Hashable {
    enum Want: String, Codable { case read, code, write, act, vault, session, expand }
    /// What an `act` would do. A grave one cannot be undone, or lets something happen later without asking.
    struct Told: Codable, Hashable { var title: String, lines: [String], verb: String, isGrave: Bool }
    enum State: String, Codable { case waiting, approved, denied, revoked, expired }

    var id: String
    var device: String
    var deviceKind: DeviceKind
    var at: Date
    var want: Want
    struct Read: Codable, Hashable { var entry: String, field: String }
    struct Use: Codable, Hashable { var entry: String, at: Date }
    var usage: [Use]?
    var reads: [Read]?
    var members: [String]?
    var titles: [String]
    var entry: String?
    var told: Told? = nil
    /// What a `write` changes.
    var fields: [String]
    var command: String
    var folder: String
    var site: String
    var hours: Int
    var state: State
    var until: Date?
    var answeredAt: Date?
}

nonisolated struct Requests: Codable, Equatable {
    var waiting: [Request] = []
    var sessions: [Request] = []
    var past: [Request] = []
}

nonisolated struct Device: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var kind: DeviceKind
    var fingerprint: String
    var isApprover: Bool
    var isThis: Bool
    /// The device on the same computer that connects it.
    var through: String? = nil
    /// When this iPhone saw it last.
    var seenAt = Date(timeIntervalSince1970: 0)
}

/// How this iPhone stands with the relay.
nonisolated struct Standing: Codable, Equatable {
    /// How many devices have a place at a relay that has only so many.
    struct Places: Codable, Equatable { var taken: Int, most: Int }
    /// A change of the relay, and how many devices are on the new one.
    struct Moving: Codable, Equatable { var from: String, done: Int, total: Int }

    var url = ""
    var isConnected = false
    /// Why there is no connection, in the relay's numbers.
    var why = 0
    /// The devices that are online.
    var there: [String] = []
    var places: Places? = nil
    /// The devices that have one of them.
    var placed: [String] = []
    var moving: Moving? = nil

    /// Whether the Inkan relay has none left for this iPhone.
    var hasNoPlace: Bool { why == 4005 && url == Relay.inkan }
}

nonisolated struct News: Codable {
    /// `items` changes with the vault, and `letters` with requests, activity and who wants to join.
    struct Now: Codable, Equatable {
        var items = 0
        var letters = 0
        var standing = Standing()
        /// Why there is no connection.
        var problem = ""
    }

    var count: Int
    var now: Now?
}

/// The relays that Inkan knows by name.
nonisolated enum Relay {
    static let inkan = "https://relay.inkan.satslab.xyz"
    /// Where the owner sees the devices that have a place there, and frees one.
    static let account = URL(string: "\(inkan)/account")!

    static func name(_ url: String) -> String {
        url == inkan ? "Inkan relay" : url.hasSuffix(".workers.dev") ? "My Cloudflare" : URL(string: url)?.host() ?? url
    }
}

/// A vault's room in a relay, and the key that lets devices into it.
nonisolated struct Room: Codable { var url: String, room: String, key: String }

/// A sign-in to the Inkan relay, whose `page` a browser opens.
nonisolated struct SignIn: Codable { let page: URL, state: String, secret: String }

nonisolated struct SignedIn: Codable {
    let url: String, room: String, key: String, email: String
    var place: Room { Room(url: url, room: room, key: key) }
}

/// What a Cloudflare API token may do, and the accounts that it is for.
nonisolated struct TokenFound: Codable, Equatable {
    struct Check: Codable, Hashable { var name: String, isOk: Bool }
    var isReady: Bool
    var checks: [Check]
    var accounts: [CloudAccount]
}

nonisolated struct CloudAccount: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var place: String
    var address: String
}

/// A device that wants to join.
nonisolated struct Guest: Codable, Hashable, Identifiable {
    var id: String { device }
    var device: String
    var name: String
    var kind: DeviceKind
    var fingerprint: String
}

nonisolated struct Code: Codable, Hashable {
    var code: String
    var secondsLeft: Int
    /// How many seconds each code is good for.
    var period: Int
    /// What the website calls itself and the account.
    var issuer: String
    var account: String
    /// As people read it.
    var text: String { "\(code.prefix(code.count / 2)) \(code.dropFirst(code.count / 2))" }
}

/// What makes the codes of an entry.
nonisolated struct CodeAddress: Codable { let entry: String, address: String }

/// A password that was made and used, whose words are locked.
nonisolated struct PastPassword: Codable, Identifiable, Hashable {
    var id: String
    var at: Date
}

/// How much of the vault is here.
nonisolated struct Progress: Codable, Hashable {
    var done: Int
    var total: Int
    var share: Double { total == 0 ? 0 : Double(done) / Double(total) }
    var text: String { total == 0 ? " " : "\(done.formatted()) of \(total.formatted())" }
}

// MARK: Import and backup

nonisolated struct ImportProgram: Codable, Identifiable, Hashable {
    let id: String, title: String, steps: [String]
}

/// What an export would add.
nonisolated struct ImportPreview: Codable, Hashable {
    nonisolated struct Left: Codable, Hashable { let what: String, count: Int, isKept: Bool }
    let app: String
    let logins: Int, cards: Int, secrets: Int, notes: Int, files: Int, already: Int
    let left: [Left]
    var total: Int { logins + cards + secrets + notes }
}

nonisolated struct Imported: Codable { let ids: [String], tag: String }
nonisolated struct SavedBackup: Codable { let entries: Int, files: Int, missing: Int }

/// What a backup holds, and what it would bring back.
nonisolated struct BackupInfo: Codable, Hashable {
    /// False when it needs another phrase than this vault's.
    let isOpen: Bool
    var at = Date.distantPast
    var isSame = false
    var entries = 0, gone = 0, changed = 0
}
