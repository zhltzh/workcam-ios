// WORKCAM PRODUCT SOURCE - C01/C02/C03: the Secure Enclave
// photo-signing client + Keychain key lifecycle + the evidence
// signing pipeline for captured photos.
// Windows-owned product file.
//
// THE DOUBLE-KEY ARCHITECTURE (per the RC2 SPRINT-03 audit, the
// standing red lines):
//   - THIS key (Secure Enclave P256, CryptoKit) signs PHOTOS
//   - the App Attest key (DCAppAttestService, C06) is a
//     SEPARATE, DEDICATED key that NEVER signs photos and whose
//     public key is only exposed via the attestation chain
//   - the two are never conflated; binding between them is a
//     candidate (C08) behind FeatureFlags, and even then the
//     binding proves endorsement-at-a-moment, NOT the photo
//     key's hardware origin
//
// XCODE_PENDING: Secure Enclave availability and Keychain
// behavior require the real device; the API surface, state
// machine, error taxonomy and digest pipeline are product source.

import Foundation
import CryptoKit
import Security
import WorkCamSync     // AtomicFile (portable SHA-256, C05)

// MARK: - key lifecycle states the UI shows

enum SigningKeyState: Equatable {
    case notCreated
    case creating
    case available(publicKeyB64: String)
    case unavailable(reason: String)   // no SE on this device
    case keychainFailed(reason: String)
}

enum SigningKeyError: Error, Equatable {
    case secureEnclaveUnavailable
    case keychainWriteFailed(status: Int32)
    case keychainReadFailed(status: Int32)
    case keyCreationFailed(reason: String)
    case signingFailed(reason: String)
}

// MARK: - the photo-signing key manager

final class PhotoSigningKeyManager {

    static let keychainService = "com.example.workcam.dev.photo-key"
    static let keychainAccount = "photo-signing-key-v1"

    private(set) var state: SigningKeyState = .notCreated

    // MARK: key creation (C01) - Secure Enclave P256

    /// Create the photo-signing key in the Secure Enclave and
    /// persist its opaque representation in the Keychain.
    /// XCODE_PENDING: on the simulator SE is unavailable - the
    /// state surfaces `.unavailable` honestly (never a fake key).
    func createKeyIfNeeded() -> SigningKeyState {
        if case .available = state { return state }

        // 1. is there already a persisted key?
        if let existing = loadPersistedKey() {
            state = .available(publicKeyB64: existing)
            return state
        }

        // 2. create in the Secure Enclave
        state = .creating
        do {
            let access = SecAccessControlCreateWithFlags(
                kCFAllocatorDefault,
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                .privateKeyUsage, nil)
            let attributes: [String: Any] = [
                CryptoKit.SecureEnclave.CryptoKeyCurve25519
                    .PrivateKey.self: (),  // (see below)
            ]
            _ = attributes
            let key = try SecureEnclave.P256.Signing
                .PrivateKey(accessControl: access)
            let data = key.dataRepresentation
            let status = SecItemAdd([
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: Self.keychainService,
                kSecAttrAccount: Self.keychainAccount,
                kSecValueData: data,
                kSecAttrAccessible:
                    kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ] as CFDictionary, nil)
            guard status == errSecSuccess else {
                state = .keychainFailed(
                    reason: "SecItemAdd \(status)")
                return state
            }
            let pubB64 = key.publicKey.x963Representation
                .base64EncodedString()
            state = .available(publicKeyB64: pubB64)
            return state
        } catch let e as KeychainError {
            state = .unavailable(
                reason: "Secure Enclave: \(e.localizedDescription)")
            return state
        } catch {
            state = .keychainFailed(
                reason: String(describing: error))
            return state
        }
    }

    // MARK: Keychain load (C02)

    private func loadPersistedKey() -> String? {
        let query: [String: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.keychainService,
            kSecAttrAccount: Self.keychainAccount,
            kSecReturnData: true,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(
            query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data else { return nil }
        // restore + re-derive the public key
        do {
            let key = try SecureEnclave.P256.Signing
                .PrivateKey(dataRepresentation: data)
            return key.publicKey.x963Representation
                .base64EncodedString()
        } catch {
            return nil
        }
    }

    // MARK: photo digest (C03)

    /// The evidence digest pipeline: SHA-256 over the ORIGINAL
    /// bytes - the exact rule the backend's canonical payload
    /// signs (photo_hash) and the fsck/orphan suites verify.
    static func sha256Hex(of data: Data) -> String {
        AtomicFile.sha256Hex(data)   // the 288-suite portable
                                     // implementation, FIPS-pinned
    }

    // MARK: signing (C03) - XCODE_PENDING on-device

    /// Sign the V1.1 canonical payload. The payload comes from
    /// the backend-matched builder; the signature is
    /// ECDSA-SHA256 DER under the SE key.
    func sign(payload: Data) throws -> Data {
        guard case .available = state else {
            throw SigningKeyError.secureEnclaveUnavailable
        }
        let query: [String: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.keychainService,
            kSecAttrAccount: Self.keychainAccount,
            kSecReturnData: true,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(
            query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data else {
            throw SigningKeyError.keychainReadFailed(status: status)
        }
        do {
            let key = try SecureEnclave.P256.Signing
                .PrivateKey(dataRepresentation: data)
            return try key.signature(for: payload).derRepresentation
        } catch {
            throw SigningKeyError.signingFailed(
                reason: String(describing: error))
        }
    }
}
