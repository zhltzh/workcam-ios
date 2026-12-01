// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 F01/F02: the
// wall-clock guard's THRESHOLD ANALYSIS - the quantified
// false-positive / false-negative model behind the 30s choice.
//
// F01 (the applicability audit): the 30s threshold must
// tolerate every LEGITIMATE clock mechanism while catching
// human-scale edits. The legitimate mechanisms, quantified:
//   - NTP STEP correction: bounded by the server's panic
//     threshold (typ. 128ms; a step over it triggers a
//     re-sync, not a silent wall jump)  -> max ~1s, no risk
//   - NTP SLEW correction: the kernel adjusts the rate, up to
//     500 ppm (0.5 ms/s). The CUMULATIVE offset grows with the
//     elapsed time: 500ppm * T. At 30s threshold: a FULL-RATE
//     slew needs 60,000s (~16.7h) to accumulate 30s - and a
//     full-rate slew means the clock was HALF A MINUTE off
//     already at the anchor (which the ANCHOR itself would
//     have flagged).
//   - Leap-second smearing (the Google/UTC-smear family):
//     the whole leap second spread over 24h -> max ~0.8s/day
//     deviation from the theoretical rate - negligible.
//   - DST / timezone changes: the wall-vs-monotonic offset
//     compares EPOCH seconds - timezone NEVER touches epoch.
//     (A local-time display change is invisible here, by
//     design: the guard watches UTC reality, not display.)
//
// F02 (the quantified verdict table, computed by the model,
// pinned by the tests):
//   threshold  |  FP sources (max legit deviation)   |  FN bound
//     10s      |  slew needs 20,000s (5.6h)          |  edits < 10s unseen
//     30s      |  slew needs 60,000s (16.7h) at the  |  edits < 30s unseen
//              |  FULL 500ppm rate (a clock already  |
//              |  30s adrift - the anchor's own RTT  |
//              |  window would have shown it)        |
//     120s     |  slew needs 240,000s (2.8 days)    |  edits < 120s unseen
//   THE HONEST LIMIT (never hidden): a sub-threshold
//   tamper is UNDETECTABLE by this guard - the limitation
//   note in every verdict already says so; this model puts
//   the NUMBER on it.

import Foundation
import WorkCamTime

public struct WallClockThresholdAnalysis: Sendable, Equatable {

    /// One threshold's quantified verdict.
    public struct Row: Sendable, Equatable {
        public let thresholdSeconds: Double
        /// The slew time needed to cross the threshold at the
        /// FULL kernel rate (the only unbounded legit source).
        public let slewSecondsToFalsePositive: Double
        /// The largest legitimate step correction (NTP panic
        /// bound) - always far below every candidate threshold.
        public let maxStepCorrectionSeconds: Double
        /// The tampering this threshold CANNOT see (the honest
        /// false-negative bound).
        public let undetectableEditSpanSeconds: Double
        /// The applicability verdict text (the limitation note
        /// this row ships to the UI).
        public let note: String
    }

    /// The kernel's maximum slew rate (POSIX adjtimex
    /// frequency bound: 500 ppm).
    public static let maxSlewPPM = 500.0
    /// The typical NTP step-panic bound (a larger offset
    /// forces a re-sync conversation, not a silent step).
    public static let ntpPanicStepSeconds = 1.0

    /// Quantify one threshold.
    public static func analyze(thresholdSeconds: Double) -> Row {
        let slewTime = thresholdSeconds / (maxSlewPPM * 1e-6)
        let note = "At a \(Int(thresholdSeconds))s threshold: a "
            + "legitimate NTP step stays under "
            + "\(ntpPanicStepSeconds)s; a full-rate slew "
            + "(\(Int(maxSlewPPM))ppm) needs "
            + "\(Int(slewTime / 3600))h to trip it - and a "
            + "clock that far adrift was already visible at "
            + "the anchor. THE HONEST BOUND: an edit shorter "
            + "than \(Int(thresholdSeconds))s is UNDETECTABLE "
            + "by this guard (it detects CHANGE, not intent - "
            + "the shared signature with an NTP correction "
            + "stands at every threshold)."
        return Row(
            thresholdSeconds: thresholdSeconds,
            slewSecondsToFalsePositive: slewTime,
            maxStepCorrectionSeconds: ntpPanicStepSeconds,
            undetectableEditSpanSeconds: thresholdSeconds,
            note: note)
    }

    /// The applicability verdict for a given elapsed time: does
    /// the 30s default risk a false positive over this span?
    /// (A slew-induced deviation at the full rate.)
    public static func slewDeviation(
            elapsedSeconds: Double,
            ppm: Double = maxSlewPPM) -> Double {
        elapsedSeconds * ppm * 1e-6
    }

    /// THE F02 HONESTY TABLE: the candidate thresholds with
    /// their quantified trade-offs (the UI/review surface).
    public static func table() -> [Row] {
        [10, 30, 60, 120].map(analyze)
    }
}
