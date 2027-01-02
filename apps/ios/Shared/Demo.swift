#if INKAN_DEMO
import Foundation

/// A stand-in for the core with made-up data, for the simulator. It forgets changes when the app ends.
/// `-offline YES` shows how it is without other devices, `-relay inkan` and `-relay none` with another relay, `-alone YES`
/// without other devices, `-moving YES` while the relay changes, and `-guest YES` when a device wants to join.
/// The app counts as set up while its keys are there. `-stage removed` at launch shows that stage, and `-empty YES` a vault without anything.
nonisolated final class Demo: Engine, @unchecked Sendable {
    private struct Stored {
        var entry: Entry
        /// By version.
        var values: [String: String] = [:]
        var versions: [Version] = []
    }

    private struct Refusal: Error { let message: String }

    private let dir: URL
    private let changed = NSCondition()
    private var changes = 0
    private var stage: Stage
    /// Devices whose place at the relay was freed.
    private var freed: Set<String> = []
    private var made: [(PastPassword, String)] = []
    private var relay: String?
    private var guests: [Guest] = []
    private var polls = 0
    /// Who did not get a changed phrase yet.
    private var waiting: [String] = []
    private var stored: [Stored] = []
    private var requests = Requests()
    private var devices: [Device] = []
    private var files: [String: Data] = [:]
    private var opened: [Reading] = []

    private struct Readings: Encodable { let items: [Reading], hasMore: Bool }

    init(dir: URL) {
        self.dir = dir
        stage = FileManager.default.fileExists(atPath: dir.appending(path: "keys").path) ? .ready : .new
        if let forced = UserDefaults.standard.string(forKey: "stage").flatMap(Stage.init) { stage = forced }
        let chosen = UserDefaults.standard.string(forKey: "relay")
        relay = stage == .new || chosen == "none" ? nil : chosen == "inkan" ? Relay.inkan : "https://inkan.mika.workers.dev"
        if UserDefaults.standard.bool(forKey: "guest") { guests = [Self.guest] }
        if !UserDefaults.standard.bool(forKey: "empty") { fill() }
        if stage == .new || UserDefaults.standard.bool(forKey: "alone") { devices.removeAll { !$0.isThis } }
    }

    func reply(to name: String, with input: Data) throws -> Data {
        let input = try JSONSerialization.jsonObject(with: input) as? [String: Any] ?? [:]
        if name == "follow" { while true { Thread.sleep(forTimeInterval: 3600) } }
        if name == "news" { return try news(after: input["count"] as? Int ?? 0) }
        if ["vault.create", "vault.recover", "request.answer", "join.approve"].contains(name) { Thread.sleep(forTimeInterval: 0.4) }
        if ["relay.look", "relay.make"].contains(name) { Thread.sleep(forTimeInterval: 1) }
        changed.lock()
        defer { changed.unlock() }
        do { return try answer(name, input) } catch let error as Refusal { throw CoreError(message: error.message) }
    }

    private func news(after count: Int) throws -> Data {
        changed.lock()
        defer { changed.unlock() }
        let end = Date.now.addingTimeInterval(600)
        while changes + 1 == count, changed.wait(until: end) {}
        let isOffline = UserDefaults.standard.bool(forKey: "offline")
        let there = isOffline || relay == nil ? [] : devices.filter { !$0.isThis && $0.through == nil && $0.name != "helium" }.map(\.id)
        let moving = UserDefaults.standard.bool(forKey: "moving") ? Standing.Moving(from: Relay.inkan, done: 3, total: 5) : nil
        return try json(News(count: changes + 1, now: .init(items: changes, letters: changes, standing: Standing(url: relay ?? "", isConnected: relay != nil, there: there, places: relay == Relay.inkan ? .init(taken: devices.count { $0.through == nil && !freed.contains($0.id) }, most: 5) : nil, placed: relay == Relay.inkan ? devices.filter { $0.through == nil && !freed.contains($0.id) }.map(\.id) : [], moving: moving))))
    }

    private func answer(_ name: String, _ input: [String: Any]) throws -> Data {
        func text(_ key: String) -> String { input[key] as? String ?? "" }
        let id = text("id")
        switch name {
        case "status": return try json(Status(stage: stage, device: "d1", name: "iPhone", fingerprint: stage == .joining ? "7F2A 91C4" : nil, relay: relay, waiting: waiting, hasNewer: UserDefaults.standard.bool(forKey: "newer")))
        case "forget": stage = .new
        case "keys.renew": return try json(["keys": text("keys")])
        case "phrase.new": return try json(["words": Self.phrase])
        case "phrase.words": return try json(["words": Self.words])
        case "phrase.check": try check(text("phrase"))
        case "vault.create", "vault.recover":
            try check(text("phrase"))
            stage = .ready
            return try json(["keys": Self.keys])
        case "join.start":
            (stage, polls) = (.joining, 0)
            return try json(["fingerprint": "7F2A 91C4"])
        case "join.poll":
            polls += 1
            guard polls > 24 else { return try json(Core.JoinPoll(isDone: false, progress: polls < 4 ? nil : Progress(done: (polls - 3) * 150, total: 3380), keys: nil)) }
            (stage, relay) = (.ready, Relay.inkan)
            return try json(Core.JoinPoll(isDone: true, keys: Self.keys))
        case "entries": return try json(["entries": stored.map { var entry = $0.entry; entry.isUnsent = UserDefaults.standard.bool(forKey: "offline") && ["AWS", "Cloudflare API token"].contains(entry.title); return entry }])
        case "entry.save":
            let fields = (input["fields"] as? [[String: String]] ?? []).map { Value(name: $0["name"] ?? "", value: $0["value"] ?? "", kind: $0["kind"]) }
            let made = id.isEmpty ? add(fields) : id
            if !id.isEmpty { for field in fields { set(field, in: try index(id), device: "iPhone", at: .now) } }
            touch()
            return try json(["id": made])
        case "entry.read":
            let item = stored[try index(id)]
            return try json(["values": (input["names"] as? [String] ?? []).map { name in
                let version = input["version"] as? String ?? item.versions.first { $0.field == name && $0.isCurrent }?.version ?? ""
                return Value(name: name, value: item.values[version] ?? "")
            }])
        case "entry.trash": stored[try index(id)].entry.isTrashed = true
        case "entry.untrash": stored[try index(id)].entry.isTrashed = false
        case "entry.erase": stored.remove(at: try index(id))
        case "entry.agents": stored[try index(id)].entry.agents = try JSONDecoder().decode(Agents.self, from: JSONEncoder().encode(text("agents")))
        case "entry.history": return try json(["versions": stored[try index(id)].versions])
        case "entry.rollback":
            let index = try index(id)
            let field = text("field")
            let value = stored[index].values[text("version")] ?? ""
            set(Value(name: field, value: value), in: index, device: "iPhone", at: .now)
            for at in stored[index].versions.indices where stored[index].versions[at].field == field { stored[index].versions[at].isConflict = false }
            stored[index].entry.conflicts.removeAll { $0 == field }
        case "file.add":
            let data = try Data(contentsOf: URL(filePath: text("path")))
            guard data.count <= 25_000_000 else { throw Refusal(message: "Files can have up to 25 MB") }
            let file = Entry.File(id: Self.id(), name: text("name"), size: data.count)
            files[file.id] = data
            stored[try index(id)].entry.files.append(file)
            touch()
            return try json(["file": file.id])
        case "icon.fetch": return try json(["path": ""])
        case "file.open":
            guard let file = stored[try index(id)].entry.files.first(where: { $0.id == text("file") }) else { throw Refusal(message: "The file is gone") }
            let folder = URL.temporaryDirectory.appending(path: Self.id())
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let path = folder.appending(path: file.name)
            try files[file.id]?.write(to: path, options: .completeFileProtection)
            return try json(["path": path.path])
        case "file.remove": stored[try index(id)].entry.files.removeAll { $0.id == text("file") }
        case "import.programs":
            return try json([ImportProgram(id: "bitwarden", title: "Bitwarden", steps: ["Open the web vault", "Tools › Export", "Choose .json, or .zip for attachments too"])] + [("1password", "1Password"), ("lastpass", "LastPass"), ("dashlane", "Dashlane"), ("proton-pass", "Proton Pass"), ("keepass", "KeePass"), ("chrome", "Chrome"), ("safari", "Safari")].map { ImportProgram(id: $0.0, title: $0.1, steps: ["Export"]) })
        case "import.read": return try json(ImportPreview(app: "bitwarden", logins: 214, cards: 6, secrets: 0, notes: 31, files: 4, already: 12, left: [.init(what: "Identities", count: 3, isKept: true), .init(what: "Passkeys", count: 2, isKept: false)]))
        case "import.add": return try json(Imported(ids: (0..<251).map(String.init), tag: "bitwarden"))
        case "import.undo", "backup.restore": break
        case "backup.save":
            try Data("demo".utf8).write(to: URL(filePath: text("path")))
            return try json(SavedBackup(entries: 9, files: 1, missing: 0))
        case "backup.weekly": return try json(["at": Date.now.addingTimeInterval(-90000)])
        case "backup.read": return try json(BackupInfo(isOpen: true, at: .now.addingTimeInterval(-900000), isSame: true, entries: 248, gone: 5, changed: 9))
        case "generate": return try json(["password": generate(input)])
        case "passphrase": return try json(["password": ["orbit", "velvet", "canoe", "amber", "ladder"].shuffled().prefix(input["count"] as? Int ?? 5).joined(separator: input["separator"] as? String ?? "-")])
        case "generator.keep": made.insert((PastPassword(id: Self.id(), at: .now), text("password")), at: 0)
        case "generator.clear": made = []
        case "generator.history": return try json(["items": made.map(\.0)])
        case "generator.reveal": return try json(["password": made.first { $0.0.id == id }?.1 ?? ""])
        case "otp.code":
            guard text("address").hasPrefix("otpauth://") else { throw Refusal(message: "That is not a one-time code") }
            let now = Int(Date.now.timeIntervalSince1970)
            // Each address has its own, and says whose it is.
            let about = text("address").utf8.reduce(7) { ($0 * 31 + Int($1)) % 999_983 }
            let label = (URLComponents(string: text("address"))?.path ?? "").dropFirst().split(separator: ":").map(String.init)
            return try json(Code(code: String(format: "%06d", (now / 30 + about) % 999_983 * 48271 % 1_000_000), secondsLeft: 30 - now % 30, period: 30, issuer: label.count > 1 ? label[0] : "", account: label.last ?? ""))
        case "codes.read":
            struct Codes: Encodable { let codes: [CodeAddress] }
            return try json(Codes(codes: stored.filter { !$0.entry.isTrashed }.compactMap { one in
                one.versions.first { $0.field == "otp" }.flatMap { one.values[$0.version] }.map { CodeAddress(entry: one.entry.id, address: $0) }
            }))
        case "codes.copied": break
        case "key.read": return try json(Self.keyNote(text("text")))
        case "match":
            let host = URL(string: text("page"))?.host() ?? text("page")
            return try json(["entries": stored.map(\.entry).filter { !$0.isTrashed && $0.urls.contains { host == $0 || host.hasSuffix("." + $0) } }.map(\.id)])
        case "collection.set":
            let group = text("name")
            let members = input["members"] as? [String] ?? []
            let targets = input["devices"] as? [String] ?? []
            for i in stored.indices {
                var list = (stored[i].entry.collections ?? []).filter { $0.name != group }
                if members.contains(stored[i].entry.id) {
                    list.append(SecretCollection(name: group, devices: targets))
                }
                stored[i].entry.collections = list
            }
        case "session.create", "session.edit":
            let members = input["members"] as? [String] ?? []
            let titles = stored.filter { members.contains($0.entry.id) }.map { $0.entry.title }
            let hours = input["hours"] as? Int ?? 0
            if name == "session.create" {
                let device = devices.first { $0.id == text("device") }?.name ?? ""
                requests.sessions.insert(Request(id: Self.id(), device: device, deviceKind: .cli, at: .now, want: .session, members: members, titles: titles, fields: [], command: text("title"), folder: "", site: "", hours: hours, state: .approved, until: .now.addingTimeInterval(Double(hours) * 3600), answeredAt: .now), at: 0)
            } else if let i = requests.sessions.firstIndex(where: { $0.id == id }) {
                requests.sessions[i].members = members
                requests.sessions[i].titles = titles
                requests.sessions[i].answeredAt = .now
                if hours > 0 { requests.sessions[i].until = .now.addingTimeInterval(Double(hours) * 3600) }
            }
        case "activity":
            let about = text("entry")
            let all = opened.filter { about.isEmpty || $0.entry == about }
            return try json(Readings(items: (input["before"] as? Int ?? 0) > 0 ? [] : all, hasMore: false))
        case "health":
            func finding(_ title: String, _ kind: Finding.Kind) -> Finding? { stored.first { $0.entry.title == title }.map { Finding(entry: $0.entry.id, kind: kind) } }
            return try json(["findings": [finding("Figma", .weak), finding("Cloudflare", .reused), finding("GitHub", .reused), finding("Visa", .expiring), finding("Figma", .noCode), finding("Cloudflare", .noCode)].compactMap(\.self)])
        case "requests": return try json(requests)
        case "request.values": return try json(["values": [Value(name: "value", value: "postgres://atlas:made-up-2@db.example.com/atlas")]])
        case "request.answer":
            guard let at = requests.waiting.firstIndex(where: { $0.id == id }) else { throw Refusal(message: "The request is no longer waiting") }
            var request = requests.waiting.remove(at: at)
            let hours = input["hours"] as? Int ?? 0
            request.state = input["is_approved"] as? Bool == true ? .approved : .denied
            request.answeredAt = .now
            if let members = input["members"] as? [String] {
                request.members = members
                request.reads = request.reads?.filter { members.contains($0.entry) }
            }
            if request.want == .write, request.state == .approved, let entry = request.entry {
                set(Value(name: "value", value: "postgres://atlas:made-up-2@db.example.com/atlas"), in: try index(entry), device: request.device, at: .now)
            }
            if hours > 0 && request.state == .approved {
                request.until = .now.addingTimeInterval(Double(hours) * 3600)
                requests.sessions.insert(request, at: 0)
            } else { requests.past.insert(request, at: 0) }
        case "request.revoke":
            if let i = requests.sessions.firstIndex(where: { $0.id == id }) {
                var ended = requests.sessions.remove(at: i)
                ended.state = .revoked
                requests.past.insert(ended, at: 0)
            }
        case "devices": return try json(["devices": devices])
        case "join.link":
            // Somebody comes with it after a moment.
            DispatchQueue.global().asyncAfter(deadline: .now() + 6) { [self] in
                changed.lock()
                defer { changed.unlock() }
                guests = [Self.guest]
                touch()
            }
            return try json(["link": "https://inkan.mika.workers.dev/i/9c41d07be2a84f63b1d5c0e7f2a3948b/5d90c2ab7f2a91c4e7a04471b546a4c9#Zk3u8vQ1mT5xR7yW2nB4cD6eF8gH0jK1lM3pS5tU7vX.pY2nB4cD6eF8gH0jK1lM3pS5tU7vXZk3u8vQ1mT5xR7yW"])
        case "join.waiting": return try json(["devices": guests])
        case "join.refuse": guests = []
        case "relay.free": freed.insert(text("device"))
        case "join.approve":
            guests = []
            devices.append(Device(id: Self.guest.device, name: "athena", kind: .mac, fingerprint: "7F2A 91C4", isApprover: input["can_approve"] as? Bool ?? false, isThis: false, seenAt: .now))
        case "device.remove": devices.removeAll { $0.id == id || $0.through == id }
        case "relay.wake", "relay.rest": return try json([String: String]())
        case "relay.sign_in": return try json(SignIn(page: URL(string: "\(Relay.inkan)/connect")!, state: "s1", secret: "c1"))
        case "relay.look":
            let isEnough = text("token").hasPrefix("good")
            return try json(TokenFound(isReady: isEnough, checks: [.init(name: "Token works", isOk: true), .init(name: "Account Settings: Read", isOk: true), .init(name: "Workers Scripts: Edit", isOk: isEnough)], accounts: isEnough ? [CloudAccount(id: "a1", name: "Mika", place: "mika", address: "inkan.mika.workers.dev")] : []))
        case "relay.make": return try json(Room(url: "https://inkan.mika.workers.dev", room: "r1", key: "k1"))
        case "relay.is_there": return try json(["is_there": true])
        case "relay.use": relay = text("url")
        case "phrase.change":
            try check(text("phrase"))
            waiting = ["neon"]
            return try json(["keys": Self.keys])
        default: throw Refusal(message: "The demo does not know \(name)")
        }
        touch()
        return try json([String: String]())
    }

    private func json(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try encoder.encode(value)
    }

    private func touch() {
        changes += 1
        changed.broadcast()
    }

    private func index(_ id: String) throws -> Int {
        guard let index = stored.firstIndex(where: { $0.entry.id == id }) else { throw Refusal(message: "The entry is gone") }
        return index
    }

    private func check(_ phrase: String) throws {
        let words = phrase.split(separator: " ").map(String.init)
        guard [12, 15, 18, 21, 24].contains(words.count) else { throw Refusal(message: "A phrase has 12, 15, 18, 21 or 24 words") }
        if let odd = words.first(where: { !Self.words.contains($0) }) { throw Refusal(message: "“\(odd)” is not one of the words") }
    }

    private func generate(_ input: [String: Any]) -> String {
        let numbers = Array("0123456789"), symbols = Array("!@#$%^&*-_=+?")
        var letters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        if input["has_numbers"] as? Bool == true { letters += numbers }
        if input["has_symbols"] as? Bool == true { letters += symbols }
        return String((0..<(input["length"] as? Int ?? 20)).map { _ in letters.randomElement()! })
    }

    // MARK: Made-up data

    private static func keyNote(_ text: String) -> KeyNote {
        if text.contains("CERTIFICATE") { return KeyNote(about: "Certificate", fingerprint: "4F:1C:09:DE:77:A2:5B:30:C8:E1:96:42:0D:BB:57:F3", until: .now.addingTimeInterval(86400 * 70)) }
        if text.contains("PGP") { return KeyNote(about: "GPG, Ed25519", fingerprint: "7F2A 91C4 0B6D 33E8 5C17 A9F0 D42E 6B81 08CC 54FA") }
        if text.contains("RSA") { return KeyNote(about: "PEM, RSA 4096", public: "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDmadeUpKeyForTheDemo0000000000000000000000000000000000000000", fingerprint: "SHA256:b7Qm0made0up0for0the0demo0Yx2Lw9Rk3TzVnE4c") }
        return KeyNote(about: "SSH, Ed25519", public: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAImadeUpKeyForTheDemo000000000000000000", fingerprint: "SHA256:uT4x0made0up0for0the0demo0Jc8Wq1Fh5Pd7S9Qk")
    }

    private static let guest = Guest(device: "d9", name: "athena", kind: .mac, fingerprint: "7F2A 91C4")
    private static let open: Set = ["kind", "title", "key", "username", "hint", "urls", "tags", "brand"]
    private static let keys = Data("made-up keys".utf8).base64EncodedString()
    private static let phrase = "orbit velvet canoe amber ladder frost pigeon mellow anchor tunnel harvest quiz".split(separator: " ").map(String.init)
    private static let words = (phrase + "abandon ability able about above absent absorb acid across actor adapt banana barrel basket beach bicycle bridge cabin camera candle castle dolphin dragon eagle engine fabric falcon garden giraffe hammer island jacket jungle kitchen lady lake lamp laptop large later lemon magnet marble napkin ocean olive panda pencil rabbit river saddle salmon table ticket umbrella valley window zebra".split(separator: " ").map(String.init)).sorted()

    private static func id() -> String { UUID().uuidString.replacing("-", with: "").lowercased() }

    @discardableResult
    private func add(_ fields: [Value], at: Date = .now) -> String {
        let id = Self.id()
        func text(_ name: String) -> String { fields.first { $0.name == name }?.value ?? "" }
        stored.insert(Stored(entry: Entry(id: id, kind: EntryKind(rawValue: text("kind")) ?? .login, title: "", key: "", username: "", hint: "", urls: [], tags: [], agents: .ask, isTrashed: false, changedAt: at, fields: [], files: [], conflicts: [], versions: 0)), at: 0)
        for field in fields { set(field, in: 0, device: "iPhone", at: at) }
        return id
    }

    private func set(_ field: Value, in index: Int, device: String, at: Date) {
        let isPlain = field.kind == "boolean" || field.kind == "linked"
        let isOpen = Self.open.contains(field.name) || field.name.hasPrefix("format:") || isPlain
        let shown: String? = if isPlain { "\(field.kind ?? ""):\(field.value)" } else if isOpen { field.value } else if field.name == "number" { "•••• \(field.value.suffix(4))" } else if field.name == KeyNote.field { (try? json(Self.keyNote(field.value))).map { String(decoding: $0, as: UTF8.self) } } else { field.kind }
        for at in stored[index].versions.indices where stored[index].versions[at].field == field.name { stored[index].versions[at].isCurrent = false }
        let version = Version(version: Self.id(), field: field.name, at: at, device: device, open: shown, isCurrent: true, isConflict: false)
        stored[index].versions.insert(version, at: 0)
        stored[index].values[version.version] = field.value
        var entry = stored[index].entry
        let lines = field.value.split(separator: "\n").map(String.init)
        switch field.name {
        case "title": entry.title = field.value
        case "key": entry.key = field.value
        case "username": entry.username = field.value
        case "hint": entry.hint = field.value
        case "urls": entry.urls = lines
        case "tags": entry.tags = lines
        default: break
        }
        entry.fields.removeAll { $0.name == field.name }
        if !field.value.isEmpty { entry.fields.append(.init(name: field.name, open: version.open, isSealed: !isOpen)) }
        entry.changedAt = at
        entry.versions = stored[index].versions.count
        stored[index].entry = entry
    }

    private func fill() {
        func add(_ kind: EntryKind, _ fields: KeyValuePairs<String, String>, days: Double = 9) {
            self.add([Value(name: "kind", value: kind.rawValue)] + fields.map { Value(name: $0.key, value: $0.value) }, at: .now.addingTimeInterval(-days * 86400))
        }
        add(.login, ["title": "Old Forum", "username": "mika", "password": "correct-horse"])
        stored[0].entry.isTrashed = true
        add(.secret, ["title": "Staging key", "key": "atlas/staging", "value": "made-up"], days: 3)
        stored[0].entry.isTrashed = true
        add(.secret, ["title": "Postgres", "key": "services/postgres", "value": "postgres://atlas:made-up@db.example.com/atlas"])
        stored[0].entry.agents = .unattended(["d2"])
        add(.note, ["title": "Router", "note": "Admin page: 192.168.1.1\nGuest network: teahouse\nMade-up password: green-kettle"])
        add(.login, ["title": "Figma", "username": "mika", "urls": "figma.com", "password": "fake-Figma-83!"])
        add(.login, ["title": "Linear", "username": "mika", "urls": "linear.app", "password": "fake-Linear-52!", "otp": "otpauth://totp/Linear:mika?secret=JBSWY3DPEHPK3PXQ"])
        add(.key, ["title": "example.com", "key": "web/example", "keyfile": "-----BEGIN CERTIFICATE-----\nmade up\n-----END CERTIFICATE-----"])
        add(.key, ["title": "Jump server", "key": "servers/jump", "keyfile": "-----BEGIN RSA PRIVATE KEY-----\nmade up\n-----END RSA PRIVATE KEY-----"])
        add(.key, ["title": "Mika Example", "key": "gpg/mika", "keyfile": "-----BEGIN PGP PRIVATE KEY BLOCK-----\nmade up\n-----END PGP PRIVATE KEY BLOCK-----", "passphrase": "made-up words"])
        add(.key, ["title": "GitHub SSH", "key": "github/ssh", "keyfile": "-----BEGIN OPENSSH PRIVATE KEY-----\nmade up\n-----END OPENSSH PRIVATE KEY-----", "passphrase": "made-up words"])
        add(.card, ["title": "Visa", "holder": "Mika Example", "number": "4242424242424242", "expiry": "04/29", "cvv": "123"])
        add(.secret, ["title": "Cloudflare API token", "key": "cloudflare/api-token", "value": "made-up-token-5f2c9b", "format:value": "made-up-token-…"])
        add(.secret, ["title": "AWS", "key": "aws/deploy", "part:AWS_ACCESS_KEY_ID": "AKIAMADEUPEXAMPLE", "format:part:AWS_ACCESS_KEY_ID": "AKIA…", "part:AWS_SECRET_ACCESS_KEY": "made-up/secret+key/example"])
        add(.login, ["title": "Cloudflare", "username": "mika@example.com", "urls": "cloudflare.com", "password": "fake-Cloud-19?"])
        set(Value(name: "password", value: "fake-Cloud-20?"), in: 0, device: "oxygen", at: .now.addingTimeInterval(-7200))
        stored[0].versions[0].isConflict = true
        for at in stored[0].versions.indices where stored[0].versions[at].field == "password" { stored[0].versions[at].isConflict = true }
        stored[0].entry.conflicts = ["password"]
        add(.login, ["title": "GitHub", "username": "mika@example.com", "urls": "github.com", "tags": "work", "password": "fake-Octo-41!", "otp": "otpauth://totp/GitHub:mika?secret=JBSWY3DPEHPK3PXP"])
        set(Value(name: "password", value: "hV7!qRt2mZ-xKw94bE@u"), in: 0, device: "oxygen", at: .now.addingTimeInterval(-86400))
        for (name, value, kind) in [("Security question", "Blue kettle", "hidden"), ("Region", "eu-west", "text"), ("Remember me", "true", "boolean"), ("Sign-in name", "username", "linked")] {
            set(Value(name: "x:\(name)", value: value, kind: kind), in: 0, device: "iPhone", at: .now)
        }
        let codes = Data("made-up-code-1\nmade-up-code-2\n".utf8)
        let file = Entry.File(id: Self.id(), name: "recovery-codes.txt", size: codes.count)
        files[file.id] = codes
        stored[0].entry.files = [file]

        for (name, titles, devices) in [("Deploy", ["Cloudflare API token", "AWS"], ["d2"]), ("Local", ["Postgres"], [])] {
            for at in stored.indices where titles.contains(stored[at].entry.title) { stored[at].entry.collections = (stored[at].entry.collections ?? []) + [SecretCollection(name: name, devices: devices)] }
        }
        func request(_ titles: [String], _ device: String, _ kind: DeviceKind, want: Request.Want = .read, name: String = "wrangler deploy", minutes: Double, hours: Int = 0, state: Request.State = .approved, left: Double? = nil) -> Request {
            let members = titles.compactMap { title in stored.first { $0.entry.title == title }?.entry }
            let reads = members.flatMap { entry in entry.fields.filter { $0.isSealed && !$0.name.hasPrefix("x:") && (want != .code || $0.name == "otp") }.map { Request.Read(entry: entry.id, field: $0.name) } }
            return Request(id: Self.id(), device: device, deviceKind: kind, at: .now.addingTimeInterval(-minutes * 60), want: want, reads: want == .write ? [] : reads, members: members.map(\.id), titles: titles, entry: members.count == 1 ? members[0].id : nil, fields: kind == .extension ? ["password"] : ["value"],
                    command: kind == .cli ? name : "", folder: kind == .cli ? "~/Projects/atlas" : "", site: kind == .extension ? "github.com" : "", hours: hours, state: state,
                    until: left.map { .now.addingTimeInterval($0 * 60) }, answeredAt: state == .waiting ? nil : .now.addingTimeInterval(-minutes * 60))
        }
        requests = Requests(
            waiting: [request(["GitHub"], "silicon", .cli, want: .code, name: "inkan otp github", minutes: 0, state: .waiting), request(["Cloudflare API token", "AWS", "GitHub"], "silicon", .cli, want: .session, name: "Deploy Atlas", minutes: 0, hours: 1, state: .waiting), request(["Cloudflare"], "Chrome", .extension, minutes: 1, state: .waiting), request(["Postgres"], "silicon", .cli, want: .write, name: "inkan insert services/postgres", minutes: 2, state: .waiting)],
            sessions: [request(["Postgres", "GitHub"], "silicon", .cli, want: .session, name: "Fix checkout", minutes: 20, hours: 1, left: 40), request(["Cloudflare API token", "AWS", "Postgres"], "oxygen", .cli, want: .session, name: "Fleet", minutes: 1500, hours: 168, left: 8600)],
            past: [request(["Figma"], "Chrome", .extension, minutes: 1), request(["Postgres"], "silicon", .cli, name: "psql", minutes: 2), request(["Visa"], "Chrome", .extension, minutes: 3, state: .denied), request(["AWS"], "silicon", .cli, want: .session, name: "Release", minutes: 1600, hours: 1, state: .revoked)])
        stored[0].entry.fields.append(.init(name: "passkey:demo", open: #"{"rp":"github.com","user":"mika"}"#, isSealed: true))
        func saw(_ title: String, _ device: String, _ kind: DeviceKind, _ how: Reading.How, _ minutes: Double, _ command: String = "") {
            guard let entry = stored.first(where: { $0.entry.title == title })?.entry else { return }
            opened.append(Reading(entry: entry.id, title: title, device: device, deviceKind: kind, at: .now.addingTimeInterval(-minutes * 60), how: how, fields: Array(entry.secrets.prefix(2)), command: command))
        }
        saw("Postgres", "silicon", .cli, .session, 2, "psql")
        saw("GitHub", "iPhone", .iphone, .owner, 9)
        saw("Cloudflare API token", "silicon", .cli, .unattended, 30, "wrangler deploy")
        saw("GitHub", "Chrome", .extension, .once, 1500, "github.com")
        saw("AWS", "oxygen", .cli, .once, 1600, "terraform plan")
        requests.sessions[0].usage = [.init(entry: requests.sessions[0].members![0], at: .now.addingTimeInterval(-130))]
        devices = [
            Device(id: "d1", name: "iPhone", kind: .iphone, fingerprint: "3B0D 6E12", isApprover: true, isThis: true),
            Device(id: "d4", name: "oxygen", kind: .mac, fingerprint: "77E1 B0C3", isApprover: true, isThis: false, seenAt: .now.addingTimeInterval(-7200)),
            Device(id: "d2", name: "silicon", kind: .cli, fingerprint: "A41C 08F7", isApprover: false, isThis: false, seenAt: .now.addingTimeInterval(-90000)),
            Device(id: "d5", name: "helium", kind: .cli, fingerprint: "0C2F 91DE", isApprover: false, isThis: false, seenAt: .now.addingTimeInterval(-260000)),
            Device(id: "d3", name: "Chrome", kind: .extension, fingerprint: "5D90 C2AB", isApprover: false, isThis: false, through: "d4"),
        ]
    }
}
#endif
