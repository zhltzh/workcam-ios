// FM-03 D15: the six report types' FIELD-COMPLETENESS matrix - the
// composer must emit every mandated section/row per type, and a
// missing input must render its honest "-"/empty state, never a
// fabricated value. One test per type + the shared red lines.

import XCTest
import WorkCamSync

final class ComposerFieldMatrixTests: XCTestCase {

    private func fullInputs() -> ReportContent.Inputs {
        ReportContent.Inputs(
            project: ProjectRecord(
                projectID: "p1", name: "Matrix Tower",
                description: "the north wing",
                siteAddress: "1 Matrix Ave",
                createdAt: Date(timeIntervalSince1970: 100),
                updatedAt: Date(timeIntervalSince1970: 100)),
            photos: [PhotoRecord(
                photoID: "ph-1", projectID: "p1",
                originalSHA256: String(repeating: "a", count: 64),
                originalFilename: "photo-1.jpg",
                mimeType: "image/jpeg", byteSize: 1000,
                capturedAt: Date(timeIntervalSince1970: 200),
                hasOriginalOnDisk: true, isBound: false,
                state: "active", locationPathDisplay: "L2 / Room 4",
                createdAt: Date(timeIntervalSince1970: 200))],
            reportNumber: "R-001",
            issues: [IssueRecord(
                issueID: "is-1", projectID: "p1",
                title: "Crack in beam", severity: "high",
                remediationNote: "Epoxy fill per spec",
                createdAt: Date(timeIntervalSince1970: 300))],
            issuePhotoLinks: [
                ("is-1", "ph-1", "before"),
                ("is-1", "ph-1", "after")],
            measurements: [("Clearance", "2.40 m")],
            confirmedText: [("ph-1", "serial_number", "SN-771")])
    }

    private func headings(_ c: ReportContent.Composed) -> [String] {
        c.sections.map(\.heading)
    }

    /// The matrix semantics: a field MUST appear SOMEWHERE in the
    /// composed type (the composer varies the SECTION headings per
    /// type - the field presence is the invariant, not the
    /// section name).
    private func rowValue(_ c: ReportContent.Composed,
                          key: String) -> String? {
        c.sections.flatMap(\.rows).first {
            $0.0 == key }?.1
    }

    private func hasRow(_ c: ReportContent.Composed,
                        key: String, _ value: String) -> Bool {
        c.sections.flatMap(\.rows).contains {
            $0.0 == key && $0.1 == value }
    }

    // every type carries the project header block
    func test_every_type_carries_the_project_header() {
        let inputs = fullInputs()
        for key in ["site_photo", "inspection", "daily", "defect",
                    "before_after", "measurement", "acceptance"] {
            let c = ReportContent.compose(typeKey: key,
                                          inputs: inputs)
            XCTAssertEqual(rowValue(c, key: "Project"),
                           "Matrix Tower",
                           "\(key) lost the project name")
            XCTAssertEqual(rowValue(c, key: "Report No"), "R-001",
                           "\(key) lost the report number")
            XCTAssertEqual(rowValue(c, key: "Site"), "1 Matrix Ave",
                           "\(key) lost the site address")
        }
    }

    func test_inspection_type_fields() {
        let c = ReportContent.compose(typeKey: "inspection",
                                       inputs: fullInputs())
        XCTAssertEqual(
            rowValue(c, key: "Photos included"), "1")
        // the issues ledger: severity-prefixed rows with the state
        XCTAssertTrue(hasRow(c, key: "High: Crack in beam", "Open"),
            "the inspection lost its issue ledger row")
    }

    func test_defect_type_carries_every_issue() {
        let c = ReportContent.compose(typeKey: "defect",
                                       inputs: fullInputs())
        // the per-issue section with the before/after links
        XCTAssertTrue(headings(c).contains("Defect: Crack in beam"),
            "the defect report lost its per-issue section")
        let section = c.sections.first {
            $0.heading == "Defect: Crack in beam" }
        XCTAssertNotNil(section)
        XCTAssertTrue(section!.rows.contains {
            $0.0 == "Severity" && $0.1 == "High" })
        // both links -> the before/after note, never a fabricated
        // comparison
        XCTAssertNotNil(section!.note)
        XCTAssertTrue(section!.note!.contains("efore"),
            "the linked-pair note must state the before/after")
    }

