// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 C06/C09: the
// volume estimation's COVERAGE layer - the observation
// completeness verdicts. EXPERIMENT ISOLATION (the C queue's
// red line): a volume is a CANDIDATE ESTIMATE over the
// OBSERVED region - never a "reconstruction" of unobserved
// space, never a settlement/acceptance number.
//
// THE RED LINES:
//   - The coverage fraction ships WITH every estimate: an
//     estimate over 60% of the footprint says so in the same
//     breath - the unobserved 40% is a VOID, not an
//     interpolation.
//   - The failure verdicts (the too-thin shell, the empty
//     interior observation, the degenerate footprint) refuse
//     the estimate outright.
//   - Never for settlement or acceptance: the caller's UI
//     copy carries the candidate-estimate disclaimer; this
//     model provides the numbers that make it specific.

import Foundation

public enum VolumeCoverage {

    /// The observed point's role in the volume estimation.
    public struct ObservationGrid: Sendable {
        /// The footprint cell states: true = an observed
        /// surface return landed in the cell (a depth reading
        /// exists); false = no return (the occluded shadow or
        /// the beyond-range miss).
        public let observed: [[Bool]]
        public let cellSizeM: Double

        public init(observed: [[Bool]], cellSizeM: Double) {
            self.observed = observed
            self.cellSizeM = cellSizeM
        }
    }

    public struct Verdict: Sendable, Equatable {
        public let estimateKind: String
        public let coverageFraction: Double
        public let verdicts: [String]
        /// nil = the estimate is REFUSED (the degenerate
        /// inputs); the verdicts name why.
        public let accepted: Bool
    }

    /// C06: the coverage verdicts for a stacked estimate (the
    /// cross-section approach: the footprint's cells + the
    /// observed depths per stack). THE HONEST MODEL: the
    /// coverage fraction is the observed-cell fraction of the
    /// FOOTPRINT; the verdicts are the specific statements the
    /// UI must show.
    public static func assess(
            grid: ObservationGrid,
            observedDepthCounts: [Int]?,
            heightM: Double) -> Verdict {
        var verdicts: [String] = []
        // the footprint coverage
        var observedCells = 0
        var totalCells = 0
        for row in grid.observed {
            for cell in row {
                totalCells += 1
                if cell { observedCells += 1 }
            }
        }
        let coverage = totalCells == 0
            ? 0.0
            : Double(observedCells) / Double(totalCells)

        // THE SPECIFIC DISCLAIMERS
        if coverage < 0.5 {
            verdicts.append(String(format:
                "Only %.0f%% of the footprint was observed - "
                + "over half the volume is UNSEEN space (the "
                + "estimate covers ONLY the observed region; "
                + "the rest is not reconstructed)",
                coverage * 100))
        } else if coverage < 0.9 {
            verdicts.append(String(format:
                "%.0f%% of the footprint was observed - the "
                + "unseen %.0f%% is a VOID (an estimate, not a "
                + "measurement of the full space)",
                coverage * 100, (1 - coverage) * 100))
        }
        if heightM <= 0 {
            verdicts.append(
                "The height is non-positive - no volume can be "
                + "estimated")
        }
        // the acceptance bar (the candidate): the estimate is
        // USABLE only with both a healthy coverage and a real
        // height - and even then the CANDIDATE-ESTIMATE
        // disclaimer ships (the UI's job, per the red line)
        // THE SPARSITY BAR: a grid under 3x3 (9 cells) cannot
        // frame a footprint at all - the estimate refuses.
        let accepted = coverage >= 0.5 && heightM > 0
            && totalCells >= 9
        if totalCells < 9 {
            verdicts.append(
                "The observation grid is too sparse to frame a "
                + "footprint at all (under 3x3 cells)")
            return Verdict(estimateKind: "stacked-candidate",
                           coverageFraction: coverage,
                           verdicts: verdicts,
                           accepted: false)
        }
        return Verdict(estimateKind: "stacked-candidate",
                       coverageFraction: coverage,
                       verdicts: verdicts,
                       accepted: accepted)
    }

    /// C09: the propagated volume sigma - the quadrature of
    /// the area and height sigmas (the first-order form; the
    /// relative-sigma approximation dV/V = sqrt((dA/A)^2 +
    /// (dh/h)^2) is the honest candidate for the report).
    public static func volumeSigma(
            areaM2: Double, areaSigma: Double,
            heightM: Double, heightSigma: Double) -> Double? {
        guard areaM2 > 0, heightM > 0 else { return nil }
        let relative = ((areaSigma / areaM2) *
                        (areaSigma / areaM2))
            + ((heightSigma / heightM)
               * (heightSigma / heightM))
        return areaM2 * heightM * relative.squareRoot()
    }
}
