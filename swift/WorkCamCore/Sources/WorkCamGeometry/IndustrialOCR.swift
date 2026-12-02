// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 E04..E12: the
// industrial nameplate OCR pre-processing and field-parsing
// layer. Pure math over GrayImage - REAL Windows verification
// on synthetic nameplates. EXPERIMENT-CANDIDATE isolation: the
// Apple Vision recognition itself (E14) is the device-side
// source (XCODE_PENDING); this layer is the candidate
// pre-processing + the deterministic parsing the confirmed
// text flows through.
//
// THE RED LINES (the E queue's own):
//   - NO fabricated recognition: the parsers NEVER invent a
//     character - an unreadable field stays absent (nil).
//   - UNCONFIRMED text never enters the index: the confirmed
//     store (v5, inherited) is the only index gate - the
//     parsers produce CANDIDATES with per-field provenance for
//     the human to confirm.
//   - No real-sample accuracy claims: synthetic grids verify
//     the algorithms; the real-sample evaluation (E15) is the
//     device/review gate.

import Foundation

// MARK: - E06/E07: the image quality assessment

public enum OCRQuality {

    public struct Assessment: Sendable, Equatable {
        public let blurScore: Double       // Laplacian variance
        public let lowLightFraction: Double
        public let glareFraction: Double
        public let verdicts: [String]
        public let readable: Bool
    }

