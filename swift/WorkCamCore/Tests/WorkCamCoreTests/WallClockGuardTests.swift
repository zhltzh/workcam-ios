// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 B03/B09/B10 tests:
// the wall-clock guard's cross-language vector suite - the
// SWIFT leg. The same vectors run against Python's
// time_uncertainty.check_wall_clock (test_b03_wall_clock_guard.py);
// any verdict difference between the two languages is a bug in
// one of them.

import XCTest
import WorkCamTime
import WorkCamLocation
import WorkCamModels

final class WallClockGuardTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // the shared vector table (mirror in
    // test_b03_wall_clock_guard.py, verbatim):
    // (label, delta_mono, wall_deviation, boot_change, expected)
    private let vectors: [(String, Double, Double, Bool,
                           WallClockVerdictKind)] = [
        ("consistent_zero_dev", 10.0, 0.0, false, .consistent),
        ("consistent_ntp_microstep", 3600.0, -2.5, false,
         .consistent),
        ("consistent_at_threshold", 60.0, 30.0, false,
         .consistent),
        ("back_jump_one_hour", 3600.0, -3600.0, false,
         .backJump),
        ("forward_jump_two_hours", 60.0, 7200.0, false,
         .forwardJump),
        ("back_jump_just_over", 60.0, -30.5, false, .backJump),
        ("reboot_breaks_chain", 999.0, 0.0, true, .chainBroken),
    ]

    func test_b03_wall_guard_vectors() {
        for (label, deltaMono, wallDev, bootChange,
             expected) in vectors {
            let baseline = WallClockBaseline(
                anchorWall: t0, anchorMonotonicSeconds: 100.0,
                bootID: "boot-A")
            let sample = ClockSample(
                wall: t0.addingTimeInterval(deltaMono + wallDev),
                monotonicSeconds: 100.0 + deltaMono,
                bootID: bootChange ? "boot-B" : "boot-A")
            let verdict = checkWallClock(baseline: baseline,
                                         sample: sample)
            XCTAssertEqual(verdict.kind, expected,
                "\(label): expected \(expected), got "
                + "\(verdict.kind) (\(verdict.evidence))")
            // the deviation is signed (the chain-broken verdict
            // has none)
            if verdict.kind == .backJump {
                XCTAssertLessThan(
                    verdict.deviationSeconds ?? 0, 0)
            }
            if verdict.kind == .forwardJump {
                XCTAssertGreaterThan(
                    verdict.deviationSeconds ?? 0, 0)
            }
            // every verdict carries the limitation note (B's
            // red line: no absolute-trust claims anywhere)
            XCTAssertFalse(verdict.limitationNote.isEmpty)
        }
    }

    func test_b03_consistency_is_not_clean_bill() {
        // the red line: a consistent verdict never claims the
        // clock was untouched - the limitation text says so
        let verdict = checkWallClock(
            baseline: WallClockBaseline(
                anchorWall: t0, anchorMonotonicSeconds: 0,
                bootID: "b"),
            sample: ClockSample(
                wall: t0.addingTimeInterval(5),
                monotonicSeconds: 5, bootID: "b"))
        XCTAssertEqual(verdict.kind, .consistent)
        XCTAssertTrue(verdict.limitationNote
            .contains("NOT evidence"))
    }

    // MARK: B09 - the simulated-source flag's three honest
    // states (positive / absent / the real-sensor case)

    func test_b09_simulated_source_signals() {
        func report(_ simulated: Bool?) -> LocationRiskReport {
            assessLocation(fix: LocationSample(
                latitude: 1.0, longitude: 2.0, accuracyM: 10.0,
                timestamp: Date(), source: .gnss,
                isSimulatedBySoftware: simulated))
        }
        // POSITIVE: the hard evidence wording
        let positive = report(true)
        XCTAssertTrue(positive.spoofRiskSignals.contains {
            $0.contains("SIMULATED LOCATION SOURCE") })

        // ABSENT: the unavailable wording (never evidence of
        // genuineness)
        let absent = report(nil)
        XCTAssertTrue(absent.spoofRiskSignals.contains {
            $0.contains("not reported by the platform") })

        // the default init keeps the absent semantics (the
        // pre-iOS-14 and injected-test cases)
        XCTAssertNil(LocationSample(
            latitude: 0, longitude: 0, accuracyM: nil
        ).isSimulatedBySoftware)
    }

    // MARK: B01 re-verification (the inherited model stays
    // green under the breakthrough's own gate)

    func test_b01_inherited_model_holds() {
        // the reboot branch: UNKNOWN, never fabricated
        let anchor = TimeAnchorReceipt(
            serverReceivedAt: t0, rttSeconds: 0.2,
            anchorMonotonic: 50, bootID: "boot-A",
            ttlSeconds: 86400)
        let afterReboot = ClockSample(
            wall: t0.addingTimeInterval(100),
            monotonicSeconds: 1, bootID: "boot-B")
        let est = computeInterval(anchor: anchor,
                                  capture: afterReboot)
        XCTAssertEqual(est.state, .unknown)
        XCTAssertNil(est.estimated)

        // the honest extrapolation: bounded, never certified
        let normal = computeInterval(
            anchor: anchor,
            capture: ClockSample(
                wall: t0.addingTimeInterval(100),
                monotonicSeconds: 150, bootID: "boot-A"))
        XCTAssertEqual(normal.state, .extrapolated)
        XCTAssertNotNil(normal.earliest)
        XCTAssertNotNil(normal.latest)
        XCTAssertTrue(normal.confidenceReasons.contains {
            $0.contains("BOUNDED ESTIMATE") })
    }
}
