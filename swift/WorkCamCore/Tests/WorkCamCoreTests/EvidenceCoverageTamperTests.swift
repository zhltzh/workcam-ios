// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 C01/C09: the V1.1
// signature COVERAGE audit + the tamper matrix. The coverage
// test documents WHAT the signature protects (and what it does
// NOT - the location lines are 'none' in V1.1 by design; V2's
// candidate covers them); the tamper test proves EVERY covered
// mutation moves the canonical bytes (a signature over them
// therefore breaks) and the newline-injection refusal holds.
//
// THE CRYPTO RED LINE (inherited from the package policy): this
// target never implements raw ECDSA/SHA - the tamper proof here
// is at the CANONICAL-BYTES layer, which is exactly the layer a
// signature commits; the math layer is the Python suite's
// cryptography-backed vectors (CrossLanguageSignatureTests
// re-verifies their SHA-256 with the platform primitive).

import XCTest
import WorkCamEvidence
import WorkCamSync

final class EvidenceCoverageTamperTests: XCTestCase {

    private func v11Record() -> EvidenceRecord {
        EvidenceRecord(
            protocolVersion: "1.1",
            recordId: "rec-001",
            sequenceNumber: 1,
            previousRecordHash: nil,
            photoHash: "aa" + String(repeating: "b", count: 62),
            captureTimestamp: "2026-12-01T08:00:00+00:00",
            deviceReportedTime: "2026-12-01T07:59:58+00:00",
            deviceId: "dev-site-1",
            location: nil,
            signature: nil, publicKeyB64: nil,
            derivativeRefs: nil, extensions: nil)
    }

    private func build(_ record: EvidenceRecord) throws -> Data {
        try CanonicalPayload.build(record).data(using: .utf8)!
    }

    // MARK: C01 - the coverage audit (what the signature commits)

    func test_C01_the_v11_coverage_is_exactly_documented() throws {
        let payload = try String(
            decoding: build(v11Record()), as: UTF8.self)
        // THE COVERED SET: the record's identity, the photo's
        // content hash, the claimed times, the device claim
        XCTAssertTrue(payload.contains("WorkCam-Sig-v1.1"))
        XCTAssertTrue(payload.contains("version=1.1"))
        XCTAssertTrue(payload.contains("record_id=rec-001"))
        XCTAssertTrue(payload.contains("sequence_number=1"))
        XCTAssertTrue(payload.contains("previous_record_hash=none"))
        XCTAssertTrue(payload.contains(
            "photo_hash=aa" + String(repeating: "b", count: 62)))
        XCTAssertTrue(payload.contains(
            "capture_timestamp=2026-12-01T08:00:00+00:00"))
        XCTAssertTrue(payload.contains(
            "device_reported_time=2026-12-01T07:59:58+00:00"))
        XCTAssertTrue(payload.contains("device_id=dev-site-1"))
        // THE HONEST GAP (V1.1's documented design): the location
        // carries 'none' - V1.1 does NOT bind coordinates into
        // the signature (one summary line, EXACTLY the Python
        // reference's 10-line canonical form); the V2 candidate
        // (REVIEW_REQUIRED, never live without review) covers
        // them per-field. Never present this absence as
        // coverage.
        XCTAssertTrue(payload.contains("location=none"))
        // the anti-ambiguity guard: no field value may inject a
        // newline (a forged multi-line value could smuggle
        // extra lines into the signed text)
        XCTAssertFalse(payload.contains("\r"))
        let lines = payload.split(separator: "\n")
        XCTAssertEqual(lines.count, 10,
            "V1.1's canonical form is EXACTLY 10 lines (the "
            + "Python reference's form - the app-side copy that "
            + "emitted 13 was defect #27, fixed)")
    }

    // MARK: C09 - the tamper matrix (every mutation moves bytes)