    /// E07: the blur score - the Laplacian variance (the
    /// classic sharpness proxy; a text-scene threshold from the
    /// synthetic calibration, honest about being a CANDIDATE).
    public static func blurScore(_ image: GrayImage) -> Double {
        guard image.width > 2, image.height > 2 else { return 0 }
        var sum = 0.0
        var sumSq = 0.0
        var count = 0.0
        for y in 1..<(image.height - 1) {
            for x in 1..<(image.width - 1) {
                let c = Double(image.pixels[y * image.width + x])
                let lap = 4 * c
                    - Double(image.pixels[(y - 1) * image.width + x])
                    - Double(image.pixels[(y + 1) * image.width + x])
                    - Double(image.pixels[y * image.width + x - 1])
                    - Double(image.pixels[y * image.width + x + 1])
                sum += lap
                sumSq += lap * lap
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        let mean = sum / count
        return sumSq / count - mean * mean
    }

    /// E06/E07: the full assessment. The verdicts are the
    /// pre-processing ADVICE the capture UI shows (the
    /// assist's red line: they are PROMPTS, never blocks).
    public static func assess(
            _ image: GrayImage,
            lowLightThreshold: UInt8 = 60,
            glareThreshold: UInt8 = 245) -> Assessment {
        var dark = 0
        var bright = 0
        for p in image.pixels {
            if p < lowLightThreshold { dark += 1 }
            if p > glareThreshold { bright += 1 }
        }
        let total = Double(image.pixels.count)
        let lowLight = Double(dark) / total
        let glare = Double(bright) / total
        let blur = blurScore(image)
        var verdicts: [String] = []
        var readable = true
        if lowLight > 0.5 {
            verdicts.append(String(format:
                "Low light (%.0f%% of the frame is dark) - more "
                + "light or a closer capture would help",
                lowLight * 100))
            readable = false
        }
        if glare > 0.1 {
            verdicts.append(String(format:
                "Glare detected (%.0f%% blown-out pixels) - tilt "
                + "the camera to move the reflection off the "
                + "text", glare * 100))
            readable = false
        }
        if blur < 60 {
            verdicts.append(String(format:
                "The frame looks soft (focus score %.0f) - hold "
                + "steadier or let the lens focus settle", blur))
            readable = false
        }
        return Assessment(
            blurScore: blur,
            lowLightFraction: lowLight,
            glareFraction: glare,
            verdicts: verdicts,
            readable: readable)
    }
}

// MARK: - E04/E05: the enhancement candidates

public enum OCREnhancement {

    /// E04: the gamma lift for dark captures (the candidate:
    /// gamma 0.5 doubles the midtones; the caller reads the
    /// quality verdict first - enhancement is ADVICE).
    public static func gammaLift(_ image: GrayImage,
                                 gamma: Double = 0.5)
            -> GrayImage {
        let out = image.pixels.map { p -> UInt8 in
            let normalized = Double(p) / 255.0
            let lifted = pow(normalized, gamma)
            return UInt8(max(0, min(255, lifted * 255.0)))
        }
        return GrayImage(width: image.width,
                         height: image.height, pixels: out)
    }

    /// E05: the contrast stretch (the percentile clip - the
    /// simplest local-contrast candidate; the CLAHE family is
    /// the next candidate if the synthetic evaluation shows
    /// the global stretch is not enough).
    public static func contrastStretch(
            _ image: GrayImage,
            clipLow: Double = 0.02,
            clipHigh: Double = 0.98) -> GrayImage {
        var histogram = [Int](repeating: 0, count: 256)
        for p in image.pixels {
            histogram[Int(p)] += 1
        }
        let total = Double(image.pixels.count)
        // the clip points
        var acc = 0.0
        var lowValue = 0
        for (i, h) in histogram.enumerated() {
            acc += Double(h) / total
            if acc >= clipLow { lowValue = i; break }
        }
        acc = 0.0
        var highValue = 255
        for (i, h) in histogram.enumerated() {
            acc += Double(h) / total
            if acc >= clipHigh { highValue = i; break }
        }
        guard highValue > lowValue else { return image }
        let range = Double(highValue - lowValue)
        let out = image.pixels.map { p -> UInt8 in
            let stretched = (Double(p) - Double(lowValue))
                / range * 255.0
            return UInt8(max(0, min(255, stretched)))
        }
        return GrayImage(width: image.width,
                         height: image.height, pixels: out)
    }
}

// MARK: - E09..E12: the nameplate field parsing

public enum NameplateParsing {

    /// One parsed field candidate - with its PROVENANCE (the
    /// source line + the span) for the human confirmation
    /// surface (E13: the confirmed store records exactly this).
    public struct FieldCandidate: Sendable, Equatable {
        public let kind: FieldKind
        public let value: String
        public let normalizedValue: String
        public let sourceLine: String
        public let confidenceHint: String

        public enum FieldKind: String, Sendable {
            case model, serialNumber = "serial_number"
            case voltage, current, power
            case frequency, unit
        }
    }

    /// E09: the model line - the LABEL-prefixed pattern (the
    /// common nameplate shapes: "Model:", "TYPE:", "M/N:",
    /// "Mod."). A line that matches none of the labels is NOT
    /// a model - the parser never invents one.
    static let modelLabels = ["model", "type", "m/n", "mod",
                              "modelo", "modell"]
    public static func parseModel(from text: String)
            -> FieldCandidate? {
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(
                in: .whitespaces)
            let lowered = line.lowercased()
            for label in modelLabels {
                if let colon = line.firstIndex(of: ":"),
                   lowered.hasPrefix(label),
                   lowered.distance(from: line.startIndex,
                                    to: colon) <= label.count {
                    let value = line[line.index(after: colon)...]
                        .trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty {
                        return FieldCandidate(
                            kind: .model,
                            value: value,
                            normalizedValue:
                                value.uppercased(),
                            sourceLine: line,
                            confidenceHint:
                                "labeled prefix '\(label)'")
                    }
                }
            }
        }
        return nil      // never invented
    }

    /// E10: the serial number - the labeled forms + the
    /// strong-unlabeled candidate (S/N: prefix or the
    /// alphanumeric-with-dashes pattern a serial line carries).
    /// THE RED LINE: a serial that is only "probably" one is
    /// HINTED, never auto-filled - the human confirms.
    public static func parseSerial(from text: String)
            -> [FieldCandidate] {
        var out: [FieldCandidate] = []
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(
                in: .whitespaces)
            let lowered = line.lowercased()
            // the labeled forms
            if let colon = line.firstIndex(of: ":"),
               lowered.hasPrefix("s/n")
                    || lowered.hasPrefix("serial")
                    || lowered.hasPrefix("no.")
                    || lowered.hasPrefix("sn:") {
                let value = line[line.index(after: colon)...]
                    .trimmingCharacters(in: .whitespaces)
                if !value.isEmpty {
                    out.append(FieldCandidate(
                        kind: .serialNumber,
                        value: value,
                        normalizedValue:
                            value.uppercased(),
                        sourceLine: line,
                        confidenceHint: "labeled serial"))
                    continue
                }
            }
            // the unlabeled strong candidate: a token with both
            // letters and digits and 2+ dash/underscore groups
            // (e.g. ABC-1234-XY) - HINTED for confirmation,
            // never auto-accepted
            let token = lowered
                .replacingOccurrences(of: " ", with: "")
            let hasAlpha = token.contains(where: { $0.isLetter })
            let hasDigit = token.contains(where: { $0.isNumber })
            let groups = token
                .split(whereSeparator: { $0 == "-" || $0 == "_" })
                .count
            if hasAlpha && hasDigit && groups >= 2
                    && token.count >= 8 {
                out.append(FieldCandidate(
                    kind: .serialNumber,
                    value: line,
                    normalizedValue: token.uppercased(),
                    sourceLine: line,
                    confidenceHint:
                        "unlabeled alphanumeric pattern - "
                        + "REQUIRES confirmation (never "
                        + "auto-filled)"))
            }
        }
        return out
    }

