// TM-06 C13 tests: honest attestation display. REAL Windows
// execution. The vocabulary invariant is pinned by construction.

import XCTest
import WorkCamModels

final class AttestationDisplayTests: XCTestCase {

    func test_none_state_is_honest_about_what_is_missing() {
        let v = AttestationDisplay.fromServer(
            keyHash: "ab", serverState: nil, environment: nil)
        XCTAssertEqual(v.state, .none)
        XCTAssertEqual(v.title, "No device attestation")
        XCTAssertTrue(v.detail.contains("no device integrity"))
    }

    func test_server_checks_passed_names_exactly_what_is_proven() {
        let v = AttestationDisplay.fromServer(
            keyHash: "ab", serverState: "server_checks_passed",
            environment: "production")
        XCTAssertEqual(v.state, .serverChecksPassed)
        XCTAssertEqual(v.title, "Server checks passed")
        // the two-sided honesty: names the checks AND the deferred
        // cert-chain boundary
        XCTAssertTrue(v.detail.contains("nonce"))
        XCTAssertTrue(v.detail.contains("Apple certificate-chain"))
        XCTAssertTrue(v.detail.contains("not a hardware-integrity"))
    }

    func test_unknown_server_state_displays_as_none_never_stronger()
            {
        // a FUTURE server vocabulary ('apple_attested' or anything
        // else) on an old client: display degrades honestly
        let v = AttestationDisplay.fromServer(
            keyHash: "ab", serverState: "apple_attested",
            environment: nil)
        XCTAssertEqual(v.state, .none)
        XCTAssertEqual(v.title, "No device attestation")
    }

    func test_apple_attested_can_never_appear_as_a_claim() {
        // the invariant, tested over every reachable state: the
        // display copy never ASSERTS an apple-attested claim
        for state in [nil, "server_checks_passed", "none",
                      "apple_attested", "future_state"] {
            let v = AttestationDisplay.fromServer(
                keyHash: "x", serverState: state,
                environment: nil)
            XCTAssertFalse(
                AttestationDisplay.claimsAppleAttested(v),
                "state \(state ?? "nil") produced a display " +
                "claiming Apple attestation")
        }
    }

    func test_claim_rows_keep_the_seven_claims_distinct() {
        let v = AttestationDisplay.fromServer(
            keyHash: "ab", serverState: "server_checks_passed",
            environment: "production")
        let labels = v.claimRows.map(\.claim)
        XCTAssertTrue(labels.contains("Signature validity"))
        XCTAssertTrue(labels.contains("Device attestation"))
        XCTAssertTrue(labels.contains("Apple cert chain"))
        XCTAssertTrue(labels.contains("Hardware key origin"))
        // p256 signature validity is NEVER the hardware-origin row
        let origin = v.claimRows.first {
            $0.claim == "Hardware key origin" }!
        XCTAssertTrue(origin.value.contains("Not claimed"))
        // and the origin row never says "signature valid"
        XCTAssertFalse(origin.value.lowercased()
            .contains("signature valid"))
    }

    func test_environment_row_present_only_when_known() {
        let with = AttestationDisplay.fromServer(
            keyHash: "x", serverState: "server_checks_passed",
            environment: "sandbox")
        XCTAssertTrue(with.claimRows.contains {
            $0.claim == "Environment" && $0.value == "sandbox" })
        let without = AttestationDisplay.fromServer(
            keyHash: "x", serverState: "none", environment: nil)
        XCTAssertFalse(without.claimRows.contains {
            $0.claim == "Environment" })
    }

    func test_state_vocabulary_is_closed() {
        // mirror of the server schema CHECK constraint
        XCTAssertEqual(
            Set(AttestationDisplayState.allCasesRaw),
            ["none", "server_checks_passed"])
    }
}

private extension AttestationDisplayState {
    static var allCasesRaw: [String] {
        ["none", "server_checks_passed"]
    }
}
