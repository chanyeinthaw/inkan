import Foundation
import LocalAuthentication

/// This iPhone's own keys to the vault, which only Face ID or the iPhone's passcode opens.
struct Keys {
    let core: Core
    private var url: URL { core.dir.appending(path: "keys") }
    /// Is there once the kept keys are this iPhone's own, and not those of a phrase as before.
    private var ownURL: URL { core.dir.appending(path: "keys-own") }

    /// Whether Face ID's sheet is up, which makes the app inactive too.
    private(set) static var isAsking = false

    init(_ core: Core) { self.core = core }

    /// False when this iPhone joined without the right to approve.
    var isHere: Bool { FileManager.default.fileExists(atPath: url.path) }

    // The simulator has no Secure Enclave keys that ask for Face ID, so there they are in a plain file.
    func keep(_ keys: String) async throws {
        #if targetEnvironment(simulator)
        try Data(keys.utf8).write(to: url)
        #else
        try Enclave.keep(secret: Data(keys.utf8), at: url)
        #endif
        try Data().write(to: ownURL)
    }

    /// Asks for Face ID. An iPhone that still has the keys of a phrase gets its own on the way.
    func open(_ reason: String) async throws -> String {
        let keys = try await ask(reason)
        if FileManager.default.fileExists(atPath: ownURL.path) { return keys }
        let own = try await core.renew(keys: keys)
        try await keep(own)
        return own
    }

    private func ask(_ reason: String) async throws -> String {
        Self.isAsking = true
        defer { Self.isAsking = false }
        #if targetEnvironment(simulator)
        try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        return try String(contentsOf: url, encoding: .utf8)
        #else
        return String(decoding: try await Enclave.open(at: url, reason: reason, context: LAContext()), as: UTF8.self)
        #endif
    }

    func forget() throws {
        try Enclave.forget(at: url)
        try? FileManager.default.removeItem(at: ownURL)
    }

    /// Asks once before there is something to keep.
    static func turnOn() async throws {
        isAsking = true
        defer { isAsking = false }
        guard Enclave.isAvailable else { throw CoreError(message: "This iPhone cannot protect the vault") }
        do { try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Protect your vault") } catch LAError.passcodeNotSet {
            throw CoreError(message: "Set an iPhone passcode first")
        }
    }
}

func isCancelled(_ error: any Error) -> Bool {
    switch error {
    case is CancellationError, LAError.userCancel, LAError.appCancel, LAError.systemCancel: true
    default: false
    }
}
