// UO-01 J03 (the H03 residue): the nameplate business-flow glue
// - the pure step between the recognized text lines and the
// confirmation sheet's candidate list. The Vision recognition
// itself stays the Apple device leg (TextRecognitionService,
// XCODE_PENDING); THIS component is the parsing pipeline that
// turns the recognized lines into STRUCTURED candidates, each
// carrying its provenance and mapped onto the confirmed-text
// store's closed field vocabulary.
//
// THE RED LINES:
//   - nothing here is searchable: the candidates are MACHINE
//     SUGGESTIONS; the only path into the store is the human
//     confirmation (the OCRContract's rule)
//   - the field kinds map onto the store's CLOSED vocabulary -
//     a value the store cannot hold is surfaced as "other" with
//     the raw kind in the provenance, never dropped silently
//   - an empty recognition result flows as an EMPTY candidate
//     list (the sheet's honest "no candidates" state) - never a
//     fabricated suggestion

import Foundation

public enum NameplateFlow {

    /// One machine suggestion for the confirmation sheet -
    /// (the confirmed store's kind, the suggested text, and the
    /// provenance the sheet shows beside it).
    public struct Suggestion: Sendable, Equatable {
        public let storeKind: String
        public let text: String
        public let provenance: String

        public init(storeKind: String, text: String,
                    provenance: String) {
            self.storeKind = storeKind
            self.text = text
            self.provenance = provenance
        }
    }

    /// The confirmed-text store's closed field vocabulary
    /// (mirrors the v5 schema CHECK - the single source of truth
    /// for what the sheet may offer).
    public static let storeKinds: Set<String> = [
        "serial_number", "model_plate", "measurement_reading",
        "location_label", "date_code", "barcode_text", "other",
    ]

    /// Turn the recognized nameplate text into the sheet's
    /// candidate list: the model, the serial numbers, and the
    /// electrical readings (voltage/current/power/frequency),
    /// each mapped onto the store vocabulary.
    public static func suggestions(
            fromRecognizedText text: String) -> [Suggestion] {
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var out: [Suggestion] = []

        if let model = NameplateParsing.parseModel(
                from: trimmed) {
            out.append(Suggestion(
                storeKind: "model_plate",
                text: model.value,
                provenance: "model from \"\(model.sourceLine)\""))
        }
        for serial in NameplateParsing.parseSerial(
                from: trimmed) {
            out.append(Suggestion(
                storeKind: "serial_number",
                text: serial.value,
                provenance: "serial from \"\(serial.sourceLine)\""))
        }
        for field in NameplateParsing.parseElectrical(
                from: trimmed) {
            let kind = electricalKind(field.kind)
            out.append(Suggestion(
                storeKind: kind,
                text: field.value,
                provenance: "\(field.kind.rawValue) from "
                    + "\"\(field.sourceLine)\""))
        }
        return out
    }

    /// The electrical kinds map: the readings ride
    /// measurement_reading with the raw kind named in the
    /// provenance; the unit-only lines ride "other" (the store
    /// has no unit kind - never silently dropped).
    private static func electricalKind(
            _ kind: NameplateParsing.FieldCandidate.FieldKind
    ) -> String {
        switch kind {
        case .voltage, .current, .power, .frequency:
            return "measurement_reading"
        case .unit, .model, .serialNumber:
            return "other"
        }
    }
}
