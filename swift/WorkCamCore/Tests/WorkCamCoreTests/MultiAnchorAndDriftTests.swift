// DT-03 D06/D09 rule tests: the multi-anchor policy (the
// freshest live receipt, the TTL verdict explicit, the stale
// anchor NEVER a fallback) and the drift collector (the
// robust median over pairs, the spread reported, the honest
// refusal below three samples, the collection-note discipline).

import XCTest
import WorkCamTime

final class MultiAnchorAndDriftTests: XCTestCase {

    private func anchor(at wall: Double, mono: Double,
                        ttl: Double = 30 * 86_400,
                        boot: String = "b") -> TimeAnchorReceipt {
        TimeAnchorReceipt(
            serverReceivedAt: Date(timeIntervalSince1970: wall),
            rttSeconds: 0.4, anchorMonotonic: mono,
            bootID: boot, ttlSeconds: ttl)
    }

    // MARK: - D06 the multi-anchor policy

    func test_freshest_live_anchor_wins() {
        let capture = ClockSample(
            wall: Date(timeIntervalSince1970: 10_000),
            monotonicSeconds: 1_000, bootID: "b")
        let old = anchor(at: 100, mono: 100)
        let fresh = anchor(at: 5_000, mono: 900)
        let staleBoot = anchor(at: 9_000, mono: 10, boot: "old-boot")
        let choice = AnchorSelection.freshest(
            anchors: [old, fresh, staleBoot],
            capture: capture)
        XCTAssertNotNil(choice)
        XCTAssertEqual(choice!.anchor.serverReceivedAt
            .timeIntervalSince1970, 5_000,
            "the FRESHEST same-boot receipt wins - the stale "
            + "other-boot receipt is not even a candidate")
        XCTAssertTrue(choice!.covered,
            "100 seconds of elapsed monotonic is inside the TTL")
    }

    func test_expired_freshest_is_reported_not_faked() {
        let capture = ClockSample(
            wall: Date(timeIntervalSince1970: 40 * 86_400),
            monotonicSeconds: 40 * 86_400, bootID: "b")
        let shortTtl = anchor(at: 0, mono: 0, ttl: 86_400)
        let choice = AnchorSelection.freshest(
            anchors: [shortTtl], capture: capture)
        XCTAssertNotNil(choice)
        XCTAssertFalse(choice!.covered,
            "the TTL verdict is EXPLICIT - the caller maps it "
            + "to the honest expired path, never a silent "
            + "extrapolation")
    }

    func test_no_live_anchor_is_nil_never_a_stale_fallback() {
        let capture = ClockSample(
            wall: Date(timeIntervalSince1970: 1_000),
            monotonicSeconds: 1_000, bootID: "b")
        // both anchors from a DIFFERENT boot: no candidate
        let choice = AnchorSelection.freshest(
            anchors: [anchor(at: 0, mono: 0, boot: "x")],
            capture: capture)
        XCTAssertNil(choice,
            "a restart breaks every chain - nil, and the caller "
            + "states UNKNOWN; never a stale-anchor fallback")
        // the empty list is nil too
        XCTAssertNil(AnchorSelection.freshest(
            anchors: [], capture: capture))
    }

    // MARK: - D09 the drift collector

    private func sample(firstWall: Double, firstMono: Double,
                        secondWall: Double,
                        secondMono: Double) -> DriftSample {
        DriftSample(
            firstServerReceivedAt: Date(
                timeIntervalSince1970: firstWall),
            firstMonotonic: firstMono,
            secondServerReceivedAt: Date(
                timeIntervalSince1970: secondWall),
            secondMonotonic: secondMono)
    }

    func test_a_perfect_clock_measures_zero() {
        let s = sample(firstWall: 0, firstMono: 0,
                       secondWall: 86_400,
                       secondMono: 86_400)
        XCTAssertEqual(s.ppm!, 0.0, accuracy: 0.001)
    }

    func test_a_fast_clock_measures_positive_ppm() {
        // the monotonic ran 0.864s ahead over one day = +10ppm
        let s = sample(firstWall: 0, firstMono: 0,
                       secondWall: 86_400,
                       secondMono: 86_400.864)
        XCTAssertEqual(s.ppm!, 10.0, accuracy: 0.001)
    }

    func test_the_median_is_robust_to_one_bad_pair() {
        // three pairs: 10ppm, 12ppm, and one network-damaged
        // outlier at +5,000ppm - the median lands ~11-12, the
        // MEAN would land ~1,674
        let good1 = sample(firstWall: 0, firstMono: 0,
                           secondWall: 100_000,
                           secondMono: 100_001.0)      // +10ppm
        let good2 = sample(firstWall: 0, firstMono: 0,
                           secondWall: 100_000,
                           secondMono: 100_001.2)      // +12ppm
        let bad = sample(firstWall: 0, firstMono: 0,
                        secondWall: 100_000,
                        secondMono: 100_500.0)      // +5000ppm
        let v = DriftCalibration.estimate(
            samples: [good1, good2, bad])
        XCTAssertEqual(v.n, 3)
        XCTAssertEqual(v.medianPPM!, 12.0, accuracy: 0.001,
            "the median resists the outlier (the mean would "
            + "land near 1,674)")
        XCTAssertGreaterThan(v.spreadPPM!, 4900,
            "the SPREAD reports the damaged collection - never "
            + "hidden")
    }

    func test_below_three_pairs_is_the_honest_refusal() {
        let v = DriftCalibration.estimate(samples: [
            sample(firstWall: 0, firstMono: 0,
                   secondWall: 100_000, secondMono: 100_001),
        ])
        XCTAssertEqual(v.n, 1)
        XCTAssertNil(v.medianPPM,
            "one pair says nothing - the refusal is the honest "
            + "answer")
        // and the note rides the type
        XCTAssertFalse(DriftCalibration.Verdict
            .collectionNote.isEmpty,
            "the collection note is part of the verdict - the "
            + "250ppm assumption stands until a review accepts "
            + "the data")
    }

    func test_degenerate_pairs_refuse() {
        // zero wall span: no rate exists
        let s = sample(firstWall: 100, firstMono: 50,
                       secondWall: 100, secondMono: 60)
        XCTAssertNil(s.ppm)
        // negative monotonic span: corrupt
        let s2 = sample(firstWall: 0, firstMono: 100,
                        secondWall: 100_000,
                        secondMono: 50)
        XCTAssertNil(s2.ppm)
        // both refuse -> the estimate counts only real rates
        let v = DriftCalibration.estimate(samples: [s, s2])
        XCTAssertEqual(v.n, 0)
        XCTAssertNil(v.medianPPM)
    }
}
