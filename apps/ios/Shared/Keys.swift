import Foundation
import LocalAuthentication

/// The vault and owner secrets, which only Face ID or the iPhone's passcode opens.
struct Keys {
    let core: Core
    private var url: URL { core.dir.appending(path: "keys") }
    /// Holds the epoch of the kept keys.
    private var epochURL: URL { core.dir.appending(path: "keys-epoch") }

    /// Whether Face ID's sheet is up, which makes the app inactive too.
    private(set) static var isAsking = false

    init(_ core: Core) { self.core = core }

    /// False when this iPhone joined without the right to approve.
    var isHere: Bool { FileManager.default.fileExists(atPath: url.path) }

    // The simulator has no Secure Enclave keys that ask for Face ID, so there they are in a plain file.
    func keep(_ keys: String) async throws {
        let epoch = try await core.status().epoch
        #if targetEnvironment(simulator)
        try Data(keys.utf8).write(to: url)
        #else
        try Enclave.keep(secret: Data(keys.utf8), at: url)
        #endif
        try Data(String(epoch).utf8).write(to: epochURL)
    }

    /// Asks for Face ID. Keys from before another device changed the phrase are renewed on the way.
    func open(_ reason: String) async throws -> String {
        let keys = try await ask(reason)
        // Without the file, renewing does nothing to keys that are new.
        let kept = (try? String(contentsOf: epochURL, encoding: .utf8)).flatMap(Int.init) ?? -1
        guard try await core.status().epoch > kept else { return keys }
        let renewed = try await core.renew(keys: keys)
        try await keep(renewed)
        return renewed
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
        try? FileManager.default.removeItem(at: epochURL)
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
