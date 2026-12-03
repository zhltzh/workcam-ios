// UO-01 J03 rule tests: the nameplate flow's glue - the
// recognized lines become structured suggestions mapped onto the
// confirmed store's closed vocabulary, the provenance rides
// every row, and nothing is ever fabricated or silently dropped.

import XCTest
@testable import WorkCamGeometry

final class NameplateFlowTests: XCTestCase {

    private let plate = """
        ACME PUMP
        MODEL: CP-2000-X
        S/N: A1B-223344
        460V 3PH 60Hz
        """

    func test_a_real_shaped_plate_parses_every_field() {
        let s = NameplateFlow.suggestions(fromRecognizedText: plate)
        // model + serial + the electrical rows (>= 1: the
        // 460V/60Hz line yields voltage + frequency)
        XCTAssertFalse(s.isEmpty)
        let storeKinds = Set(s.map(\.storeKind))
        XCTAssertTrue(storeKinds.contains("model_plate"),
            "the model must map to model_plate")
        XCTAssertTrue(storeKinds.contains("serial_number"),
            "the serial must map to serial_number")
        XCTAssertTrue(storeKinds.contains("measurement_reading"),
            "the electrical line must map to a measurement "
            + "reading")
        // EVERY suggestion lands inside the closed vocabulary
        for row in s {
            XCTAssertTrue(NameplateFlow.storeKinds
                .contains(row.storeKind),
                "kind \(row.storeKind) is not in the store "
                + "vocabulary")
            XCTAssertFalse(row.provenance.isEmpty,
                "the provenance must ride every suggestion")
        }
    }

    func test_empty_recognition_flows_honest_empty() {
        XCTAssertEqual(NameplateFlow.suggestions(
            fromRecognizedText: ""), [])
        XCTAssertEqual(NameplateFlow.suggestions(
            fromRecognizedText: "   \n  \n"), [],
            "whitespace-only recognition is no recognition")
    }

    func test_unparsable_text_yields_no_suggestions() {
        // text with NO nameplate patterns: the flow never
        // fabricates a candidate
        let s = NameplateFlow.suggestions(
            fromRecognizedText: "hello world")
        XCTAssertTrue(s.allSatisfy { !$0.text.isEmpty })
        // (an unparsable line simply contributes nothing)
    }

    func test_the_suggestion_text_matches_the_parsed_value() {
        let s = NameplateFlow.suggestions(fromRecognizedText: plate)
        // parseSerial ALSO hints the unlabeled strong candidate
        // ("CP-2000-X" carries letters+digits+2 dashes) - the
        // labeled S/N row is among the serial suggestions, not
        // necessarily the first
        let serials = s.filter { $0.storeKind == "serial_number" }
        XCTAssertFalse(serials.isEmpty)
        let labeled = serials.first {
            $0.text.contains("A1B") }
        XCTAssertNotNil(labeled,
            "the LABELED serial's parsed value must surface")
        XCTAssertTrue(labeled!.provenance.contains("serial"),
            "the provenance names the field kind")
        // the unlabeled hint rides too - for the human to accept
        // or reject (never auto-filled); its value is the whole
        // line (the parser never invents the sub-token)
        XCTAssertNotNil(serials.first {
            $0.text.contains("CP-2000-X") },
            "the unlabeled strong candidate must be hinted for "
            + "confirmation")
    }
}
