// UO-01 H19 rule tests: the three-mode calibration - the modes
// never pool, the verdict gates on the median-relative RMSE, the
// factor is the robust median ratio, the degenerate legs are
// refused, and the CSV carries every sample's provenance.

import XCTest
@testable import WorkCamGeometry

final class MeasurementCalibrationTests: XCTestCase {

    func test_collecting_below_the_minimum() {
        var s = CalibrationSession(mode: .raycast)
        XCTAssertEqual(s.verdict(),
            .collecting(have: 0, need: 5))
        for i in 0..<4 {
            s.add(CalibrationSample(
                knownMeters: 1.0 + Double(i),
                measuredMeters: 1.01 + Double(i),
                instrument: "laser"))
        }
        XCTAssertEqual(s.verdict(),
            .collecting(have: 4, need: 5),
            "four samples must not produce a factor")
    }

    func test_tight_mode_reaches_calibrated() {
        var s = CalibrationSession(mode: .sceneDepth)
        // ~1% noise on a 5m reference band -> well under 5%
        for i in 0..<8 {
            let known = 5.0 + Double(i % 3)
            let measured = known * (1.0
                + (i % 2 == 0 ? 0.01 : -0.01))
            s.add(CalibrationSample(
                knownMeters: known, measuredMeters: measured,
                instrument: "tape"))
        }
        guard case let .calibrated(n, bias, _, factor, rel) =
            s.verdict() else {
            return XCTFail("the tight mode must calibrate")
        }
        XCTAssertEqual(n, 8)
        // the ±1% symmetric-noise legs cancel to within the
        // float-representation asymmetry (1.01/0.99 are not
        // exact binary) - a 0.2% window is the honest bound
        XCTAssertEqual(bias, 0.0, accuracy: 0.002)
        XCTAssertEqual(factor, 1.0, accuracy: 0.02)
        XCTAssertLessThan(rel, 0.05)
    }

    func test_medium_noise_stays_usable_uncalibrated() {
        var s = CalibrationSession(mode: .smoothedSceneDepth)
        for i in 0..<10 {
            let known = 4.0
            let measured = known * (1.0
                + (i % 2 == 0 ? 0.06 : -0.06))
            s.add(CalibrationSample(
                knownMeters: known, measuredMeters: measured,
                instrument: "tape"))
        }
        guard case .usableUncalibrated(let n, let rel) =
            s.verdict() else {
            return XCTFail("6% noise must be usable-uncalibrated")
        }
        XCTAssertEqual(n, 10)
        XCTAssertGreaterThanOrEqual(rel, 0.05)
        XCTAssertLessThan(rel, 0.10)
    }

    func test_wide_noise_is_refused_never_a_fake_factor() {
        var s = CalibrationSession(mode: .raycast)
        for i in 0..<6 {
            let known = 3.0
            let measured = known * (1.0
                + (i % 2 == 0 ? 0.15 : -0.15))
            s.add(CalibrationSample(
                knownMeters: known, measuredMeters: measured,
                instrument: "tape"))
        }
        guard case .refused(let n, let rel) = s.verdict() else {
            return XCTFail("15% noise must be refused")
        }
        XCTAssertEqual(n, 6)
        XCTAssertGreaterThanOrEqual(rel, 0.10)
    }

    func test_degenerate_legs_never_poison_the_statistics() {
        var s = CalibrationSession(mode: .sceneDepth)
        s.add(CalibrationSample(knownMeters: 0,
                                measuredMeters: 1.0,
                                instrument: "x"))
        s.add(CalibrationSample(knownMeters: 1.0,
                                measuredMeters: 0,
                                instrument: "x"))
        s.add(CalibrationSample(knownMeters: -2,
                                measuredMeters: 1.0,
                                instrument: "x"))
        XCTAssertTrue(s.samples.isEmpty,
            "the non-positive legs must be refused")
        XCTAssertEqual(s.verdict(), .collecting(have: 0, need: 5))
    }

    func test_the_modes_never_pool() {
        var raycast = CalibrationSession(mode: .raycast)
        var depth = CalibrationSession(mode: .sceneDepth)
        // raycast: tight; sceneDepth: garbage
        for i in 0..<6 {
            raycast.add(CalibrationSample(
                knownMeters: 2.0, measuredMeters: 2.01,
                instrument: "laser"))
            depth.add(CalibrationSample(
                knownMeters: 2.0,
                measuredMeters: 2.0 * (i % 2 == 0
                                       ? 1.2 : 0.8),
                instrument: "laser"))
        }
        guard case .calibrated = raycast.verdict() else {
            return XCTFail("raycast's own tightness must hold")
        }
        guard case .refused = depth.verdict() else {
            return XCTFail("the garbage mode must be refused "
                + "regardless of its sibling")
        }
    }

    func test_outlier_leg_is_rmse_refused_but_factor_is_median() {
        // five legs: two at -1%, two at +2%, one at +3% - the
        // RMSE stays well inside the calibrated gate, and the
        // factor is the MEDIAN ratio (0.980), not the mean the
        // +3% leg would drag
        var s = CalibrationSession(mode: .sceneDepth)
        let legs: [(Double, Double)] = [
            (5.0, 4.95), (5.0, 4.95),
            (5.0, 5.10), (5.0, 5.10), (5.0, 5.15)]
        for (k, m) in legs {
            s.add(CalibrationSample(
                knownMeters: k, measuredMeters: m,
                instrument: "tape"))
        }
        guard case let .calibrated(_, _, rmse, factor, rel) =
            s.verdict() else {
            return XCTFail("this leg set must pass the gate")
        }
        XCTAssertLessThan(rel, 0.05)
        XCTAssertGreaterThan(rmse, 0)
        XCTAssertEqual(factor, 5.0 / 5.1, accuracy: 0.01,
            "the factor is the MEDIAN ratio, not the mean")

        // the extreme outlier leg: the RMSE gate REFUSES the
        // whole factor (applying it would manufacture
        // precision) - the median ratio is irrelevant then
        var poisoned = CalibrationSession(mode: .raycast)
        let legs2: [(Double, Double)] = [
            (5.0, 5.1), (5.0, 5.1), (5.0, 5.1), (5.0, 5.1),
            (5.0, 7.0)]
        for (k, m) in legs2 {
            poisoned.add(CalibrationSample(
                knownMeters: k, measuredMeters: m,
                instrument: "tape"))
        }
        guard case .refused = poisoned.verdict() else {
            return XCTFail("the 40% outlier leg must refuse "
                + "the factor via the RMSE gate")
        }
    }

    func test_csv_carries_provenance() {
        var s = CalibrationSession(mode: .raycast)
        s.add(CalibrationSample(
            knownMeters: 5.0, measuredMeters: 5.1,
            instrument: "Leica, D2", note: "wall, mid-height"))
        let csv = s.csv()
        XCTAssertTrue(csv.hasPrefix("mode,known_m,measured_m,"
            + "instrument,note,timestamp\n"))
        XCTAssertTrue(csv.contains("raycast,5.0,5.1,"))
        XCTAssertTrue(csv.contains("\"Leica, D2\""),
            "the comma-bearing instrument is quoted")
        XCTAssertTrue(csv.contains("\"wall, mid-height\""),
            "the comma-bearing note is quoted")
    }
}
