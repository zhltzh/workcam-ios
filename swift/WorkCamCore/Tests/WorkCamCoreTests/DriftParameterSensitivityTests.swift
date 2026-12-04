// DT-03 D10: the drift-parameter SENSITIVITY table - the model
// at 50 / 250 / 500 / 1000 ppm across the four horizons, with
// the LINEARITY in the parameter pinned (drift scales exactly
// with ppm at every horizon). The 250ppm default stays an
// ASSUMPTION (the D01 note) - this table is what changes if a
// real-device calibration ever replaces it.

import XCTest
import WorkCamTime

final class DriftParameterSensitivityTests: XCTestCase {

    private let rtt = 0.4
    private let res = 0.001

    private func uncertainty(after delta: Double,
                             ppm: Double) -> Double {
        let anchor = TimeAnchorReceipt(
            serverReceivedAt: Date(timeIntervalSince1970: 1e6),
            rttSeconds: rtt, anchorMonotonic: 0,
            bootID: "b", ttlSeconds: 30 * 86_400)
        let capture = ClockSample(
            wall: Date(timeIntervalSince1970: 1e6 + delta),
            monotonicSeconds: delta, bootID: "b")
        let est = computeInterval(anchor: anchor, capture: capture,
            clock: DeviceClockModel(driftPPM: ppm))
        return est.uncertaintySeconds!
    }

    /// The table: every (ppm, horizon) cell - drift = delta *
    /// ppm * 1e-6 exactly; the 50ppm row is a high-grade TCXO,
    /// 1000ppm a cold cheap crystal - the model states what each
    /// WOULD mean, never that any device achieves one.
    func test_D10_the_sensitivity_table() {
        let horizons: [(String, Double)] = [
            ("1h", 3_600), ("24h", 86_400),
            ("7d", 604_800), ("30d", 2_592_000)]
        let ppms: [Double] = [50, 250, 500, 1000]
        for (name, delta) in horizons {
            for ppm in ppms {
                let u = uncertainty(after: delta, ppm: ppm)
                let drift = delta * ppm * 1e-6
                XCTAssertEqual(
                    u, rtt / 2 + drift + res, accuracy: 0.01,
                    "\(name) @ \(ppm)ppm: drift \(drift)s")
            }
        }
    }

    /// The parameter linearity: doubling the ppm doubles the
    /// drift at EVERY horizon (the model has no ppm threshold
    /// or curvature - what the calibration data would test).
    func test_D10_the_parameter_scales_linearly() {
        for delta in [3_600.0, 86_400.0, 604_800.0, 2_592_000.0] {
            let base = uncertainty(after: delta, ppm: 100)
                - rtt / 2 - res
            let doubled = uncertainty(after: delta, ppm: 200)
                - rtt / 2 - res
            let decupled = uncertainty(after: delta, ppm: 1000)
                - rtt / 2 - res
            XCTAssertEqual(doubled / base, 2.0, accuracy: 0.0001)
            XCTAssertEqual(decupled / base, 10.0, accuracy: 0.0001)
        }
    }

    /// The horizon x ppm cross-product linearity: drift(30d,
    /// 50ppm) == drift(24h) * 30 * (50/250) - the table is one
    /// linear surface, which is exactly the assumption D01
    /// names.
    func test_D10_the_table_is_one_linear_surface() {
        let hour1 = uncertainty(after: 3_600, ppm: 250)
            - rtt / 2 - res
        let day30 = uncertainty(after: 2_592_000, ppm: 50)
            - rtt / 2 - res
        XCTAssertEqual(
            day30, hour1 * 720 * 0.2, accuracy: 0.01)
    }

    /// The reboot UNKNOWN is INDEPENDENT of the parameter: no
    /// ppm value resurrects an interval across a broken
    /// monotonic chain.
    func test_D10_reboot_unknown_is_parameter_free() {
        for ppm in [50.0, 250.0, 1000.0] {
            let anchor = TimeAnchorReceipt(
                serverReceivedAt: Date(
                    timeIntervalSince1970: 1e6),
                rttSeconds: rtt, anchorMonotonic: 0,
                bootID: "b1", ttlSeconds: 30 * 86_400)
            let capture = ClockSample(
                wall: Date(timeIntervalSince1970: 1e6 + 3_600),
                monotonicSeconds: 3_600, bootID: "b2")
            let est = computeInterval(
                anchor: anchor, capture: capture,
                clock: DeviceClockModel(driftPPM: ppm))
            XCTAssertEqual(est.state, .unknown)
            XCTAssertNil(est.uncertaintySeconds)
        }
    }
}
