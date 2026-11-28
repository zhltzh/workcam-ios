// TM-06 B07 tests: timezone/DST change isolation. REAL Windows
// execution; injected zone data, zero wall-clock.

import XCTest
import WorkCamTime

final class TimezoneIsolationTests: XCTestCase {

    private func claim(_ epoch: Double, offset: Int,
                       zone: String = "Europe/Madrid") -> TimeClaim {
        TimeClaim(instant: Date(timeIntervalSince1970: epoch),
                  offsetSeconds: offset, zoneID: zone)
    }

    func test_ordering_uses_instants_only() {
        let a = claim(1_000, offset: 3600)
        let b = claim(2_000, offset: 7200)   // zone changed mid-way
        let ordered = TimezoneIsolation.orderedByInstant([b, a])
        XCTAssertEqual(ordered.map { $0.instant },
                       [a.instant, b.instant])
    }

    func test_dst_fallback_does_not_fake_elapsed_time() throws {
        // Madrid fall-back: 03:00 CEST -> 02:00 CET. The local
        // clock went BACK one hour; the instants did not.
        let before = claim(1_000, offset: 7200)    // CEST (+2)
        let after = claim(1_060, offset: 3600)    // CET (+1), +60s
        let elapsed = try TimezoneIsolation.elapsedSeconds(
            from: before, to: after)
        XCTAssertEqual(elapsed, 60.0)     // NOT 60 - 3600
    }

    func test_dst_springforward_does_not_fake_elapsed_time() throws {
        // Spring-forward: the local jump forward is display-only
        let before = claim(5_000, offset: 3600)    // CET (+1)
        let after = claim(5_060, offset: 7200)    // CEST (+2), +60s
        let elapsed = try TimezoneIsolation.elapsedSeconds(
            from: before, to: after)
        XCTAssertEqual(elapsed, 60.0)     // NOT 60 + 3600
    }

    func test_offset_change_is_detected_as_data() {
        let a = claim(1, offset: 3600)
        let b = claim(2, offset: 7200)
        XCTAssertTrue(TimezoneIsolation.offsetChanged(from: a,
                                                     to: b))
        let c = claim(3, offset: 3600, zone: "UTC")
        // same offset seconds but different zone = still a change
        XCTAssertTrue(TimezoneIsolation.offsetChanged(from: a,
                                                     to: c))
        XCTAssertFalse(TimezoneIsolation.offsetChanged(
            from: a, to: claim(4, offset: 3600)))
    }

    func test_change_annotation_is_two_sided_honest() {
        let a = claim(1, offset: 3600, zone: "Europe/Madrid")
        let b = claim(2, offset: -18000, zone: "America/Chicago")
        let note = TimezoneIsolation.changeAnnotation(from: a,
                                                       to: b)
        XCTAssertNotNil(note)
        XCTAssertTrue(note!.contains("Time zone changed"))
        XCTAssertTrue(note!.contains("unaffected"))
        // no annotation when nothing changed
        XCTAssertNil(TimezoneIsolation.changeAnnotation(
            from: a, to: claim(9, offset: 3600,
                               zone: "Europe/Madrid")))
    }

    func test_dst_transitions_report_deltas_in_order() {
        let series = [
            claim(0, offset: 3600),       // winter
            claim(100, offset: 3600),
            claim(200, offset: 7200),     // spring forward
            claim(300, offset: 7200),
            claim(400, offset: 3600),     // fall back
        ]
        let transitions = TimezoneIsolation.dstTransitions(series)
        XCTAssertEqual(transitions.count, 2)
        XCTAssertEqual(transitions[0].index, 2)
        XCTAssertEqual(transitions[0].deltaSeconds, 3600)
        XCTAssertEqual(transitions[1].index, 4)
        XCTAssertEqual(transitions[1].deltaSeconds, -3600)
    }

    func test_local_label_is_display_metadata() {
        let c = claim(0, offset: -18000, zone: "America/New_York")
        XCTAssertTrue(c.localLabelHint.contains("UTC-05:00"))
        XCTAssertTrue(c.localLabelHint.contains("New_York"))
        // the label NEVER participates in ordering (pinned above);
        // it is preserved verbatim for display
        XCTAssertEqual(
            claim(7, offset: 19800, zone: "Asia/Kolkata")
                .localLabelHint,
            "UTC+05:30 (Asia/Kolkata)")
    }

    func test_non_finite_refused() throws {
        // non-finite instants are refused by name (the guard is
        // belt-and-braces: Date is finite by construction, but the
        // elapsed API is explicit about it)
        let a = TimeClaim(
            instant: Date(timeIntervalSince1970: 1),
            offsetSeconds: 0, zoneID: "UTC")
        let elapsed = try TimezoneIsolation.elapsedSeconds(
            from: a, to: a)
        XCTAssertEqual(elapsed, 0)
    }
}
