// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 C06/C09 tests: the
// volume coverage verdicts - the unobserved space is a VOID,
// never a reconstruction.

import XCTest
import WorkCamGeometry

final class VolumeCoverageTests: XCTestCase {

    private func grid(rows: Int, cols: Int,
                      observedFraction: Double) ->
            VolumeCoverage.ObservationGrid {
        var cells: [[Bool]] = []
        var seed: UInt64 = 99
        for _ in 0..<rows {
            var row: [Bool] = []
            for _ in 0..<cols {
                seed = seed &* 6364136223846793005
                    &+ 1442695040888963407
                row.append(Double((seed >> 33) % 1000)
                    / 1000.0 < observedFraction)
            }
            cells.append(row)
        }
        return VolumeCoverage.ObservationGrid(
            observed: cells, cellSizeM: 0.1)
    }

    // C06: a healthy coverage carries the candidate disclaimers
    // but is USABLE; the sparse one REFUSES
    func test_C06_coverage_verdicts_follow_the_fractions() {
        let full = grid(rows: 10, cols: 10,
                        observedFraction: 1.0)
        let v1 = VolumeCoverage.assess(
            grid: full, observedDepthCounts: nil, heightM: 2.0)
        XCTAssertTrue(v1.accepted)
        XCTAssertEqual(v1.coverageFraction, 1.0, accuracy: 0.05)
        XCTAssertTrue(v1.verdicts.isEmpty,
            "a fully observed footprint carries no VOID "
            + "disclaimer")

        let half = grid(rows: 10, cols: 10,
                        observedFraction: 0.6)
        let v2 = VolumeCoverage.assess(
            grid: half, observedDepthCounts: nil, heightM: 2.0)
        XCTAssertTrue(v2.accepted,
            "60% clears the candidate bar")
        XCTAssertTrue(v2.verdicts.contains {
            $0.contains("VOID") },
            "the unobserved fraction is named a VOID")

        let sparse = grid(rows: 10, cols: 10,
                          observedFraction: 0.2)
        let v3 = VolumeCoverage.assess(
            grid: sparse, observedDepthCounts: nil, heightM: 2.0)
        XCTAssertFalse(v3.accepted,
            "under 50% the estimate refuses - the majority of "
            + "the space is unseen")
        XCTAssertTrue(v3.verdicts.contains {
            $0.contains("UNSEEN") })

        // THE DEGENERATE: a 2x2 grid cannot frame a footprint
        let tiny = grid(rows: 2, cols: 2,
                        observedFraction: 1.0)
        let v4 = VolumeCoverage.assess(
            grid: tiny, observedDepthCounts: nil, heightM: 2.0)
        XCTAssertFalse(v4.accepted)
        XCTAssertTrue(v4.verdicts.contains {
            $0.contains("too sparse") })

        // a non-positive height refuses
        let v5 = VolumeCoverage.assess(
            grid: full, observedDepthCounts: nil, heightM: 0)
        XCTAssertFalse(v5.accepted)
        XCTAssertTrue(v5.verdicts.contains {
            $0.contains("non-positive") })
    }

    // C09: the volume sigma's relative form
    func test_C09_volume_sigma_relative_form() {
        // A = 10 m2 +- 0.2 (2%); h = 2 m +- 0.04 (2%):
        // dV/V = sqrt(2%^2 + 2%^2) = 2.83%; V = 20 -> 0.566
        let s = VolumeCoverage.volumeSigma(
            areaM2: 10, areaSigma: 0.2,
            heightM: 2, heightSigma: 0.04)
        XCTAssertEqual(s ?? -1, 0.566, accuracy: 0.002)
        // the degenerate refusals
        XCTAssertNil(VolumeCoverage.volumeSigma(
            areaM2: 0, areaSigma: 0.1,
            heightM: 1, heightSigma: 0.1))
        XCTAssertNil(VolumeCoverage.volumeSigma(
            areaM2: 10, areaSigma: 0.1,
            heightM: 0, heightSigma: 0.1))
    }
}
