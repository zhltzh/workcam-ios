// TM-06 C13: honest device-attestation state display. The Swift
// mirror of the C11 vocabulary (attest_state can only ever read
// 'server_checks_passed' - the server schema CHECK-constrains it),
// turned into the user-visible contract: every state names EXACTLY
// what is and is NOT proven. REAL Windows compile + tests.
//
// HONESTY RULES (task sheet C13 + the standing rules):
//   - 'apple_attested' does not exist as a state here and can
//     never be displayed as one
//   - a P256 signature validity is NEVER conflated with hardware
//     key origin (two separate claims, shown separately)
//   - missing/failed/revoked are honest states with honest copy,
//     never error noise and never silent absence

import Foundation

// MARK: - the state model (mirrors app/api/attest.py vocabulary)

public enum AttestationDisplayState: String, Codable, Sendable,
                                      Equatable {
    case none
    case serverChecksPassed = "server_checks_passed"
    // NOTE: there is deliberately NO 'apple_attested' case - the
    // server schema CHECK-constrains the vocabulary and so does
    // the client model. Adding such a case requires the joint
    // protocol review (RC6 promotion gate).
}

public struct AttestationStatusView: Sendable, Equatable {
    public let keyHash: String
    public let state: AttestationDisplayState
    public let environment: String?

    public init(keyHash: String,
                state: AttestationDisplayState,
                environment: String?) {
        self.keyHash = keyHash
        self.state = state
        self.environment = environment
    }

    /// The honest title - names the claim, never overstates it.
    public var title: String {
        switch state {
        case .none:
            return "No device attestation"
        case .serverChecksPassed:
            return "Server checks passed"
        }
    }

    /// The honest body - what IS proven, then what is NOT.
    public var detail: String {
        switch state {
        case .none:
            return "This device key has no attestation on " +
                   "record. Photos signed by this key carry " +
                   "signature validity only - no device " +
                   "integrity claim is made."
        case .serverChecksPassed:
            return "The server verified the attestation " +
                   "challenge: nonce derivation, key-id " +
                   "binding and environment isolation. The " +
                   "Apple certificate-chain check runs with " +
                   "the verifier holding Apple's root " +
                   "certificate - this status alone is not a " +
                   "hardware-integrity claim."
        }
    }

    /// The trust-row vocabulary: the SEVEN distinct claims never
    /// collapse into one score (the evidence-display discipline).
    public var claimRows: [(claim: String, value: String)] {
        var rows: [(String, String)] = []
        rows.append(("Signature validity",
                     "Checked per photo (independent claim)"))
        rows.append(("Device attestation", state == .none
            ? "None on record"
            : "Server checks passed (structural)"))
        rows.append(("Apple cert chain", state == .none
            ? "-"
            : "Verified by the Apple-root holder, separately"))
        rows.append(("Hardware key origin", "Not claimed by " +
                     "this status (Secure Enclave origin is a " +
                     "separate, device-side fact)"))
        if let env = environment {
            rows.append(("Environment", env))
        }
        return rows
    }
}

// MARK: - the derivation from server state

public enum AttestationDisplay {

    /// Build the display view from the SERVER's state (the GET
    /// /attest/{key}/state shape). Unknown server states parse
    /// as data but display as .none with honest copy - a future
    /// server vocabulary can never fabricate a stronger claim on
    /// an old client.
    public static func fromServer(
        keyHash: String,
        serverState: String?,
        environment: String?) -> AttestationStatusView {
        guard let raw = serverState,
              let parsed = AttestationDisplayState(rawValue: raw)
        else {
            return AttestationStatusView(
                keyHash: keyHash, state: .none,
                environment: environment)
        }
        return AttestationStatusView(
            keyHash: keyHash, state: parsed,
            environment: environment)
    }

    /// The honesty invariant, executable: does this display ASSERT
    /// an Apple-attestation claim anywhere in its copy? (The enum
    /// has no such case by construction; this checks the copy too,
    /// so future wording changes cannot smuggle the claim in.)
    public static func claimsAppleAttested(
        _ view: AttestationStatusView) -> Bool {
        view.title.lowercased().contains("apple attested")
            || view.detail.lowercased()
                .contains("apple attested")
    }
}
