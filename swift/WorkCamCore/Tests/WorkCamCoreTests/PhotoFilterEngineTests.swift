// WORKCAM PRODUCT SOURCE - B15: the photo filter engine's REAL
// boundary tests. Windows real Swift execution.
//
// THE B11 RED LINES PINNED HERE:
//   1. Today is the DEVICE calendar's day (the dayline splits
//      23:59:59 from 00:00:00 - both sides pinned)
//   2. Queued reads the REAL queue set - a photo without an
//      unconfirmed outbox op is NOT queued, even when unbound
//   3. Archived photos only surface under .archived

import XCTest
import WorkCamSync
@testable import WorkCamSync

final class PhotoFilterEngineTests: XCTestCase {

    private func photo(_ id: String,
                      captured: Date? = nil,
                      tags: Set<String> = [],
                      category: String = "",
                      note: String = "",
                      state: String = "active") -> PhotoRecord {
        PhotoRecord(
            photoID: id, projectID: "p1",
            originalFilename: "\(id).jpg",
            mimeType: "image/jpeg", byteSize: 10,
            capturedAt: captured, tags: tags,
            category: category, note: note,
            hasOriginalOnDisk: true,
            isBound: false, state: state,
            createdAt: Date(timeIntervalSince1970: 100))
    }

    // MARK: B11 - the Queued filter reads the real queue

    func test_queued_reads_the_real_queue_not_a_guess() {
        let a = photo("a")
        let b = photo("b")
        let queued = PhotoFilterEngine.apply(
            .queuedForSync, to: [a, b],
            pendingSyncIDs: ["a"])
        XCTAssertEqual(queued.map(\.photoID), ["a"])
    }

    func test_unbound_photo_with_no_queue_op_is_not_queued() {
        // isBound == false used to be the (wrong) signal; with an
        // EMPTY queue an unbound photo is NOT shown as Queued
        let a = photo("a")     // isBound false, no queue op
        let queued = PhotoFilterEngine.apply(
            .queuedForSync, to: [a], pendingSyncIDs: [])
        XCTAssertTrue(queued.isEmpty)
    }

    // MARK: B11 - the Today dayline (both sides)

    func test_today_dayline_both_sides() {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let yesterdayEnd = todayStart.addingTimeInterval(-1)
        let tomorrowStart = todayStart.addingTimeInterval(
            24 * 3600)
        let yesterdayLast = photo("y",
            captured: yesterdayEnd)     // 23:59:59 yesterday
        let todayFirst = photo("t0",
            captured: todayStart)        // 00:00:00 today
        let todayLast = photo("t1",
            captured: todayStart.addingTimeInterval(-1 + 24*3600))
        let tomorrowFirst = photo("m",
            captured: tomorrowStart)    // 00:00:00 tomorrow

        let got = PhotoFilterEngine.apply(
            .today, to: [yesterdayLast, todayFirst, todayLast,
                         tomorrowFirst])
        XCTAssertEqual(got.map(\.photoID), ["t0", "t1"])
    }

    // MARK: B14 - archived only under .archived

    func test_archived_only_surfaces_under_the_archived_chip() {
        let live = photo("live")
        let archived = photo("gone", state: "archived")
        XCTAssertEqual(
            PhotoFilterEngine.apply(.all, to: [live, archived])
                .map(\.photoID),
            ["live"])
        XCTAssertEqual(
            PhotoFilterEngine.apply(.archived,
                                    to: [live, archived])
                .map(\.photoID),
            ["gone"])
        // every OTHER chip also excludes the archived rows
        XCTAssertEqual(
            PhotoFilterEngine.apply(.withLocation,
                                    to: [archived])
                .count, 0)
        XCTAssertEqual(
            PhotoFilterEngine.apply(.untagged,
                                    to: [archived])
                .count, 0)
    }

    // MARK: the filter vocabulary stays honest

    func test_untagged_needs_both_tags_and_note_empty() {
        let tagged = photo("tagged", tags: ["wall"])
        let noted = photo("noted", note: "n")
        let clean = photo("clean")
        let got = PhotoFilterEngine.apply(
            .untagged, to: [tagged, noted, clean])
        XCTAssertEqual(got.map(\.photoID), ["clean"])
    }

    func test_with_location_requires_a_timestamp() {
        let located = photo("loc",
            captured: Date(timeIntervalSince1970: 5))
        let bare = photo("bare")
        let got = PhotoFilterEngine.apply(
            .withLocation, to: [located, bare])
        XCTAssertEqual(got.map(\.photoID), ["loc"])
    }
}