    func test_C09_field_tampering_moves_the_canonical_bytes()
            throws {
        let base = try build(v11Record())

        func bytes(_ mutate: (inout EvidenceRecord) -> Void)
                throws -> Data {
            var r = v11Record()
            mutate(&r)
            return try build(r)
        }

        // the record identity
        XCTAssertNotEqual(
            try bytes { $0.recordId = "rec-002" }, base)
        // the sequence (reorder protection: a later record
        // replayed as an earlier one changes the bytes)
        XCTAssertNotEqual(
            try bytes { $0.sequenceNumber = 2 }, base)
        // the hash chain link
        XCTAssertNotEqual(
            try bytes { $0.previousRecordHash =
                String(repeating: "c", count: 64) }, base)
        // THE PHOTO IDENTITY - the core of the evidence claim
        XCTAssertNotEqual(
            try bytes { $0.photoHash =
                String(repeating: "d", count: 64) }, base)
        // the claimed times (backdating moves bytes)
        XCTAssertNotEqual(
            try bytes { $0.captureTimestamp =
                "2026-12-01T09:00:00+00:00" }, base)
        XCTAssertNotEqual(
            try bytes { $0.deviceReportedTime =
                "2026-12-01T08:59:58+00:00" }, base)
        // the device claim
        XCTAssertNotEqual(
            try bytes { $0.deviceId = "dev-other" }, base)
        // the protocol version (a downgrade attempt is the typed
        // refusal, never a different payload)
        var forged = v11Record()
        forged.protocolVersion = "WorkCam-Sig-v9.9"
        XCTAssertThrowsError(try CanonicalPayload.build(forged))
    }

    func test_C09_truncation_and_reordering_change_the_bytes()
            throws {
        let payload = try String(
            decoding: build(v11Record()), as: UTF8.self)
        // the comparison base: the payload WITHOUT the trailing
        // newline (the join comparisons below rebuild the line
        // list; the trailing byte is the newline rule's own
        // commitment, pinned by the byte-count assertions)
        let core = String(payload.dropLast())
        XCTAssertEqual(payload.last, "\n",
            "the canonical form ends with exactly one newline")
        var lines = payload.split(separator: "\n")
            .map(String.init)

        // TRUNCATION: dropping the final line
        var truncated = lines
        truncated.removeLast()
        XCTAssertNotEqual(truncated.joined(separator: "\n"),
                          core)

        // REORDERING: two lines swapped is a different byte
        // string (the canonical ORDER is part of the commitment)
        var reordered = lines
        reordered.swapAt(2, 3)
        XCTAssertNotEqual(reordered.joined(separator: "\n"),
                           core)
        // sanity: swapping back restores it (the order, not the
        // content, caused the difference)
        reordered.swapAt(2, 3)
        XCTAssertEqual(reordered.joined(separator: "\n"), core)

        // A smuggled EXTRA line changes the bytes (the coverage
        // test above pins the exact line count - any addition
        // shifts it)
        lines.append("smuggled_line=1")
        XCTAssertNotEqual(
            lines.joined(separator: "\n") + "\n", payload)
    }

    func test_C09_newline_injection_is_refused_at_build_time() {
        // every covered string field refuses CR/LF - a value
        // cannot carry extra lines INTO the signed text
        var r = v11Record()
        r.deviceId = "dev-1\nsmuggled=1"
        XCTAssertThrowsError(try CanonicalPayload.build(r))

        r = v11Record()
        r.captureTimestamp = "2026-12-01T08:00:00+00:00\r"
        XCTAssertThrowsError(try CanonicalPayload.build(r))

        r = v11Record()
        r.recordId = "rec-\n001"
        XCTAssertThrowsError(try CanonicalPayload.build(r))
    }

    func test_C09_replay_of_a_payload_under_another_record()
            throws {
        // the replay shape: the SAME canonical bytes claimed for
        // a DIFFERENT photo. The record identity and the photo
        // hash are BOTH inside the covered set (proven above) -
        // so a replay under another id/hash CANNOT reuse the
        // bytes; the verifier's record-binding check (the
        // record_id <-> photo_hash <-> row triple) is the
        // offline half (W018's L1) and this test proves the
        // canonical layer gives it a forged-bytes basis: the
        // two records' bytes differ
        let original = try build(v11Record())
        var replayed = v11Record()
        replayed.recordId = "rec-OTHER"
        let replayBytes = try build(replayed)
        XCTAssertNotEqual(original, replayBytes,
            "a replay under another record id must forge new "
            + "bytes - the identity is covered")
        var otherPhoto = v11Record()
        otherPhoto.photoHash = String(repeating: "e", count: 64)
        XCTAssertNotEqual(original, try build(otherPhoto),
            "a replay over another photo's bytes must forge new "
            + "bytes - the photo hash is covered")
    }
}
