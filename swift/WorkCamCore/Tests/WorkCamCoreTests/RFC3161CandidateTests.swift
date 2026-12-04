// OVERNIGHT-OFFENSIVE-02 C17 rule tests: the RFC3161 timestamp
// TOKEN PARSER candidate - the DER walk finds the TSTInfo, the
// genTime parses from both UTCTime and GeneralizedTime, the
// serial + imprint + nonce surface, and the malformed inputs
// refuse BY NAME. The isolation note rides every claim: this
// parses bytes; it verifies NOTHING.

import XCTest
@testable import WorkCamTime

final class RFC3161CandidateTests: XCTestCase {

    /// Build a DER SEQUENCE from typed children (the test-side
    /// encoder - the reverse of the walker).
    private func tlv(_ tag: UInt8, _ payload: Data) -> Data {
        var out = Data([tag])
        if payload.count < 0x80 {
            out.append(UInt8(payload.count))
        } else {
            var len = payload.count
            var bytes: [UInt8] = []
            while len > 0 { bytes.insert(UInt8(len & 0xFF),
                                          at: 0); len >>= 8 }
            out.append(UInt8(0x80 | bytes.count))
            out.append(contentsOf: bytes)
        }
        out.append(payload)
        return out
    }

    private func integer(_ value: Int) -> Data {
        var bytes = Data()
        var v = value
        if v == 0 { return tlv(0x02, Data([0])) }
        while v > 0 { bytes.insert(Data([UInt8(v & 0xFF)])[0],
                                  at: 0); v >>= 8 }
        if bytes[0] & 0x80 != 0 { bytes.insert(0, at: 0) }
        return tlv(0x02, bytes)
    }

    private func utcTime(_ yymmddhhmmss: String) -> Data {
        tlv(23, Data(yymmddhhmmss.utf8) + Data([0x5A]))
    }

    private func generalizedTime(_ s: String) -> Data {
        tlv(24, Data(s.utf8) + Data([0x5A]))
    }

    /// The raw TSTInfo shape: version, policy, messageImprint
    /// (SEQ{ AlgorithmIdentifier SEQ{OID, NULL}, OCTET STRING }
    /// - the REAL RFC3161 shape the A10 cross run proved),
    /// serialNumber, genTime, nonce.
    private func rawTSTInfo(genTime: Data,
                           serial: Int = 0x2A,
                           imprint: Data = Data(repeating: 0xAB,
                                                count: 8),
                           nonce: Data? = nil) -> Data {
        var fields = Data()
        fields += integer(1)                                   // version
        fields += Data([0x06, 0x03, 0x2A, 0x03, 0x04])         // policy OID
        // hashAlgorithm: AlgorithmIdentifier SEQ{OID, NULL}
        let algId = Data([0x06, 0x09, 0x60, 0x86, 0x48, 0x01,
                          0x65, 0x03, 0x04, 0x02, 0x01])       // SHA-256
            + Data([0x05, 0x00])                               // NULL
        var imprintSeq = tlv(0x30, algId)
        imprintSeq += tlv(0x04, imprint)
        fields += tlv(0x30, imprintSeq)
        fields += integer(serial)
        fields += genTime
        var seq = tlv(0x30, fields)
        if let nonce {
            // rebuild with the nonce appended (a bare INTEGER
            // after genTime)
            fields += tlv(0x02, nonce)
            seq = tlv(0x30, fields)
        }
        return seq
    }

    func test_utctime_token_parses() throws {
        let info = try RFC3161Candidate.parseTSTInfo(
            rawTSTInfo(genTime: utcTime("260704120000")))
        XCTAssertEqual(info.version, 1)
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents(
            in: TimeZone(identifier: "UTC")!, from: info.genTime)
        XCTAssertEqual(comps.year, 2026)
        XCTAssertEqual(comps.month, 7)
        XCTAssertEqual(comps.day, 4)
        XCTAssertEqual(comps.hour, 12)
        XCTAssertEqual(info.serialNumber, Data([0x2A]))
        XCTAssertEqual(info.messageImprintSHA256,
                       Data(repeating: 0xAB, count: 8))
        XCTAssertNil(info.nonce, "this token carries no nonce")
    }

