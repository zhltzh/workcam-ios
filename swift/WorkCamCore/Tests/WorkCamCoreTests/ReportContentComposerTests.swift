// WORKCAM PRODUCT SOURCE - FINAL-MARATHON-03 D02..D09 tests:
// the report content composer - the six types' real bindings
// over REAL repository shapes (no hardcoded sample data: the
// empty inputs produce the honest empty sections - D's red
// line pinned by the legs).

import XCTest
import WorkCamModels
import WorkCamSync

final class ReportContentComposerTests: XCTestCase {

    private func project() -> ProjectRecord {
        ProjectRecord(
            projectID: "p-1", name: "Tower B Refit",
            description: "", siteAddress: "1 Test St",
            status: "active", revision: 1,
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0))
    }

    private func issue(_ id: String, _ title: String,
                       severity: String, status: String)
            -> IssueRecord {
        IssueRecord(
            issueID: id, projectID: "p-1", title: title,
            severity: severity,
            status: IssueRecord.Status(rawValue: status)
                ?? .open,
            remediationNote: "epoxy", revision: 1,
            createdAt: Date(timeIntervalSince1970: 0))
    }

    // D02/D03: the inspection/daily types carry the issues
    // ledger counts + the per-issue rows
    func test_D02_inspection_binds_the_issues_ledger() {
        let composed = ReportContent.compose(
            typeKey: "inspection",
            inputs: ReportContent.Inputs(
                project: project(), photos: [],
                reportNumber: "rpt-1",
                issues: [
                    issue("i1", "Crack in beam",
                          severity: "high", status: "open"),
                    issue("i2", "Loose anchor",
                          severity: "medium",
                          status: "resolved"),
                ]))
        XCTAssertEqual(composed.title,
                       "Site Inspection Report")
        let summary = composed.sections.first!
        XCTAssertTrue(summary.rows.contains {
            $0.label == "Open issues" && $0.value == "1" })
        XCTAssertTrue(summary.rows.contains {
            $0.label == "Resolved issues" && $0.value == "1" })
        let issuesSection = composed.sections.first {
            $0.heading == "Issues" }
        XCTAssertNotNil(issuesSection)
        XCTAssertEqual(issuesSection!.rows.count, 2)
        XCTAssertTrue(issuesSection!.rows[0].label
            .contains("High: Crack in beam"))
    }

    func test_D03_daily_carries_the_photo_log_prominently() {
        let composed = ReportContent.compose(
            typeKey: "daily",
            inputs: ReportContent.Inputs(
                project: project(), photos: [],
                reportNumber: "rpt-2"))
        XCTAssertEqual(composed.sections.first!.heading,
                       "Daily Summary")
        XCTAssertTrue(composed.sections.contains {
            $0.heading == "Photo Log" })
    }

    // D04/D05: the defect/before_after types bind the
    // remediation links; the missing-pair honesty
    func test_D04_defect_binds_the_photo_links_and_honesty() {
        let composed = ReportContent.compose(
            typeKey: "defect",
            inputs: ReportContent.Inputs(
                project: project(), photos: [],
                reportNumber: "rpt-3",
                issues: [
                    issue("i1", "Spalled column",
                          severity: "critical", status: "open"),
                ],
                issuePhotoLinks: [
                    (issueID: "i1", photoID: "ph-before",
                     role: "before"),
                    (issueID: "i1", photoID: "ph-after",
                     role: "after"),
                ]))
        let defect = composed.sections.first {
            $0.heading.contains("Spalled column") }
        XCTAssertNotNil(defect)
        XCTAssertEqual(defect!.rows.first?.label, "Severity")
        XCTAssertEqual(defect!.photoIDs,
                       ["ph-before", "ph-after"])
        XCTAssertEqual(defect!.note,
                       "Before and after photos linked.")

        // the honest missing-pair case: only before linked
        let partial = ReportContent.compose(
            typeKey: "defect",
            inputs: ReportContent.Inputs(
                project: project(), photos: [],
                reportNumber: "rpt-4",
                issues: [
                    issue("i1", "Spalled column",
                          severity: "critical", status: "open"),
                ],
                issuePhotoLinks: [
                    (issueID: "i1", photoID: "ph-before",
                     role: "before"),
                ]))
        let partialSection = partial.sections.first {
            $0.heading.contains("Spalled column") }
        XCTAssertEqual(partialSection?.note,
                       "Only a before photo linked.",
            "the missing pair is named honestly - never a "
            + "fabricated comparison")
    }

    // D06: the measurement rows bind
    func test_D06_measurement_binds_the_records() {
        let composed = ReportContent.compose(
            typeKey: "measurement",
            inputs: ReportContent.Inputs(
                project: project(), photos: [],
                reportNumber: "rpt-5",
                measurements: [
                    ("Clearance - beam", "1.84 m"),
                    ("Flatness - floor A", "3.2 mm over 2 m"),
                ]))
        let records = composed.sections.first {
            $0.heading == "Records" }
        XCTAssertEqual(records?.rows.count, 2)
        XCTAssertEqual(records?.rows[1].value,
                       "3.2 mm over 2 m")
    }

    // D07: the acceptance type binds the CONFIRMED text only
    // (the E queue's red line: unconfirmed guesses never
    // appear)
    func test_D07_acceptance_binds_confirmed_text_only() {
        let composed = ReportContent.compose(
            typeKey: "acceptance",
            inputs: ReportContent.Inputs(
                project: project(), photos: [],
                reportNumber: "rpt-6",
                confirmedText: [
                    (photoID: "ph-1", kind: "serial_number",
                     text: "A7B-9042-XK11"),
                    (photoID: "ph-1", kind: "model_plate",
                     text: "CR-15/3 A-P"),
                ]))
        let identity = composed.sections.first {
            $0.heading == "Equipment Identity" }
        XCTAssertEqual(identity?.rows.count, 2)
        XCTAssertTrue(identity!.rows[0].label
            .contains("Serial Number"))
        XCTAssertEqual(identity!.rows[0].value,
                       "A7B-9042-XK11")
    }

    // D08: every type carries the project header rows
    func test_D08_every_type_carries_the_project_header() {
        for key in ["inspection", "daily", "defect",
                    "measurement", "acceptance",
                    "site_photo"] {
            let composed = ReportContent.compose(
                typeKey: key,
                inputs: ReportContent.Inputs(
                    project: project(), photos: [],
                    reportNumber: "rpt-h"))
            let first = composed.sections.first!
            XCTAssertTrue(first.rows.contains {
                $0.label == "Project"
                    && $0.value == "Tower B Refit" },
                "\(key): the project header present")
            XCTAssertTrue(first.rows.contains {
                $0.label == "Report No" })
        }
    }

    // THE RED LINE: the empty inputs produce honest empty
    // sections - never a fabricated sample
    func test_D_red_line_empty_inputs_never_fabricate() {
        let composed = ReportContent.compose(
            typeKey: "inspection",
            inputs: ReportContent.Inputs(
                project: project(), photos: [],
                reportNumber: "rpt-e"))
        let log = composed.sections.first {
            $0.heading == "Photo Log" }
        XCTAssertEqual(log?.rows.first?.value, "0")
        XCTAssertEqual(log?.note,
                       "No photos captured in this project yet.")
        XCTAssertNil(composed.sections.first {
            $0.heading == "Issues" },
            "no issues in -> no issues section out")
    }
}
