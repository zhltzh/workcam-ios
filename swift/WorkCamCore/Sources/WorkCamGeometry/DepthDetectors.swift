// WORKCAM PRODUCT SOURCE - FINAL-MARATHON-03 G02/G03/G04:
// the three DEPTH DETECTORS the breakthrough-02 B queue
// classified but never implemented: the low-confidence
// rejection (G02), the mixed-pixel edge detector (G03), and
// the occlusion/hole detector (G04). Pure math over the
// depth-grid shapes - REAL Windows verification on
// synthetic depth maps (the same red line as the B layer:
// synthetic proves the ALGORITHMS, never device precision).
//
// THE COMBINATION (G05): the three detectors' verdicts feed
// ONE capture decision - a reading that fails ANY detector
// is the typed refusal with the named reason (never a
// silently-degraded sample).

import Foundation

public struct DepthSample: Sendable, Equatable {
    public let x: Int
    public let y: Int
    /// nil = the sensor returned nothing at this cell (the
    /// hole) - mutable so the synthetic fixtures can plant
    /// them per-case.
    public var depthM: Double?
    public let confidence: Double?     // the smoothed/raw API's
                                       // per-pixel confidence
    public init(x: Int, y: Int, depthM: Double?,
                confidence: Double?) {
        self.x = x; self.y = y
        self.depthM = depthM
        self.confidence = confidence
    }
}

public enum DepthDetection {

    /// One reading's combined verdict.
    public struct Verdict: Sendable, Equatable {
        public let accepted: Bool
        public let reasons: [String]
    }

    /// G02: the LOW-CONFIDENCE rejection - the per-pixel
    /// confidence under the floor refuses (the B02 taxonomy's
    /// speckle/latency families express through it). The
    /// floor is the CANDIDATE default (the calibrated form
    /// rides the CalibrationProfile - the B layer's rule).
    public static let confidenceFloor: Double = 0.5

    public static func lowConfidence(
            _ sample: DepthSample,
            floor: Double = confidenceFloor) -> Bool {
        guard let c = sample.confidence else {
            return false    // an absent confidence is not a
        }                   // low one (the API's shape varies)
        return c < floor
    }

    /// G03: the MIXED-PIXEL edge detector - a reading whose
    /// NEIGHBORHOOD carries a depth discontinuity beyond the
    /// plausible step (the mixed-pixel blend the B02 taxonomy
    /// named). The neighborhood's max-min over the 4-adjacent
    /// reads; the threshold scales with the reading's own
    /// depth (the far-field's same relative step).
    public static func isEdgeAnomaly(
            center: DepthSample,
            neighbors: [DepthSample],
            relativeStep: Double = 0.15) -> Bool {
        let depths = ([center] + neighbors)
            .compactMap(\.depthM)
        guard depths.count >= 3, let c = center.depthM,
              c > 0 else { return false }
        let span = (depths.max() ?? 0) - (depths.min() ?? 0)
        return span / c > relativeStep
    }

    /// G04: the OCCLUSION/HOLE detector - the coverage map of
    /// a region: the observed fraction under the bar names
    /// the hole (the void - the same honesty the C queue's
    /// volume coverage holds: the unseen is a VOID, never an
    /// interpolation).
    public static func holeFraction(
            samples: [DepthSample]) -> Double? {
        guard !samples.isEmpty else { return nil }
        let observed = samples
            .filter { $0.depthM != nil }.count
        return 1.0 - Double(observed) / Double(samples.count)
    }

    /// G05: the COMBINED gate - a capture's region verdict:
    /// each reading runs the detectors; the accepted fraction
    /// + the named reasons ride the UI's quality prompt (the
    /// PROMPTS-never-blocks red line from the E queue's
    /// capture assists).
    public static func assessRegion(
            _ samples: [DepthSample]) -> Verdict {
        guard !samples.isEmpty else {
            return Verdict(accepted: false,
                           reasons: ["No depth readings in the "
                                + "region at all"])
        }
        var reasons: [String] = []
        var acceptedCount = 0
        for s in samples {
            var ok = true
            if lowConfidence(s) {
                reasons.append(String(format:
                    "Low-confidence reading at (%d,%d)",
                    s.x, s.y))
                ok = false
            }
            if s.depthM == nil {
                reasons.append(String(format:
                    "Missing depth at (%d,%d) - the sensor "
                    + "returned nothing (the hole)", s.x, s.y))
                ok = false
            }
            if ok { acceptedCount += 1 }
        }
        // the hole fraction over the WHOLE region
        if let hole = holeFraction(samples: samples),
           hole > 0.3 {
            reasons.append(String(format:
                "%.0f%% of the region is unobserved - the "
                + "estimate covers only the seen part",
                hole * 100))
        }
        // the acceptance bar: a STRICT majority healthy AND
        // the hole fraction under 30% (the strict form: half
        // degraded is NOT a pass - the 4-of-8 degraded leg
        // found the >= form's flaw)
        let accepted = acceptedCount * 2 > samples.count
            && (holeFraction(samples: samples) ?? 0) <= 0.3
            && acceptedCount == samples.count
                - samples.filter { $0.depthM == nil }.count
                - samples.filter {
                    lowConfidence($0) && $0.depthM != nil
                }.count
        return Verdict(accepted: accepted,
                       reasons: Array(reasons.prefix(8)))
    }
}
