// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 F01/F02 tests: the
// threshold analysis model - REAL Windows execution.

import XCTest
import WorkCamTime

final class WallClockThresholdAnalysisTests: XCTestCase {

    // F01: every LEGITIMATE mechanism stays below the default
    func test_F01_legitimate_mechanisms_never_trip_the_default() {
        let row = WallClockThresholdAnalysis.analyze(
            thresholdSeconds: 30)

        // the NTP step bound: far below
        XCTAssertLessThan(row.maxStepCorrectionSeconds, 30)

        // the full-rate slew over a LONG shift (12h on site):
        // 12h * 500ppm = 21.6s - below the 30s threshold
        let shift12h = WallClockThresholdAnalysis.slewDeviation(
            elapsedSeconds: 12 * 3600)
        XCTAssertLessThan(shift12h, 30,
            "a full 12h shift at the maximum slew rate stays "
            + "under the default threshold: \(shift12h)s")

        // the leap-second smear: 1s spread over 24h = ~11.6ppm
        // of extra rate (NOT the kernel max) - ~1s by definition
        let smearPPM = 1_000_000.0 / 86_400.0
        let smear = WallClockThresholdAnalysis.slewDeviation(
            elapsedSeconds: 86_400, ppm: smearPPM)
        XCTAssertLessThanOrEqual(smear, 1.0,
            "the leap-second smear is ~1s/day by definition")
    }

    // F01: the false-positive boundary is QUANTIFIED - the
    // slew time to cross 30s at the full rate
    func test_F01_the_slew_false_positive_boundary_is_exact() {
        let row = WallClockThresholdAnalysis.analyze(
            thresholdSeconds: 30)
        XCTAssertEqual(row.slewSecondsToFalsePositive,
                       60_000, accuracy: 0.001,
            "30s / 500ppm = 60,000s - the exact arithmetic")
        // and at 60s threshold the boundary doubles
        let row60 = WallClockThresholdAnalysis.analyze(
            thresholdSeconds: 60)
        XCTAssertEqual(row60.slewSecondsToFalsePositive,
                       120_000, accuracy: 0.001)
    }

    // F02: the honest false-negative bound scales with the
    // threshold - the note SHIPS the number
    func test_F02_the_false_negative_bound_is_the_threshold() {
        for t in [10.0, 30.0, 60.0, 120.0] {
            let row = WallClockThresholdAnalysis.analyze(
                thresholdSeconds: t)
            XCTAssertEqual(row.undetectableEditSpanSeconds, t,
                "a sub-threshold edit is UNDETECTABLE - the "
                + "model says so with the number")
            XCTAssertTrue(row.note.contains("UNDETECTABLE"),
                "the limitation note carries the honest bound")
            XCTAssertTrue(row.note.contains("not intent"),
                "the change-not-intent red line stands at every "
                + "threshold")
        }
    }

    // F02: the table covers the review surface
    func test_F02_table_quantifies_every_candidate() {
        let table = WallClockThresholdAnalysis.table()
        XCTAssertEqual(table.map(\.thresholdSeconds),
                       [10, 30, 60, 120])
        // the monotone trade-off: wider thresholds trade
        // false-positive headroom for a larger unseen window
        for (a, b) in zip(table, table.dropFirst()) {
            XCTAssertLessThan(
                a.slewSecondsToFalsePositive,
                b.slewSecondsToFalsePositive)
            XCTAssertLessThan(
                a.undetectableEditSpanSeconds,
                b.undetectableEditSpanSeconds)
        }
    }

    // F01 regression: the guard itself still holds its vectors
    // (the analysis CHANGES nothing in the detector - it
    // explains it)
    func test_F01_the_guard_unchanged_by_the_analysis() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let baseline = WallClockBaseline(
            anchorWall: t0, anchorMonotonicSeconds: 100,
            bootID: "b")
        // the 29.9s deviation stays consistent under the 30s
        // default; the 30.1s one trips (the boundary tests in
        // WallClockGuardTests pin the same)
        let justInside = checkWallClock(
            baseline: baseline,
            sample: ClockSample(
                wall: t0.addingTimeInterval(60 + 29.9),
                monotonicSeconds: 160, bootID: "b"))
        XCTAssertEqual(justInside.kind, .consistent)
        let justOutside = checkWallClock(
            baseline: baseline,
            sample: ClockSample(
                wall: t0.addingTimeInterval(60 + 30.1),
                monotonicSeconds: 160, bootID: "b"))
        XCTAssertEqual(justOutside.kind, .forwardJump)
    }
}