    /// E11: the electrical ratings - the labeled value+unit
    /// shapes (230V, 50Hz, 10A, 1.5kW and their families).
    public static func parseElectrical(from text: String)
            -> [FieldCandidate] {
        var out: [FieldCandidate] = []
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(
                in: .whitespaces)
            // voltage: 100-480V (the sane nameplate family)
            for m in line.ranges(of: try! Regex(
                    "([0-9]{2,3})\\s*V\\b")) {
                let value = String(line[m])
                    .trimmingCharacters(in: .whitespaces)
                out.append(FieldCandidate(
                    kind: .voltage, value: value,
                    normalizedValue: value,
                    sourceLine: line,
                    confidenceHint: "voltage pattern"))
            }
            for m in line.ranges(of: try! Regex(
                    "([0-9]{1,2}(?:\\.[0-9])?)\\s*A\\b")) {
                let value = String(line[m])
                    .trimmingCharacters(in: .whitespaces)
                out.append(FieldCandidate(
                    kind: .current, value: value,
                    normalizedValue: value,
                    sourceLine: line,
                    confidenceHint: "current pattern"))
            }
            for m in line.ranges(of: try! Regex(
                    "([0-9]{1,4}(?:\\.[0-9])?)\\s*k?W\\b")) {
                let value = String(line[m])
                    .trimmingCharacters(in: .whitespaces)
                out.append(FieldCandidate(
                    kind: .power, value: value,
                    normalizedValue: value,
                    sourceLine: line,
                    confidenceHint: "power pattern"))
            }
            for m in line.ranges(of: try! Regex(
                    "([0-9]{2})\\s*Hz\\b")) {
                let value = String(line[m])
                    .trimmingCharacters(in: .whitespaces)
                out.append(FieldCandidate(
                    kind: .frequency, value: value,
                    normalizedValue: value,
                    sourceLine: line,
                    confidenceHint: "frequency pattern"))
            }
        }
        return out
    }

    /// Extract the leading numeric value from a candidate like
    /// "6.3 A" / "230V" / "1.5 kW" (DEFECT #50's fix: a plain
    /// Double(String) on the unit-stripped text failed on the
    /// trailing space - "6.3 " - and mis-flagged a sane rating
    /// as an anomaly; the digit-prefix extraction is robust).
    static func leadingNumber(_ candidate: String) -> Double? {
        var digits = ""
        var seenDot = false
        for ch in candidate {
            if ch.isNumber {
                digits.append(ch)
            } else if ch == "." && !seenDot && !digits.isEmpty {
                digits.append(ch)
                seenDot = true
            } else if !digits.isEmpty {
                break
            }
        }
        return Double(digits)
    }

    /// E12: the value sanity checks - the anomaly verdicts for
    /// the confirmation UI (the parse is a CANDIDATE; a value
    /// outside the sane family is FLAGGED, never silently
    /// kept).
    public static func sanityVerdicts(
            for candidates: [FieldCandidate]) -> [String] {
        var verdicts: [String] = []
        for c in candidates {
            switch c.kind {
            case .voltage:
                guard let v = leadingNumber(c.value) else {
                    verdicts.append(
                        "'\(c.value)' - the voltage could not be "
                        + "read as a number - verify manually")
                    continue
                }
                if !(90...480).contains(v) {
                    verdicts.append(
                        "'\(c.value)' is outside the common "
                        + "nameplate voltage family (90-480V) - "
                        + "verify before confirming")
                }
            case .current:
                guard let a = leadingNumber(c.value) else {
                    verdicts.append(
                        "'\(c.value)' - the current could not be "
                        + "read as a number - verify manually")
                    continue
                }
                if !(0.1...100).contains(a) {
                    verdicts.append(
                        "'\(c.value)' is an unusual current "
                        + "rating - verify before confirming")
                }
            case .frequency:
                guard let f = leadingNumber(c.value) else {
                    verdicts.append(
                        "'\(c.value)' - the frequency could not "
                        + "be read as a number - verify manually")
                    continue
                }
                if f != 50 && f != 60 {
                    verdicts.append(
                        "'\(c.value)' - nameplates carry 50 or "
                        + "60Hz; verify this reading")
                }
            default:
                break
            }
        }
        return verdicts
    }
}
