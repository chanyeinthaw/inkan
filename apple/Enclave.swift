import CryptoKit
import Foundation
import LocalAuthentication
import Security

enum Enclave {
    static var isAvailable: Bool { SecureEnclave.isAvailable }

    fileprivate enum Failure: Error { case unavailable }

    private struct Envelope: Codable {
        let kemKey, agreementKey: Data
        let kemPublic, agreementPublic: Data
        let encapsulated, ephemeralPublic: Data
        var ciphertext = Data()

        func key(kem: SymmetricKey, agreement: SharedSecret) -> SymmetricKey {
            var material = kem.withUnsafeBytes { Data($0) }
            agreement.withUnsafeBytes { material.append(contentsOf: $0) }
            var info = Data("inkan-v1 enclave".utf8)
            info.append(ephemeralPublic)
            info.append(encapsulated)
            info.append(agreementPublic)
            info.append(kemPublic)
            return HKDF<SHA256>.deriveKey(
                inputKeyMaterial: SymmetricKey(data: material), info: info, outputByteCount: 32)
        }
    }

    static func keep(secret: Data, at url: URL) throws {
        guard isAvailable else { throw Failure.unavailable }
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .userPresence], &error
        ) else { throw error!.takeRetainedValue() }

        let context = LAContext()
        context.interactionNotAllowed = true
        let kem = try SecureEnclave.MLKEM768.PrivateKey(
            accessControl: access, authenticationContext: context)
        let agreement = try SecureEnclave.P256.KeyAgreement.PrivateKey(
            accessControl: access, authenticationContext: context)

        // Only public operations on the protected keys are needed to seal.
        let result = try kem.publicKey.encapsulate()
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: agreement.publicKey)
        var envelope = Envelope(
            kemKey: kem.dataRepresentation, agreementKey: agreement.dataRepresentation,
            kemPublic: kem.publicKey.rawRepresentation, agreementPublic: agreement.publicKey.rawRepresentation,
            encapsulated: result.encapsulated, ephemeralPublic: ephemeral.publicKey.rawRepresentation)
        let key = envelope.key(kem: result.sharedSecret, agreement: shared)
        envelope.ciphertext = try ChaChaPoly.seal(secret, using: key).combined
        try write(PropertyListEncoder().encode(envelope), to: url)
    }

    static func open(at url: URL, reason: String, context: LAContext) async throws -> Data {
        guard isAvailable else { throw Failure.unavailable }
        let envelope = try PropertyListDecoder().decode(Envelope.self, from: Data(contentsOf: url))
        let ephemeral = try P256.KeyAgreement.PublicKey(rawRepresentation: envelope.ephemeralPublic)
        let box = try ChaChaPoly.SealedBox(combined: envelope.ciphertext)

        try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        // Both private operations must use this authorization without another prompt.
        let previous = context.interactionNotAllowed
        context.interactionNotAllowed = true
        defer { context.interactionNotAllowed = previous }
        let kem = try SecureEnclave.MLKEM768.PrivateKey(
            dataRepresentation: envelope.kemKey, authenticationContext: context)
        let agreement = try SecureEnclave.P256.KeyAgreement.PrivateKey(
            dataRepresentation: envelope.agreementKey, authenticationContext: context)
        let key = try envelope.key(
            kem: kem.decapsulate(envelope.encapsulated),
            agreement: agreement.sharedSecretFromKeyAgreement(with: ephemeral))
        return try ChaChaPoly.open(box, using: key)
    }

    static func forget(at url: URL) throws {
        if unlink(url.path) != 0 && errno != ENOENT { throw POSIXError(POSIXErrorCode(rawValue: errno)!) }
    }

    private static func write(_ data: Data, to url: URL) throws {
        var temp = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        let fd = Darwin.open(temp.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno)!) }
        defer { unlink(temp.path) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.close()
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try temp.setResourceValues(values)
        #endif
        guard rename(temp.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno)!) }
    }
}

#if os(macOS)
// C status codes: 0 success, 1 cancelled, 2 unavailable, 3 failed.
private func status(_ error: Error) -> Int32 {
    switch error {
    case LAError.userCancel, LAError.appCancel, LAError.systemCancel:
        return 1
    case Enclave.Failure.unavailable, LAError.passcodeNotSet:
        return 2
    default:
        return 3
    }
}

@_cdecl("inkan_enclave_keep")
public func enclaveKeep(_ path: UnsafePointer<CChar>, _ bytes: UnsafeRawPointer, _ count: Int) -> Int32 {
    do {
        try Enclave.keep(secret: Data(bytes: bytes, count: count),
                         at: URL(fileURLWithPath: String(cString: path)))
        return 0
    } catch { return status(error) }
}

// Callback runs off the main thread. Copy the bytes before returning.
@_cdecl("inkan_enclave_open")
public func enclaveOpen(
    _ path: UnsafePointer<CChar>, _ reason: UnsafePointer<CChar>, _ token: UInt,
    _ complete: @escaping @Sendable @convention(c) (UInt, Int32, UnsafeRawPointer?, Int) -> Void
) {
    let url = URL(fileURLWithPath: String(cString: path))
    let message = String(cString: reason)
    Task.detached {
        do {
            let secret = try await Enclave.open(at: url, reason: message, context: LAContext())
            secret.withUnsafeBytes { complete(token, 0, $0.baseAddress, $0.count) }
        } catch { complete(token, status(error), nil, 0) }
    }
}

@_cdecl("inkan_enclave_forget")
public func enclaveForget(_ path: UnsafePointer<CChar>) -> Int32 {
    do {
        try Enclave.forget(at: URL(fileURLWithPath: String(cString: path)))
        return 0
    } catch { return status(error) }
}
#endif
