// DT-03 D06/D09: the multi-anchor policy + the device-drift
// calibration collector.
//
// D06: with more than one anchor in play (a re-connection adds
// a fresher one), WHICH anchor extrapolates? The policy is
// explicit and boring: the FRESHEST receipt (the newest
// serverReceivedAt) whose TTL still covers the capture. An
// expired-everything state is the honest UNKNOWN - never a
// fallback to a stale anchor.
//
// D09: the drift collector - the model's 250ppm is an
// ASSUMPTION; this component measures a real device's ppm:
// N anchor pairs (each: serverReceivedAt + the local monotonic
// at the same instant) give N drift samples over known wall
// spans; the robust estimate is the MEDIAN of the per-sample
// rates (one bad network moment cannot drag it - the same
// robustness discipline as the H19 calibration factor). The
// tool COLLECTS and REPORTS; nothing auto-applies the measured
// ppm to the model (the D01 assumption stays until a review
// accepts the calibration data).

import Foundation

public enum AnchorSelection {

    public struct Choice: Sendable, Equatable {
        public let anchor: TimeAnchorReceipt
        /// true = the selected anchor's TTL covers the capture
        public let covered: Bool

        public init(anchor: TimeAnchorReceipt, covered: Bool) {
            self.anchor = anchor
            self.covered = covered
        }
    }

    /// The multi-anchor policy: the freshest receipt wins; the
    /// TTL verdict rides the choice (the caller maps an
    /// uncovered capture to the honest expired/unknown path).
    /// Ties (two receipts at the same serverReceivedAt) break
    /// by the LOWER anchorMonotonic (the longer-lived chain).
    public static func freshest(
            anchors: [TimeAnchorReceipt],
            capture: ClockSample) -> Choice? {
        let live = anchors.filter {
            $0.bootID == capture.bootID }
        guard let best = live.max(by: { a, b in
            (a.serverReceivedAt, -a.anchorMonotonic)
                < (b.serverReceivedAt, -b.anchorMonotonic)
        }) else { return nil }
        let elapsed = capture.monotonicSeconds
            - best.anchorMonotonic
        return Choice(
            anchor: best,
            covered: elapsed <= best.ttlSeconds && elapsed >= 0)
    }
}

/// D09: the per-device drift collector.
public struct DriftSample: Sendable, Equatable {
    /// Two anchor observations taken by the SAME boot session.
    public let firstServerReceivedAt: Date
    public let firstMonotonic: Double
    public let secondServerReceivedAt: Date
    public let secondMonotonic: Double

    public init(firstServerReceivedAt: Date,
                firstMonotonic: Double,
                secondServerReceivedAt: Date,
                secondMonotonic: Double) {
        self.firstServerReceivedAt = firstServerReceivedAt
        self.firstMonotonic = firstMonotonic
        self.secondServerReceivedAt = secondServerReceivedAt
        self.secondMonotonic = secondMonotonic
    }

    /// The drift rate this pair observes, in ppm (the wall
    /// span vs the monotonic span, relative to the wall).
    public var ppm: Double? {
        let wall = secondServerReceivedAt
            .timeIntervalSince(firstServerReceivedAt)
        let mono = secondMonotonic - firstMonotonic
        guard wall > 0, mono > 0 else { return nil }
        return (mono - wall) / wall * 1e6
    }
}

public enum DriftCalibration {

    public struct Verdict: Sendable, Equatable {
        public let n: Int
        public let medianPPM: Double?
        public let spreadPPM: Double?
        /// The honest label every verdict carries: a measured
        /// ppm REFUTES nothing and CERTIFIES nothing until a
        /// review accepts the collection conditions.
        public static let collectionNote =
            "a measured ppm is a collection artifact - the "
            + "250ppm model assumption stands until a review "
            + "accepts the calibration data and its conditions"
    }

    /// The robust estimate: the MEDIAN of the per-pair rates
    /// (>= 3 pairs to say anything; the spread reports the
    /// collection quality, never hidden).
    public static func estimate(
            samples: [DriftSample]) -> Verdict {
        let rates = samples.compactMap(\.ppm)
        guard rates.count >= 3 else {
            return Verdict(n: rates.count,
                           medianPPM: nil, spreadPPM: nil)
        }
        let sorted = rates.sorted()
        let mid = sorted.count / 2
        let median = sorted.count % 2 == 1
            ? sorted[mid]
            : (sorted[mid - 1] + sorted[mid]) / 2
        let spread = sorted.last! - sorted.first!
        return Verdict(n: rates.count,
                       medianPPM: median,
                       spreadPPM: spread)
    }
}
