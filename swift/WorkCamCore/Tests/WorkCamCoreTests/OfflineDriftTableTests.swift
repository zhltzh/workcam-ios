// OVERNIGHT-OFFENSIVE-02 D08: the offline-drift TABLE regression -
// the model's explicit assumptions pinned at the four mandated
// horizons (1 hour / 24 hours / 7 days / 30 days). THE MODEL
// (stated, never blurred):
//   drift = delta_t * 250ppm * 1e-6      (the conservative
//        DeviceClockModel default - no real-device calibration
//        has narrowed it; a TM22 device leg may, then THIS
//        table updates with it)
//   uncertainty = halfRTT + drift + resolution
// The table's exact purpose: any change to the model constants
// (driftPPM, the resolution, the formula shape) must surface
// HERE, in seconds, at the horizons the field actually works.

import XCTest
import WorkCamTime

final class OfflineDriftTableTests: XCTestCase {

    private let rtt = 0.4          // the anchor's round trip
    private let res = 0.001         // the monotonic resolution

    private func estimate(afterSeconds delta: Double)
            -> TimeEstimate {
        let anchor = TimeAnchorReceipt(
            serverReceivedAt: Date(timeIntervalSince1970: 1_000_000),
            rttSeconds: rtt,
            anchorMonotonic: 0,
            bootID: "boot-1",
            ttlSeconds: 30 * 86_400)
        let capture = ClockSample(
            wall: Date(timeIntervalSince1970: 1_000_000 + delta),
            monotonicSeconds: delta,
            bootID: "boot-1")
        return computeInterval(anchor: anchor, capture: capture)
    }

    /// The mandated horizons table. drift = delta * 250e-6;
    /// uncertainty = halfRTT + drift + res.
    func test_D08_the_four_horizons_table() {
        let model = DeviceClockModel()
        XCTAssertEqual(model.driftPPM, 250.0,
            "the conservative default is part of THIS table's "
            + "contract - changing it changes every horizon row")
        let horizons: [(String, Double, Double)] = [
            ("1 hour", 3_600, 0.9),
            ("24 hours", 86_400, 21.6),
            ("7 days", 604_800, 151.2),
            ("30 days", 2_592_000, 648.0),
        ]
        for (name, delta, expectedDrift) in horizons {
            let est = estimate(afterSeconds: delta)
            guard let u = est.uncertaintySeconds else {
                return XCTFail("\(name): no uncertainty")
            }
            XCTAssertEqual(
                u, rtt / 2 + expectedDrift + res, accuracy: 0.01,
                "\(name): uncertainty = halfRTT + drift + res")
        }
    }

    /// 30 days still extrapolates (the interval is bounded and
    /// honest); only the TTL expiry - a POLICY gate, not a
    /// clock fact - flips the state.
    func test_D08_thirty_days_stays_a_bounded_estimate() {
        let est = estimate(afterSeconds: 2_592_000)
        XCTAssertEqual(est.state, .extrapolated)
        XCTAssertNotNil(est.earliest)
        XCTAssertNotNil(est.latest)
        XCTAssertFalse(TimeEstimate.honestyNote.isEmpty,
            "every estimate carries the honesty note - a "
            + "bounded estimate is never a certified time")
    }

    /// The growth is LINEAR in the offline span (the model has
    /// no cliff, no saturation - what you see at 24h is 24x
    /// what you see at 1h, exactly).
    func test_D08_growth_is_linear_no_hidden_cliff() {
        let one = estimate(afterSeconds: 3_600)
        let day = estimate(afterSeconds: 86_400)
        let week = estimate(afterSeconds: 604_800)
        let u1 = one.uncertaintySeconds!
        let u24 = day.uncertaintySeconds!
        let u7d = week.uncertaintySeconds!
        // (u24 - halfRTT - res) / (u1 - halfRTT - res) == 24
        let d1 = u1 - rtt / 2 - res
        let d24 = u24 - rtt / 2 - res
        let d7 = u7d - rtt / 2 - res
        XCTAssertEqual(d24 / d1, 24.0, accuracy: 0.001)
        XCTAssertEqual(d7 / d1, 168.0, accuracy: 0.001)
    }

    /// The model's honest answer at the reboot boundary is
    /// UNKNOWN at every horizon - a broken monotonic chain never
    /// fabricates an interval.
    func test_D08_reboot_is_unknown_at_every_horizon() {
        for delta in [3_600.0, 86_400.0, 604_800.0, 2_592_000.0] {
            let anchor = TimeAnchorReceipt(
                serverReceivedAt: Date(
                    timeIntervalSince1970: 1_000_000),
                rttSeconds: rtt, anchorMonotonic: 0,
                bootID: "boot-1", ttlSeconds: 30 * 86_400)
            let capture = ClockSample(
                wall: Date(timeIntervalSince1970:
                    1_000_000 + delta),
                monotonicSeconds: delta,
                bootID: "boot-2")       // the restart
            let est = computeInterval(anchor: anchor,
                                     capture: capture)
            XCTAssertEqual(est.state, .unknown,
                "at \(delta)s the restart must stay UNKNOWN")
            XCTAssertNil(est.uncertaintySeconds)
        }
    }
}
