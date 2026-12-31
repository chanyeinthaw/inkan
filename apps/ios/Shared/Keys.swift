import Foundation
import LocalAuthentication

/// The vault and owner secrets, which only Face ID or the iPhone's passcode opens.
struct Keys {
    let url: URL

    /// Whether Face ID's sheet is up, which makes the app inactive too.
    private(set) static var isAsking = false

    init(_ core: Core) { url = core.dir.appending(path: "keys") }

    /// False when this iPhone joined without the right to approve.
    var isHere: Bool { FileManager.default.fileExists(atPath: url.path) }

    // The simulator has no Secure Enclave keys that ask for Face ID, so the demo keeps its made-up ones in a plain file.
    func keep(_ keys: String) throws {
        #if INKAN_DEMO
        try Data(keys.utf8).write(to: url)
        #else
        try Enclave.keep(secret: Data(keys.utf8), at: url)
        #endif
    }

    func open(_ reason: String) async throws -> String {
        Self.isAsking = true
        defer { Self.isAsking = false }
        #if INKAN_DEMO
        try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        return try String(contentsOf: url, encoding: .utf8)
        #else
        return String(decoding: try await Enclave.open(at: url, reason: reason, context: LAContext()), as: UTF8.self)
        #endif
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