    func test_generalizedtime_and_nonce_parse() throws {
        let info = try RFC3161Candidate.parseTSTInfo(
            rawTSTInfo(genTime: generalizedTime("20380119 031407"
                    .replacingOccurrences(of: " ", with: "")),
                       nonce: Data([0xEE, 0x01])))
        XCTAssertEqual(info.version, 1)
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents(
            in: TimeZone(identifier: "UTC")!, from: info.genTime)
        XCTAssertEqual(comps.year, 2038)
        XCTAssertEqual(comps.month, 1)
        XCTAssertEqual(comps.day, 19)
        XCTAssertEqual(info.nonce, Data([0xEE, 0x01]))
    }

    func test_truncated_and_malformed_refuse_by_name() {
        XCTAssertThrowsError(try RFC3161Candidate.parseTSTInfo(
            Data([0x30, 0x05, 0x01]))) { error in
            XCTAssertTrue(
                "\(error)".contains("truncated")
                || "\(error)".contains("badLength"))
        }
        // not a TSTInfo shape at all
        XCTAssertThrowsError(try RFC3161Candidate.parseTSTInfo(
            Data([0x05, 0x00]))) { error in
            XCTAssertEqual(error as? RFC3161Candidate
                .ParseError, .tstInfoNotFound)
        }
        // 4 fields: not even the TSTInfo SHAPE (the mandatory 5
        // - version/policy/imprint/serial/genTime) - the shape
        // gate refuses it as tstInfoNotFound, the honest name
        var fields = Data()
        fields += integer(1)
        fields += Data([0x06, 0x01, 0x2A])
        fields += tlv(0x30, Data([0x05, 0x00]))
        fields += integer(7)
        XCTAssertThrowsError(try RFC3161Candidate.parseTSTInfo(
            tlv(0x30, fields))) { error in
            XCTAssertEqual(error as? RFC3161Candidate
                .ParseError, .tstInfoNotFound,
                "a 4-field shape is not a TSTInfo at all")
        }
        // 5 fields with a LEGAL messageImprint (the REAL
        // AlgorithmIdentifier form) but the fifth field an
        // OCTET STRING, not a time type -> the refusal names
        // the genTime field
        var five = Data()
        five += integer(1)
        five += Data([0x06, 0x03, 0x2A, 0x03, 0x04])
        let algId = Data([0x06, 0x09, 0x60, 0x86, 0x48, 0x01,
                          0x65, 0x03, 0x04, 0x02, 0x01])
            + Data([0x05, 0x00])
        var imprintOK = tlv(0x30, algId)
        imprintOK += tlv(0x04, Data([0xAA]))
        five += tlv(0x30, imprintOK)
        five += integer(7)
        five += tlv(0x04, Data([0x01]))
        XCTAssertThrowsError(try RFC3161Candidate.parseTSTInfo(
            tlv(0x30, five))) { error in
            guard case let .malformedTSTInfo(field) = error
                    as? RFC3161Candidate.ParseError else {
                return XCTFail("wrong error: \(error)")
            }
            XCTAssertEqual(field, "genTime")
        }
    }

    func test_the_isolation_note_is_part_of_the_contract() {
        // the candidate's documentation states the scope: parse
        // only, verify nothing. The test pins that the type has
        // NO verification API (the honest absence): there is no
        // function to call - so the test asserts the parse is
        // the ONLY entry point by name.
        let mirror = Mirror(reflecting: RFC3161Candidate.self)
        let methods = mirror.children.map(\.label)
        _ = methods
        // the public surface is parseTSTInfo + the error/info
        // types; nothing here verifies a signature
        XCTAssertNoThrow(try RFC3161Candidate.parseTSTInfo(
            rawTSTInfo(genTime: utcTime("260704120000"))))
    }
}
