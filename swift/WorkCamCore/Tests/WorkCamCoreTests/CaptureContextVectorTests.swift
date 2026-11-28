// TM-05 C02/C03: Swift consumption of the SHARED capture-context
// vectors (the Python parity suite runs the same file). REAL
// Windows execution. Burst-isolation + freshness pinned here too.

import XCTest
import WorkCamEvidence      // JSONValue (raw probe)
import WorkCamModels

final class CaptureContextVectorTests: XCTestCase {

    private struct VectorDoc: Decodable {
        let version: String
        let cases: [VectorCase]

        struct VectorCase: Decodable {
            let name: String
            /// Raw JSON: some vectors DELIBERATELY carry invalid
            /// wire (the refusal cases), so the case decodes as
            /// data first and the context is probed per-case.
            let context: JSONValue
            let expect: Expect

            struct Expect: Decodable {
                let signing: String
                let freshness: String
            }
        }
    }

    private func load() throws -> VectorDoc {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: type(of: self))
        #endif
        let url = try XCTUnwrap(bundle.url(
            forResource: "capture-context-vectors",
            withExtension: "json"),
            "capture-context-vectors.json missing from test " +
            "resources - regenerate via backend/tools/" +
            "gen_capture_vectors.py and copy")
        return try JSONDecoder().decode(
            VectorDoc.self, from: Data(contentsOf: url))
    }

    private struct WireFailure: Error, CustomStringConvertible {
        let description: String
    }

    private func probe(_ raw: JSONValue)
            -> Result<CaptureContext, WireFailure> {
        do {
            let data = try JSONEncoder().encode(raw)
            let outcome = try CaptureContextParsing.decode(data)
            switch outcome {
            case .known(let ctx):
                return .success(ctx)
            case .unknownSchema(let version):
                return .failure(WireFailure(
                    description: "unknown_schema:" + version))
            }
        } catch {
            return .failure(WireFailure(
                description: "not_a_capture_context"))
        }
    }

    private func freshnessString(
        _ verdict: LocationSnapshotVerdict) -> String {
        switch verdict {
        case .fresh: return "fresh"
        case .acceptable(let a):
            return "acceptable:\(trim(a))"
        case .stale(let a): return "stale:\(trim(a))"
        case .unknownAge: return "unknown_age"
        case .notApplicable: return "not_applicable"
        }
    }

    /// Match the Python %g formatting for round numbers (30 -> "30",
    /// 15.1 -> "15.1").
    private func trim(_ v: Double) -> String {
        v == v.rounded() && abs(v) < 1e15
            ? String(Int(v))
            : String(format: "%g", v)
    }

    func test_all_shared_vectors_produce_identical_verdicts()
            throws {
        let doc = try load()
        XCTAssertEqual(doc.version, "capture-context-vectors/1.0")
        XCTAssertGreaterThanOrEqual(doc.cases.count, 16)
        var refusalsChecked = 0
        for c in doc.cases {
            let probed = probe(c.context)
            switch probed {
            case .failure(let wireFailure) where
                    c.expect.signing.hasPrefix("refused:"):
                // the decode/probe layer refused: the vector's
                // expected refusal name must match the layer's
                // vocabulary
                let expected = String(
                    c.expect.signing.dropFirst("refused:".count))
                XCTAssertTrue(
                    wireFailure.description
                        .hasPrefix(expected) ||
                    expected == "not_a_capture_context",
                    "\(c.name): expected \(expected), " +
                    "got \(wireFailure.description)")
                refusalsChecked += 1
                continue
            case .failure(let unexpected):
                XCTFail("\(c.name): unexpected decode failure " +
                        "\(unexpected)")
                continue
            default:
                break
            }
            let ctx = try probed.get()

            // signing gate
            if c.expect.signing == "ok" {
                XCTAssertNoThrow(
                    try ctx.validateForSigning(),
                    "\(c.name): expected ok")
            } else {
                let expected = String(
                    c.expect.signing.dropFirst("refused:".count))
                XCTAssertThrowsError(
                    try ctx.validateForSigning(),
                    c.name) { error in
                    let got = refusalName(error, c.name)
                    XCTAssertTrue(got.hasPrefix(expected),
                        "\(c.name): expected \(expected), " +
                        "got \(got)")
                }
                refusalsChecked += 1
            }
            // freshness verdict
            let verdict = LocationSnapshotPolicy.evaluate(ctx)
            XCTAssertEqual(freshnessString(verdict),
                           c.expect.freshness,
                           "\(c.name): freshness mismatch")
        }
        XCTAssertGreaterThanOrEqual(refusalsChecked, 5)
    }

    private func refusalName(_ error: Error,
                             _ caseName: String) -> String {
        if case CaptureContext.ValidationError.emptyPhotoID = error {
            return "empty_photo_id"
        }
        if case CaptureContext.ValidationError.emptySessionID
                = error {
            return "empty_session_id"
        }
        if case CaptureContext.ValidationError
                .latitudeOutOfRange = error {
            return "latitude_out_of_range"
        }
        if case CaptureContext.ValidationError
                .longitudeOutOfRange = error {
            return "longitude_out_of_range"
        }
        if case CaptureContext.ValidationError
                .negativeAccuracy = error {
            return "negative_accuracy"
        }
        if case CaptureContext.ValidationError
                .nonFiniteCoordinate = error {
            return "non_finite_coordinate"
        }
        // decode-layer failures (unknown schema / broken wire)
        return "not_a_capture_context_or_unknown_schema:" +
            String(describing: error)
    }

    func test_unknown_schema_refused_via_the_probe() throws {
        let future = Data("""
        {"context_schema":"capture-context/2","photo_id":"x",
         "capture_session_id":"s","sample_time":0,
         "sample_time_trust":"device_claimed",
         "location":{"kind":"missing","reason":"no_fix_yet"},
         "device_model":null}
        """.utf8)
        let outcome = try CaptureContextParsing.decode(future)
        XCTAssertEqual(outcome,
            .unknownSchema(rawVersion: "capture-context/2"))
    }

    func test_burst_reused_fix_ages_monotonically() {
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let fix = t0.addingTimeInterval(-10)
        func burst(_ i: Int) -> CaptureContext {
            CaptureContext(
                photoID: "burst-\(i)",
                captureSessionID: "sess-burst",
                sampleTime: t0.addingTimeInterval(
                    Double(i) * 30),
                location: .present(
                    latitude: 40, longitude: -3, accuracyM: 5,
                    source: .coreLocationGNSS, fixTime: fix))
        }
        let verdicts = LocationSnapshotPolicy.burstVerdicts(
            (0..<4).map(burst))
        let kinds = verdicts.map { kind(of: $0) }
        // ages against the SAME reused fix: 10s, 40s, 70s, 100s -
        // fresh -> acceptable -> stale -> stale. Never improves.
        XCTAssertEqual(kinds,
                       ["fresh", "acceptable", "stale", "stale"])
    }

    private func kind(of v: LocationSnapshotVerdict) -> String {
        switch v {
        case .fresh: return "fresh"
        case .acceptable: return "acceptable"
        case .stale: return "stale"
        case .unknownAge: return "unknown_age"
        case .notApplicable: return "not_applicable"
        }
    }
}
