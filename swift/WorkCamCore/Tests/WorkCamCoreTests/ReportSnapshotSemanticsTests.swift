// DT-03 C13: the report-vs-photo-state race - the composer's
// inputs are VALUE snapshots (Swift arrays are copy-on-write
// values); a photo archived (or deleted, or re-tagged) AFTER
// the caller read the rows cannot change what the report
// already carries. The test manufactures the race directly:
// read -> mutate the source state -> compose -> the composed
// output reflects the SNAPSHOT, not the later state; and a
// fresh read reflects the new state (the honest divergence
// between a rendered report and the live grid is the documented
// semantics, not a bug).

import XCTest
import WorkCamSync

final class ReportSnapshotSemanticsTests: XCTestCase {

    private func photo(_ id: String, state: String = "active")
            -> PhotoRecord {
        PhotoRecord(photoID: id, projectID: "p1",
                    originalSHA256: String(
                        repeating: "a", count: 64),
                    originalFilename: "\(id).jpg",
                    mimeType: "image/jpeg", byteSize: 100,
                    capturedAt: Date(timeIntervalSince1970: 1),
                    hasOriginalOnDisk: true, isBound: false,
                    state: state, locationPathDisplay: "",
                    createdAt: Date(timeIntervalSince1970: 1))
    }

    func test_C13_compose_is_isolated_from_later_state_changes() {
        var rows: [PhotoRecord] = []
        for i in 0..<5 {
            rows.append(photo("ph-\(i)"))
        }
        let project = ProjectRecord(
            projectID: "p1", name: "Snapshot Site",
            createdAt: Date(timeIntervalSince1970: 1),
            updatedAt: Date(timeIntervalSince1970: 1))

        // the caller reads (the snapshot moment)
        let snapshot = rows

        // the RACE: the grid mutates while the report composes
        // (an archive lands, two rows change state)
        rows[3].state = "archived"
        rows.removeLast()

        let composed = ReportContent.compose(
            typeKey: "inspection",
            inputs: ReportContent.Inputs(
                project: project, photos: snapshot,
                reportNumber: "R-S"))
        let countRow = composed.sections.flatMap(\.rows)
            .first { $0.0 == "Photos included" }
        XCTAssertEqual(countRow?.1, "5",
            "the composed report carries the SNAPSHOT's five "
            + "photos - the concurrent archive/delete cannot "
            + "reach backwards into it")

        // the honest divergence: a FRESH read sees the new state
        let recomposed = ReportContent.compose(
            typeKey: "inspection",
            inputs: ReportContent.Inputs(
                project: project, photos: rows,
                reportNumber: "R-S2"))
        let freshCount = recomposed.sections.flatMap(\.rows)
            .first { $0.0 == "Photos included" }
        XCTAssertEqual(freshCount?.1, "4",
            "the next compose - from a fresh read - sees the "
            + "live state (the divergence between the two "
            + "reports IS the documented snapshot semantics)")
    }

    func test_C13_the_photoIDs_ride_the_snapshot() {
        var rows: [PhotoRecord] = [photo("ph-A"), photo("ph-B")]
        let snapshot = rows
        rows.removeAll()
        let composed = ReportContent.compose(
            typeKey: "site_photo",
            inputs: ReportContent.Inputs(
                project: ProjectRecord(
                    projectID: "p1", name: "S",
                    createdAt: Date(timeIntervalSince1970: 1),
                    updatedAt: Date(timeIntervalSince1970: 1)),
                photos: snapshot, reportNumber: "R"))
        let photoLog = composed.sections.first {
            $0.heading == "Photo Log" }
        XCTAssertNotNil(photoLog)
        XCTAssertEqual(Set(photoLog!.photoIDs),
                       ["ph-A", "ph-B"],
            "the section's photo IDs are the snapshot's - the "
            + "caller's later mutation of its own array never "
            + "touches the composed output")
    }
}