    func test_measurement_type_carries_every_row() {
        let c = ReportContent.compose(typeKey: "measurement",
                                       inputs: fullInputs())
        XCTAssertTrue(hasRow(c, key: "Clearance", "2.40 m"),
            "the measurement row went missing")
    }

    func test_before_after_links_render() {
        let c = ReportContent.compose(typeKey: "before_after",
                                       inputs: fullInputs())
        // the per-issue remediation section rides this type too
        XCTAssertTrue(headings(c).contains("Defect: Crack in beam")
            || c.sections.flatMap(\.rows).contains {
                $0.1.contains("ph-1") },
            "the before/after type lost its photo links")
    }

    // the honest-absence red lines: an EMPTY input renders the
    // honest state, never a fabricated value
    func test_empty_inputs_never_fabricate() {
        let inputs = ReportContent.Inputs(
            project: ProjectRecord(
                projectID: "p1", name: "Empty Site",
                createdAt: Date(timeIntervalSince1970: 1),
                updatedAt: Date(timeIntervalSince1970: 1)),
            photos: [], reportNumber: "R-EMPTY")
        for key in ["site_photo", "inspection", "daily", "defect",
                    "before_after", "measurement", "acceptance"] {
            let c = ReportContent.compose(typeKey: key,
                                          inputs: inputs)
            XCTAssertEqual(
                rowValue(c, key: "Photos included"), "0",
                "\(key) fabricated a photo count")
            // no section anywhere claims an issue/measure/text that
            // does not exist
            XCTAssertFalse(headings(c).contains {
                $0.hasPrefix("Defect: ") },
                "\(key) fabricated a defect section")
            let allRows = c.sections.flatMap(\.rows)
            XCTAssertFalse(allRows.contains { $0.1 == "2.40 m" })
            XCTAssertFalse(allRows.contains { $0.1 == "SN-771" })
            XCTAssertFalse(allRows.contains {
                $0.1 == "Crack in beam" })
        }
    }

    func test_confirmed_text_only_via_the_confirmed_store() {
        let c = ReportContent.compose(typeKey: "acceptance",
                                       inputs: fullInputs())
        // the confirmed OCR row surfaces under the confirmed
        // section - the ONLY path OCR text ever enters a report
        let found = c.sections.contains {
            $0.rows.contains { $0.1 == "SN-771" } }
        XCTAssertTrue(found,
            "the acceptance type lost the confirmed plate text")
    }

    // L13: the branding rows ride the header when configured -
    // and the unconfigured case is the exact legacy layout
    func test_L13_branding_rides_the_header() {
        let base = fullInputs()
        let branded = ReportContent.Inputs(
            project: base.project,
            photos: base.photos,
            reportNumber: "R-001",
            issues: base.issues,
            issuePhotoLinks: base.issuePhotoLinks,
            measurements: base.measurements,
            confirmedText: base.confirmedText,
            branding: ["company_name": "Acme Civil Ltd",
                       "report_prefix": "ACME"])
        let c = ReportContent.compose(typeKey: "inspection",
                                       inputs: branded)
        let rows = c.sections.flatMap(\.rows)
        let prepared = rows.first { $0.0 == "Prepared by" }
        XCTAssertEqual(prepared?.1, "Acme Civil Ltd",
            "the company name must head the report")
        let reportNo = rows.first { $0.0 == "Report No" }
        XCTAssertEqual(reportNo?.1, "ACME-R-001",
            "the report number must gain the prefix")
        // the unconfigured case: no Prepared-by row, the legacy
        // report number
        let plain = ReportContent.compose(
            typeKey: "inspection", inputs: fullInputs())
        let plainRows = plain.sections.flatMap(\.rows)
        XCTAssertNil(plainRows.first { $0.0 == "Prepared by" },
            "an unconfigured report must never fabricate a company")
        let plainNo = plainRows.first { $0.0 == "Report No" }
        XCTAssertEqual(plainNo?.1, "R-001")
    }
}
