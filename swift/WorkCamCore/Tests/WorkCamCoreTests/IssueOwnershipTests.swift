// UO-01 G11 rule tests: the remediation ownership - the defect
// sections carry the assignee and the due date WHEN SET, render
// NEITHER when absent (never a fabricated owner/due), and the
// IssueRecord decodes its pre-G11 JSON shape as the honest
// defaults (the backward-compatibility red line).

import XCTest
@testable import WorkCamSync

final class IssueOwnershipTests: XCTestCase {

    private func project() -> ProjectRecord {
        ProjectRecord(projectID: "p1", name: "Own Site",
                      createdAt: Date(timeIntervalSince1970: 1),
                      updatedAt: Date(timeIntervalSince1970: 1))
    }

    private func photo() -> PhotoRecord {
        PhotoRecord(photoID: "ph-1", projectID: "p1",
                    originalSHA256: String(
                        repeating: "a", count: 64),
                    originalFilename: "f.jpg",
                    mimeType: "image/jpeg", byteSize: 10,
                    capturedAt: Date(timeIntervalSince1970: 2),
                    hasOriginalOnDisk: true, isBound: false,
                    state: "active",
                    locationPathDisplay: "",
                    createdAt: Date(timeIntervalSince1970: 2))
    }

    func test_owner_and_due_ride_the_defect_section() {
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        let issue = IssueRecord(
            issueID: "is-1", projectID: "p1",
            title: "Crack", severity: "high",
            status: .open,
            assignee: "R. Mendez",
            dueDate: due,
            createdAt: Date(timeIntervalSince1970: 100))
        let c = ReportContent.compose(
            typeKey: "defect",
            inputs: ReportContent.Inputs(
                project: project(), photos: [photo()],
                reportNumber: "R-1",
                issues: [issue],
                issuePhotoLinks: [
                    ("is-1", "ph-1", "before"),
                    ("is-1", "ph-1", "after")]))
        let section = c.sections.first {
            $0.heading == "Defect: Crack" }
        XCTAssertNotNil(section)
        XCTAssertTrue(section!.rows.contains {
            $0.0 == "Owner" && $0.1 == "R. Mendez" },
            "the assignee must ride the section")
        XCTAssertTrue(section!.rows.contains {
            $0.0 == "Due" },
            "the due date must ride the section")
        let dueRow = section!.rows.first { $0.0 == "Due" }
        XCTAssertNotNil(dueRow)
        XCTAssertFalse(dueRow!.1.isEmpty)
        // the ISO date the renderer drew - the exact calendar day
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = TimeZone(identifier: "UTC")
        XCTAssertEqual(dueRow!.1,
                       df.string(from: due),
            "the Due row carries the yyyy-MM-dd day")
    }

    func test_unassigned_issue_renders_neither_row() {
        // no assignee, no due date: ZERO fabrication
        let issue = IssueRecord(
            issueID: "is-2", projectID: "p1",
            title: "Stain", severity: "low",
            status: .open,
            createdAt: Date(timeIntervalSince1970: 100))
        let c = ReportContent.compose(
            typeKey: "defect",
            inputs: ReportContent.Inputs(
                project: project(), photos: [photo()],
                reportNumber: "R-2",
                issues: [issue],
                issuePhotoLinks: [("is-2", "ph-1", "before")]))
        let section = c.sections.first {
            $0.heading == "Defect: Stain" }
        XCTAssertNotNil(section)
        XCTAssertFalse(section!.rows.contains { $0.0 == "Owner" },
            "an unassigned issue must not carry an Owner row")
        XCTAssertFalse(section!.rows.contains { $0.0 == "Due" },
            "an undated issue must not carry a Due row")
    }

    func test_pre_g11_json_decodes_as_honest_defaults() throws {
        // a row serialized BEFORE G11 carries neither key - the
        // decode must yield "" / nil, never an error
        let legacyJSON = """
        {"issue_id":"is-3","project_id":"p1","title":"Old",
         "severity":"low","status":"open",
         "remediation_note":"","revision":1,
         "created_at":100}
        """
        var dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        let rec = try dec.decode(
            IssueRecord.self,
            from: Data(legacyJSON.utf8))
        XCTAssertEqual(rec.assignee, "")
        XCTAssertNil(rec.dueDate)
        XCTAssertEqual(rec.title, "Old")
        // and the round-trip after G11 keeps the new fields
        var enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        let data = try enc.encode(rec)
        var dec2 = JSONDecoder()
        dec2.dateDecodingStrategy = .secondsSince1970
        let back = try dec2.decode(
            IssueRecord.self, from: data)
        XCTAssertEqual(back.assignee, rec.assignee)
        XCTAssertNil(back.dueDate)
    }
}
