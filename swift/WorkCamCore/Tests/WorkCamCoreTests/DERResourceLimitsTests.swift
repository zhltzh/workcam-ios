// DT-03 A02: the DER walker's resource limits - the DoS-shaped
// inputs refuse BY NAME: the oversize token, the recursion
// bomb (deep nesting), the million-tag stream, the lying
// length field. Nothing spins, nothing overflows the stack.

import XCTest
@testable import WorkCamTime

final class DERResourceLimitsTests: XCTestCase {

    private func seq(_ inner: Data) -> Data {
        var out = Data([0x30])
        // the long-form length when the payload passes 255
        // (the naive UInt8(count) crashes past one byte - the
        // test helper must build honest DER at every depth)
        if inner.count < 0x80 {
            out.append(UInt8(inner.count))
        } else if inner.count <= 0xFF {
            out.append(0x81)
            out.append(UInt8(inner.count))
        } else {
            let v = inner.count
            out.append(0x82)
            out.append(UInt8((v >> 8) & 0xFF))
            out.append(UInt8(v & 0xFF))
        }
        out.append(inner)
        return out
    }

    func test_the_oversize_token_refuses() {
        // 16 MiB + 1: the size gate fires BEFORE any walk
        var bomb = Data(count: RFC3161Candidate.maxTokenBytes + 1)
        bomb[0] = 0x30
        XCTAssertThrowsError(
            try RFC3161Candidate.parseTSTInfo(bomb)) { e in
            guard case let .tooLarge(what, limit) = e
                    as? RFC3161Candidate.ParseError else {
                return XCTFail("wrong error: \(e)")
            }
            XCTAssertEqual(what, "token")
            XCTAssertEqual(limit, RFC3161Candidate.maxTokenBytes)
        }
    }

    func test_the_recursion_bomb_refuses_at_the_depth_gate() {
        // 200 nested SEQUENCEs - far past the 64-level gate; the
        // 4-byte payload must never reach the stack
        var bomb = Data([0x05, 0x00])      // the innermost NULL
        for _ in 0..<200 {
            bomb = seq(bomb)
        }
        XCTAssertThrowsError(
            try RFC3161Candidate.parseTSTInfo(bomb)) { e in
            guard case let .tooDeep(depth) = e
                    as? RFC3161Candidate.ParseError else {
                return XCTFail("wrong error: \(e)")
            }
            XCTAssertGreaterThan(depth,
                RFC3161Candidate.maxNestingDepth - 1)
        }
    }

    func test_a_honest_depth_still_parses() {
        // 32 nested levels: inside the gate, no refusal
        var nested = Data([0x05, 0x00])
        for _ in 0..<32 {
            nested = seq(nested)
        }
        // it is not a TSTInfo -> tstInfoNotFound, NOT tooDeep
        XCTAssertThrowsError(
            try RFC3161Candidate.parseTSTInfo(nested)) { e in
            XCTAssertEqual(
                e as? RFC3161Candidate.ParseError,
                .tstInfoNotFound)
        }
    }

    func test_the_million_tag_stream_refuses_by_count() {
        // 20_001 one-byte booleans inside one sequence: the
        // per-level count gate fires (10_000)
        let tags = Data(count: 20_001)
        var body = Data([0x30])
        // long form length: 20_001 = 0x4E21
        body.append(0x81)
        body.append(0x81)      // 0x80 | 1 length-byte
        // NOTE: 20_001 needs TWO length bytes - 0x82, 0x4E, 0x21
        body = Data([0x30, 0x82, 0x4E, 0x21])
        body.append(Data(count: 20_001))
        XCTAssertThrowsError(
            try RFC3161Candidate.parseTSTInfo(body)) { e in
            guard case let .tooLarge(what, _) = e
                    as? RFC3161Candidate.ParseError else {
                return XCTFail("wrong error: \(e)")
            }
            XCTAssertEqual(what, "elements-per-level")
        }
    }

    func test_the_lying_length_refuses() {
        // a 5-byte SEQUENCE claiming 1 MiB of content: the
        // truncated/lying gate
        let lie = Data([0x30, 0x84, 0x00, 0x10, 0x00, 0x00])
        XCTAssertThrowsError(
            try RFC3161Candidate.parseTSTInfo(lie)) { e in
            guard case .truncated = e
                    as? RFC3161Candidate.ParseError else {
                return XCTFail("wrong error: \(e)")
            }
        }
        // and a legal length under the element ceiling that
        // STILL exceeds the token gate: maxElementBytes bound
        let huge = Data([0x30, 0x82, 0xFF, 0xFF])   // claims 64KB+
        XCTAssertThrowsError(
            try RFC3161Candidate.parseTSTInfo(huge)) { e in
            guard case .truncated = e
                    as? RFC3161Candidate.ParseError else {
                return XCTFail("wrong error: \(e)")
            }
        }
    }

    /// A02's regression proof: the REAL token from the OO-02
    /// suite still parses under the limits - the gates never
    /// refuse the honest shape (the imprint carries the REAL
    /// RFC3161 AlgorithmIdentifier form the A10 cross proved).
    func test_the_honest_token_still_parses() throws {
        func tlv(_ tag: UInt8, _ payload: Data) -> Data {
            var out = Data([tag])
            if payload.count < 0x80 {
                out.append(UInt8(payload.count))
            } else {
                var len = payload.count
                var bytes: [UInt8] = []
                while len > 0 {
                    bytes.insert(UInt8(len & 0xFF), at: 0)
                    len >>= 8
                }
                out.append(UInt8(0x80 | bytes.count))
                out.append(contentsOf: bytes)
            }
            out.append(payload)
            return out
        }
        func integer(_ value: Int) -> Data {
            var bytes = Data()
            var v = value
            if v == 0 { return tlv(0x02, Data([0])) }
            while v > 0 {
                bytes.insert(Data([UInt8(v & 0xFF)])[0], at: 0)
                v >>= 8
            }
            if bytes[0] & 0x80 != 0 { bytes.insert(0, at: 0) }
            return tlv(0x02, bytes)
        }
        var fields = Data()
        fields += integer(1)
        fields += Data([0x06, 0x03, 0x2A, 0x03, 0x04])
        let algId = Data([0x06, 0x09, 0x60, 0x86, 0x48, 0x01,
                          0x65, 0x03, 0x04, 0x02, 0x01])
            + Data([0x05, 0x00])
        var imprintSeq = tlv(0x30, algId)
        imprintSeq += tlv(0x04, Data(repeating: 0xAB, count: 8))
        fields += tlv(0x30, imprintSeq)
        fields += integer(0x2A)
        fields += tlv(23, Data("260705120000".utf8)
            + Data([0x5A]))
        let token = tlv(0x30, fields)
        let info = try RFC3161Candidate.parseTSTInfo(token)
        XCTAssertEqual(info.version, 1)
        XCTAssertEqual(info.serialNumber, Data([0x2A]))
    }
}
