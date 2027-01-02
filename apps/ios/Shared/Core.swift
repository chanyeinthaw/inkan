import Foundation

nonisolated struct CoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Answers the calls of docs/core.md in JSON, and blocks while it does.
nonisolated protocol Engine: Sendable {
    func reply(to name: String, with input: Data) throws -> Data
}

#if !INKAN_DEMO
/// The core library that is linked into the app.
nonisolated struct Library: Engine {
    func reply(to name: String, with input: Data) throws -> Data {
        let name = Array(name.utf8), input = Array(input)
        let handle = inkan_call(name, name.count, input, input.count)
        guard handle != 0 else { throw CoreError(message: "Inkan broke while it did this") }
        var reply = [UInt8](repeating: 0, count: Int(inkan_buf_len(handle)))
        _ = inkan_buf_take(handle, &reply, reply.count)
        guard reply.first == 0 else { throw CoreError(message: String(decoding: reply.dropFirst(), as: UTF8.self)) }
        return Data(reply.dropFirst())
    }
}
#endif

/// The vault's calls, typed. Each runs on a background thread.
nonisolated struct Core: Sendable {
    let engine: any Engine
    /// Where the core keeps its database and files.
    let dir: URL

    static let kind = DeviceKind.iphone

    /// What the app did and what went wrong, without any secrets.
    var log: URL { dir.appending(path: "logs/app.ndjson") }

    // MARK: Setup

    func status() async throws -> Status { try await call("status") }
    /// Stops joining, or clears what a removed device still holds.
    func forget() async throws { try await run("forget") }
    /// Turns keys from before the phrase was changed into the new ones.
    func renew(keys: String) async throws -> String { try await (call("keys.renew", ["keys": keys]) as Keyed).keys }
    func newPhrase() async throws -> [String] { try await (call("phrase.new") as Words).words }
    func words() async throws -> [String] { try await (call("phrase.words") as Words).words }
    func check(phrase: String) async throws { try await run("phrase.check", ["phrase": phrase]) }

    func create(phrase: String, name: String) async throws -> String {
        try await (call("vault.create", ["phrase": phrase, "name": name, "kind": Self.kind]) as Keyed).keys
    }

    /// Makes this iPhone the first device again, from a backup.
    func recover(_ backup: URL, phrase: String, name: String) async throws -> String {
        try await (call("vault.recover", ["path": backup.path, "phrase": phrase, "name": name, "kind": Self.kind]) as Keyed).keys
    }

    func startJoining(link: String, name: String) async throws -> String {
        try await (call("join.start", ["link": link, "name": name, "kind": Self.kind]) as Joining).fingerprint
    }

    func pollJoining() async throws -> JoinPoll { try await call("join.poll") }

    // MARK: Vault

    /// Keeps the vault alike with the other devices for as long as the app lives.
    func follow() {
        Thread.detachNewThread {
            let input = try? JSONEncoder().encode(Input(values: ["dir": dir.path]))
            while true {
                // It only ends when something broke, which the log says.
                _ = try? engine.reply(to: "follow", with: input ?? Data())
                Thread.sleep(forTimeInterval: 5)
            }
        }
    }

    /// What changed after `count`, where 0 is before everything. It waits for that, for ten minutes at most.
    func news(after count: Int) async throws -> News { try await call("news", ["count": count]) }
    /// Has it connect at once, because somebody looks.
    func wake() async throws { try await run("relay.wake") }

    /// Ends the connection until `wake`, so that the others see that this iPhone is gone.
    func rest() async throws { try await run("relay.rest") }

    /// Frees the place of a device that is not online. It stays in the vault.
    func freePlace(_ id: String) async throws { try await run("relay.free", ["device": id]) }

    func entries() async throws -> [Entry] { try await (call("entries") as Entries<Entry>).entries }

    @discardableResult
    func save(id: String?, fields: [Value]) async throws -> String {
        try await (call("entry.save", ["id": id, "fields": fields]) as Identified).id
    }

    func read(_ id: String, _ names: [String], version: String? = nil, keys: String) async throws -> [Value] {
        try await (call("entry.read", ["id": id, "names": names, "version": version, "keys": keys]) as Values).values
    }

    func trash(_ id: String) async throws { try await run("entry.trash", ["id": id]) }
    func untrash(_ id: String) async throws { try await run("entry.untrash", ["id": id]) }
    func erase(_ id: String) async throws { try await run("entry.erase", ["id": id]) }

    func setAgents(_ id: String, _ agents: Agents, keys: String) async throws {
        try await run("entry.agents", ["id": id, "agents": agents, "keys": keys])
    }

    func history(_ id: String) async throws -> [Version] { try await (call("entry.history", ["id": id]) as Versions).versions }

    func rollBack(_ id: String, field: String, to version: String) async throws {
        try await run("entry.rollback", ["id": id, "field": field, "version": version])
    }

    func addFile(_ id: String, at url: URL, name: String) async throws {
        try await run("file.add", ["id": id, "path": url.path, "name": name])
    }

    /// Decrypts a file into the temporary folder. The caller deletes it.
    func openFile(_ id: String, _ file: String, keys: String) async throws -> URL {
        URL(filePath: try await (call("file.open", ["id": id, "file": file, "keys": keys]) as Opened).path)
    }

    /// The icon of a website, kept in this vault's folder, or nil when it has none.
    func siteIcon(_ host: String) async -> URL? {
        guard let path = try? await (call("icon.fetch", ["host": host]) as IconPath).path, !path.isEmpty else { return nil }
        return URL(filePath: path)
    }

    func removeFile(_ id: String, _ file: String) async throws { try await run("file.remove", ["id": id, "file": file]) }

    // MARK: Import and backup

    func programs() async throws -> [ImportProgram] { try await call("import.programs") }
    func readImport(_ file: URL) async throws -> ImportPreview { try await call("import.read", ["path": file.path]) }
    func addImport(_ file: URL) async throws -> Imported { try await call("import.add", ["path": file.path]) }
    func undoImport(_ ids: [String]) async throws { try await run("import.undo", ["ids": ids]) }

    @discardableResult
    func saveBackup(to file: URL) async throws -> SavedBackup { try await call("backup.save", ["path": file.path]) }
    /// When the last one was saved. With a folder, saves one there if that was a week ago.
    func weeklyBackup(in folder: URL?) async throws -> Date? {
        let last: LastBackup = try await call("backup.weekly", ["path": folder?.path ?? ""])
        return last.at == .init(timeIntervalSince1970: 0) ? nil : last.at
    }
    func readBackup(_ file: URL, keys: String, phrase: String = "") async throws -> BackupInfo { try await call("backup.read", ["path": file.path, "keys": keys, "phrase": phrase]) }
    func restoreBackup(_ file: URL, keys: String, phrase: String = "") async throws { let _: Nothing = try await call("backup.restore", ["path": file.path, "keys": keys, "phrase": phrase]) }

    // MARK: Tools

    func generate(length: Int, hasNumbers: Bool, hasSymbols: Bool, avoidsLookalikes: Bool = false, minNumbers: Int = 1, minSymbols: Int = 1) async throws -> String {
        try await (call("generate", ["length": length, "has_numbers": hasNumbers, "has_symbols": hasSymbols, "avoids_lookalikes": avoidsLookalikes, "min_numbers": minNumbers, "min_symbols": minSymbols]) as Generated).password
    }

    func passphrase(count: Int, separator: String, isCapitalized: Bool, hasNumber: Bool) async throws -> String {
        try await (call("passphrase", ["count": count, "separator": separator, "is_capitalized": isCapitalized, "has_number": hasNumber]) as Generated).password
    }

    /// Remembers a password that was used, locked so that only the owner can read it again.
    func keepGenerated(_ password: String) async throws { try await run("generator.keep", ["password": password]) }
    func pastGenerated() async throws -> [PastPassword] { try await (call("generator.history", [:]) as PastPasswords).items }
    func revealGenerated(_ id: String, keys: String) async throws -> String { try await (call("generator.reveal", ["id": id, "keys": keys]) as Generated).password }
    func clearGenerated() async throws { try await run("generator.clear", [:]) }

    func code(_ address: String) async throws -> Code { try await call("otp.code", ["address": address]) }
    /// What makes the codes of all entries. Only one that is copied shows in the activity.
    func codes(keys: String) async throws -> [CodeAddress] { try await (call("codes.read", ["keys": keys]) as Codes).codes }
    func copiedCode(_ id: String) async throws { try await run("codes.copied", ["id": id]) }
    func keyNote(_ text: String) async throws -> KeyNote { try await call("key.read", ["text": text]) }
    /// The logins for a page's address.
    func match(_ page: String) async throws -> [String] { try await (call("match", ["page": page]) as Entries<String>).entries }

    // MARK: Activity and health

    /// The latest first. Without an entry, of all.
    func activity(of entry: String?, before: Date?) async throws -> (items: [Reading], hasMore: Bool) {
        let found: Readings = try await call("activity", ["entry": entry ?? "", "before": before.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) } ?? 0])
        return (found.items, found.hasMore)
    }

    func health(keys: String) async throws -> [Finding] { try await (call("health", ["keys": keys]) as Health).findings }

    // MARK: Passkeys

    /// Makes one for a website, in `entry` or in a new login.
    func makePasskey(rp: String, user: String, handle: Data, entry: String?) async throws -> MadePasskey {
        try await call("passkey.make", ["rp": rp, "title": rp, "user": user, "handle": handle.base64url, "entry": entry])
    }

    /// `secret` is the text of the passkey's field.
    func usePasskey(_ secret: String, rp: String, clientHash: Data) async throws -> UsedPasskey {
        try await call("passkey.use", ["secret": secret, "rp": rp, "client_hash": clientHash.base64url])
    }

    // MARK: Approvals

    func requests() async throws -> Requests { try await call("requests") }

    /// What a `write` request would write.
    func values(_ request: String, keys: String) async throws -> [Value] { try await (call("request.values", ["id": request, "keys": keys]) as Values).values }

    func approve(_ id: String, hours: Int, members: [String]?, keys: String) async throws {
        try await run("request.answer", ["id": id, "is_approved": true, "hours": hours, "members": members, "keys": keys])
    }

    func createSession(title: String, device: String, members: [String], hours: Int, keys: String) async throws {
        try await run("session.create", ["title": title, "device": device, "members": members, "hours": hours, "keys": keys])
    }

    func editSession(_ request: Request, members: [String], hours: Int, keys: String) async throws {
        try await run("session.edit", ["id": request.id, "revision": request.answeredAt.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }, "members": members, "hours": hours, "keys": keys])
    }

    func setCollection(_ name: String, members: [String], devices: [String], keys: String) async throws {
        try await run("collection.set", ["name": name, "members": members, "devices": devices, "keys": keys])
    }

    func deny(_ id: String) async throws { try await run("request.answer", ["id": id, "is_approved": false, "hours": 0]) }
    func revoke(_ id: String) async throws { try await run("request.revoke", ["id": id]) }

    // MARK: Devices

    func devices() async throws -> [Device] { try await (call("devices") as Devices).devices }
    /// A link for one new device, good for 15 minutes.
    func invite() async throws -> String { try await (call("join.link") as Link).link }
    /// Who came with a link and wants to be let in.
    func guests() async throws -> [Guest] { try await (call("join.waiting") as Guests).devices }

    func refuse(_ guest: String) async throws { try await run("join.refuse", ["device": guest]) }

    func admit(_ guest: String, canApprove: Bool, keys: String) async throws {
        try await run("join.approve", ["device": guest, "can_approve": canApprove, "keys": keys])
    }

    func removeDevice(_ id: String, keys: String) async throws { try await run("device.remove", ["id": id, "keys": keys]) }

    // MARK: Relay

    /// Has all devices reach each other through this relay from now on.
    func use(_ relay: Room, keys: String) async throws { try await run("relay.use", ["url": relay.url, "room": relay.room, "key": relay.key, "keys": keys]) }
    /// Begins to sign in to the Inkan relay, whose page answers with a link.
    func signIn() async throws -> SignIn { try await call("relay.sign_in") }
    func signedIn(_ begun: SignIn, link: String) async throws -> SignedIn { try await call("relay.signed_in", ["begun": begun, "link": link]) }
    func look(token: String) async throws -> TokenFound { try await call("relay.look", ["token": token]) }

    /// Puts a relay on the owner's Cloudflare account, and waits until it answers.
    func makeRelay(token: String, account: CloudAccount) async throws -> Room {
        let made: Room = try await call("relay.make", ["token": token, "account": account, "path": Bundle.main.path(forResource: "relay", ofType: "js") ?? ""])
        for _ in 0..<30 {
            if try await (call("relay.is_there", ["url": made.url]) as IsThere).isThere { break }
            try await Task.sleep(for: .seconds(2))
        }
        return made
    }

    func changePhrase(_ phrase: String, keys: String) async throws -> String {
        try await (call("phrase.change", ["phrase": phrase, "keys": keys]) as Keyed).keys
    }

    // MARK: Calling

    struct JoinPoll: Codable {
        let isDone: Bool
        /// Once an approver let this iPhone in, until it has all of the vault.
        var progress: Progress? = nil
        /// Absent when this device cannot approve.
        let keys: String?
    }

    /// Bytes are in base64url.
    struct MadePasskey: Decodable { let entry: String, id: String, attestation: String }
    struct UsedPasskey: Decodable { let authData: String, signature: String, handle: String }

    private struct Readings: Decodable { let items: [Reading], hasMore: Bool }
    private struct Health: Decodable { let findings: [Finding] }
    private struct Joining: Decodable { let fingerprint: String }
    private struct IsThere: Decodable { let isThere: Bool }
    private struct Link: Decodable { let link: String }
    private struct Guests: Decodable { let devices: [Guest] }
    private struct LastBackup: Decodable { let at: Date }
    private struct Words: Decodable { let words: [String] }
    private struct Keyed: Decodable { let keys: String }
    private struct Entries<Item: Decodable & Sendable>: Decodable { let entries: [Item] }
    private struct Identified: Decodable { let id: String }
    private struct Values: Decodable { let values: [Value] }
    private struct Codes: Decodable { let codes: [CodeAddress] }
    private struct Versions: Decodable { let versions: [Version] }
    private struct Opened: Decodable { let path: String }
    private struct Generated: Decodable { let password: String }
    private struct IconPath: Decodable { let path: String }
    private struct PastPasswords: Decodable { let items: [PastPassword] }
    private struct Devices: Decodable { let devices: [Device] }
    private struct Nothing: Decodable {}

    private struct Name: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    /// Leaves out what is nil.
    private struct Input: Encodable {
        let values: [String: (any Encodable & Sendable)?]

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: Name.self)
            for case (let name, let value?) in values { try container.encode(value, forKey: Name(stringValue: name)) }
        }
    }

    private func run(_ name: String, _ input: [String: (any Encodable & Sendable)?] = [:]) async throws {
        let _: Nothing = try await call(name, input)
    }

    private func call<Reply: Decodable & Sendable>(_ name: String, _ input: [String: (any Encodable & Sendable)?] = [:]) async throws -> Reply {
        let data = try JSONEncoder().encode(Input(values: input.merging(["dir": dir.path]) { $1 }))
        // Not a Swift task, whose few threads must not block.
        let reply = try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try engine.reply(to: name, with: data) }) }
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(Reply.self, from: reply)
    }
}

extension Data {
    nonisolated var base64url: String { base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "") }

    nonisolated init?(base64url text: String) {
        let plain = text.replacing("-", with: "+").replacing("_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}

extension Core {
    #if INKAN_AUTOFILL
    /// Shared with the AutoFill extension.
    private static let home = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.app.inkan.ios")!
    #else
    private static let home = URL.applicationSupportDirectory
    #endif

    /// The vault on this iPhone. Its folder holds this device's own keys, so it stays out of backups.
    static func onDisk() throws -> Core {
        var dir = home.appending(path: "vault", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        #if INKAN_DEMO
        return Core(engine: Demo(dir: dir), dir: dir)
        #else
        return Core(engine: Library(), dir: dir)
        #endif
    }
}
