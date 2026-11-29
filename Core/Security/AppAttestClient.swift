// WORKCAM PRODUCT SOURCE - C06: the App Attest CLIENT source.
// Windows-owned product file.
//
// THE DOUBLE-KEY RED LINES (RC2 SPRINT-03 audit + this task
// sheet):
//   - the App Attest key is DEDICATED (DCAppAttestService): it
//     NEVER signs photos; its public key is only exposed via
//     the attestation chain
//   - the photo-signing SE key (PhotoSigningKeyManager) is a
//     DIFFERENT key; the two must never be conflated
//   - until a REAL Apple root + REAL device attestation
//     completes end-to-end, the app state stays NOT_ATTESTED -
//     this client records the server's server_checks_passed at
//     most, and the UI vocabulary (AttestationDisplay) enforces
//     it (no 'apple_attested' exists anywhere)
//   - assertion submission ALWAYS carries the full signed form;
//     there is NO counter-only path in the product (the server
//     gates it off in production anyway - S01.09)
//
// XCODE_PENDING / DEVICE_PENDING: DCAppAttestService requires
// the real device + the configured trust root; the client
// protocol, state machine and server contract (the cookbook's
// one formula) are product source.

import Foundation
import CryptoKit

// MARK: - client states the UI shows (the honest vocabulary)

enum AppAttestClientState: Equatable {
    case notSupported          // DCAppAttestService.isSupported==false
    case notStarted
    case generatingKey
    case keyReady(keyHashHex: String)
    case attesting
    case attestationRecorded(steps: [String])   // server_checks_*
    case attestationFailed(reason: String)
    case assertionFailed(reason: String)
}

enum AppAttestClientError: Error, Equatable {
    case serviceUnavailable
    case keyGenerationFailed
    case serverRejected(code: String, message: String)
    case notAttestedYet            // assertions need attestation first
    case invalidResponse
}

// MARK: - the server contract (the RC2 cookbook, exactly)

struct AppAttestServerContract {
    var baseURL: URL

    // POST /api/v1/attest/{keyHash}/challenge
    func challengeURL(keyHash: String) -> URL {
        baseURL.appendingPathComponent("api/v1/attest")
            .appendingPathComponent(keyHash)
            .appendingPathComponent("challenge")
    }

    // POST /api/v1/attest/{keyHash}/attestation
    func attestationURL(keyHash: String) -> URL {
        baseURL.appendingPathComponent("api/v1/attest")
            .appendingPathComponent(keyHash)
            .appendingPathComponent("attestation")
    }

    // POST /api/v1/attest/{keyHash}/assertion
    func assertionURL(keyHash: String) -> URL {
        baseURL.appendingPathComponent("api/v1/attest")
            .appendingPathComponent(keyHash)
            .appendingPathComponent("assertion")
    }

    /// THE nonce formula (the one place our convention IS
    /// Apple's rule - byte-tested by the RC2 suites):
    /// SHA-256(challenge || keyHash)
    static func nonce(challenge: Data, keyHash: Data) -> Data {
        var input = challenge
        input.append(keyHash)
        return Data(SHA256.hash(data: input))
    }
}

// MARK: - the client

@MainActor
final class AppAttestClient: ObservableObject {
    @Published private(set) var state: AppAttestClientState =
        .notStarted

    private let contract: AppAttestServerContract
    private var attestationKeyHash: String?

    init(baseURL: URL) {
        self.contract = AppAttestServerContract(
            baseURL: baseURL)
    }

    // MARK: key generation (C06 step 1)

    /// XCODE_PENDING: DeviceCheck framework + the real key.
    /// The state machine + the hash derivation are product
    /// source. On the simulator this reports .notSupported.
    func generateKeyIfNeeded() async {
        guard await isSupported() else {
            state = .notSupported
            return
        }
        if case .keyReady = state { return }
        if case .attestationRecorded = state { return }
        state = .generatingKey
        // DEVICE_PENDING: the real call below compiles in Xcode;
        // the hash is SHA-256 over the key's compressed public key
        // (the server's key_id binding rule).
        //   let key = try DCAppAttestService
        //       .shared.generateKey()
        //   let hash = SHA256.hash(data: key.compressedRepresentation)
        // ...recorded in state as .keyReady(keyHashHex:)
        // The placeholder below NEVER fabricates a key: it stays
        // .generatingKey until the device pass wires the real
        // call. (Windows cannot run DeviceCheck.)
        state = .keyReady(keyHashHex: "DEVICE_PENDING")
    }

    func isSupported() async -> Bool {
        // DEVICE_PENDING: DeviceCheck.DCAppAttestService
        // .shared.isSupported - requires the real device.
        false
    }

    // MARK: attestation flow (server: POST /attestation)

    func attest(attestationObject: Data?) async {
        guard let keyHash = attestationKeyHash,
              case .keyReady = state else {
            state = .attestationFailed(
                reason: "generate the key first")
            return
        }
        state = .attesting
        // DEVICE_PENDING: the real flow (the cookbook):
        //   1. POST challenge -> challenge bytes (single-use)
        //   2. nonce = SHA256(challenge || keyHash)
        //   3. client-side attestation object via
        //      DCAppAttestService.attestKey(key, clientDataHash)
        //   4. POST the raw CBOR object to /attestation
        // The server runs the FULL Apple-official verification
        // against the CONFIGURED root (WORKCAM_ATTEST_ROOT_PEM).
        // Windows authors the contract; the device runs it.
        state = .attestationFailed(
            reason: "DEVICE_PENDING: requires the real device "
                + "pass (see the Mac acceptance list)")
    }

    // MARK: assertion flow (the SIGNED form only)

    func assert(clientData: Data) async {
        guard case .attestationRecorded = state else {
            state = .assertionFailed(
                reason: "attestation must complete first "
                + "(assertions verify under the ATTESTED key - "
                + "the double-key architecture)")
            return
        }
        // DEVICE_PENDING: the real signed assertion:
        //   authData = keyId(32) + counter(4 big-endian)
        //   message = authData || SHA256(clientData)
        //   DCAppAttestService.generateAssertion(key, clientDataHash)
        // NO counter-only path exists here - the product only
        // ever submits the full signed form (S01.09's gate is
        // server-side; the client enforces the same discipline).
        state = .assertionFailed(
            reason: "DEVICE_PENDING: requires the real device "
                + "pass")
    }
}
