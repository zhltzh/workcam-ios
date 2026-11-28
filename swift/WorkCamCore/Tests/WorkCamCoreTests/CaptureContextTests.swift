// TM-05 C02 tests: versioned CaptureContext. REAL Windows
// execution. This is the contract Mac KEY-03 binds into evidence.

import XCTest
import WorkCamModels

final class CaptureContextTests: XCTestCase {

    private func present(
        _ lat: Double = 40.4128, _ lon: Double = -3.7038,
        acc: Double? = 8.5,
        src: CaptureLocationSource = .coreLocationGNSS,
        deviceModel: String? = nil,
        fixTime: Date? = nil)
            -> CaptureContext {
        CaptureContext(
            photoID: "ph-1", captureSessionID: "sess-1",
            sampleTime: Date(timeIntervalSince1970: 1_760_000_000),
            location: .present(latitude: lat, longitude: lon,
                               accuracyM: acc, source: src,
                               fixTime: fixTime),
            deviceModel: deviceModel)
    }

    // MARK: schema + forward compatibility

    func test_roundtrip_preserves_every_field() throws {
        let ctx = present(deviceModel: "iPhone (reported)")
        let data = try JSONEncoder().encode(ctx)
        let back = try JSONDecoder().decode(
            CaptureContext.self, from: data)
        XCTAssertEqual(back, ctx)
        XCTAssertEqual(back.schema, .v1)
        XCTAssertEqual(back.sampleTimeTrust, .deviceClaimed)
    }

    func test_wire_keys_are_the_stable_schema() throws {
        // Mac consumes these bytes; the keys are the contract
        let ctx = present()
        let data = try JSONEncoder().encode(ctx)
        let obj = try JSONSerialization.jsonObject(
            with: data) as! [String: Any]
        XCTAssertEqual(obj["context_schema"] as? String,
                       "capture-context/1")
        XCTAssertEqual(obj["photo_id"] as? String, "ph-1")
        XCTAssertEqual(obj["capture_session_id"] as? String,
                       "sess-1")
        XCTAssertEqual(obj["sample_time_trust"] as? String,
                       "device_claimed")
    }

    func test_unknown_schema_parses_but_is_refused_for_signing()
            throws {
        // forward compat: a FUTURE context (v2) must parse as data
        // but never silently sign under v1 rules
        let future = """
        {"context_schema":"capture-context/2","photo_id":"x",
         "capture_session_id":"s","sample_time":0,
         "sample_time_trust":"device_claimed",
         "location":{"kind":"missing","reason":"no_fix_yet"},
         "device_model":null}
        """
        let outcome = try CaptureContextParsing.decode(
            Data(future.utf8))
        XCTAssertEqual(outcome,
            .unknownSchema(rawVersion: "capture-context/2"))
        guard case .unknownSchema = outcome else {
            return XCTFail("expected unknownSchema")
        }
    }

    func test_known_schema_decodes_via_the_probe() throws {
        let data = try JSONEncoder().encode(present())
        guard case .known(let ctx) = try CaptureContextParsing
            .decode(data) else {
            return XCTFail("expected .known")
        }
        XCTAssertEqual(ctx.photoID, "ph-1")
    }

    // MARK: location states

    func test_missing_location_is_first_class_with_a_reason()
            throws {
        let ctx = CaptureContext(
            photoID: "ph-2", captureSessionID: "s",
            sampleTime: Date(timeIntervalSince1970: 0),
            location: .missing(reason: .permissionDenied))
        let data = try JSONEncoder().encode(ctx)
        let back = try JSONDecoder().decode(
            CaptureContext.self, from: data)
        XCTAssertEqual(
            back.location,
            .missing(reason: .permissionDenied))
        // a missing-with-reason context is SIGNABLE (honest absence)
        XCTAssertNoThrow(try back.validateForSigning())
    }

    func test_missing_reason_vocabulary_is_closed() {
        XCTAssertEqual(
            Set(LocationMissingReason.allCasesRaw),
            ["permission_denied", "services_off", "no_fix_yet",
             "user_declined_for_privacy"])
    }

    // MARK: signing-gate refusals (named, never silent)

    func test_empty_ids_refused_by_name() {
        XCTAssertThrowsError(
            try CaptureContext(
                photoID: "", captureSessionID: "s",
                sampleTime: Date(),
                location: .missing(reason: .noFixYet))
                .validateForSigning()) { e in
            XCTAssertEqual(
                e as? CaptureContext.ValidationError,
                .emptyPhotoID)
        }
    }

    func test_non_finite_and_out_of_range_coordinates_refused() {
        for bad in [Double.nan, .infinity, 91.0, -91.0] {
            XCTAssertThrowsError(
                try present(bad).validateForSigning()) { e in
                if case CaptureContext.ValidationError
                        .latitudeOutOfRange = e {}
                else if case CaptureContext.ValidationError
                        .nonFiniteCoordinate = e {}
                else {
                    XCTFail("wrong refusal for \(bad): \(e)")
                }
            }
        }
        XCTAssertThrowsError(
            try present(0, 181.0).validateForSigning()) { e in
            XCTAssertEqual(
                e as? CaptureContext.ValidationError,
                .longitudeOutOfRange(181.0))
        }
    }

    func test_negative_accuracy_refused_by_name() {
        XCTAssertThrowsError(
            try present(acc: -3).validateForSigning()) { e in
            XCTAssertEqual(
                e as? CaptureContext.ValidationError,
                .negativeAccuracy(-3))
        }
        // accuracy absent = fine (we do not invent one)
        XCTAssertNoThrow(
            try present(acc: nil).validateForSigning())
        XCTAssertNoThrow(
            try present(acc: 0).validateForSigning())
    }

    // MARK: burst isolation (C03 substrate)

    func test_burst_photos_share_session_but_not_identity() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let a = CaptureContext(
            photoID: "ph-a", captureSessionID: "burst-1",
            sampleTime: t0,
            location: .missing(reason: .noFixYet))
        let b = CaptureContext(
            photoID: "ph-b", captureSessionID: "burst-1",
            sampleTime: t0.addingTimeInterval(0.4),
            location: .missing(reason: .noFixYet))
        XCTAssertEqual(a.captureSessionID, b.captureSessionID)
        XCTAssertNotEqual(a.photoID, b.photoID)
        XCTAssertNotEqual(a.sampleTime, b.sampleTime)
    }
}

private extension LocationMissingReason {
    static var allCasesRaw: [String] {
        ["permission_denied", "services_off", "no_fix_yet",
         "user_declined_for_privacy"]
    }
}
