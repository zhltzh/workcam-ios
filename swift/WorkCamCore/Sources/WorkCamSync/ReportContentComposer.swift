// WORKCAM PRODUCT SOURCE - FINAL-MARATHON-03 D02..D09: the
// report CONTENT COMPOSER - the six report types' real
// business-data bindings (the layout + render engines stay
// inherited; this layer feeds them TYPE-SPECIFIC content:
// the inspection's issues, the defect's remediation links,
// the measurement's records, the before/after's pairs, the
// acceptance's confirmed text, the daily's photo log).
//
// PURE FOUNDATION (REAL Windows verification): the composer
// reads the REAL repositories' shapes and produces the
// section models the renderer draws. NO hardcoded sample
// data anywhere (D's red line): an empty project's report
// carries its honest empty sections.
//
// XCODE_PENDING: the UIKit DRAWING stays the renderer's
// Apple leg; the DATA BINDING (what each report says) is
// this file - Windows-verified.

import Foundation
import WorkCamModels
import WorkCamSync

public enum ReportContent {

    /// One section's content: a heading, key-value rows, and
    /// an optional note block (the renderer's three shapes).
    /// Equatable is manual (the labeled tuples do not
    /// synthesize).
    public struct Section: Sendable, Equatable {
        public let heading: String
        public let rows: [(label: String, value: String)]
        public let note: String?
        public let photoIDs: [String]

        public init(heading: String,
                    rows: [(String, String)],
                    note: String? = nil,
                    photoIDs: [String] = []) {
            self.heading = heading
            self.rows = rows.map {
                (label: $0.0, value: $0.1) }
            self.note = note
            self.photoIDs = photoIDs
        }

        public static func == (lhs: Section,
                               rhs: Section) -> Bool {
            lhs.heading == rhs.heading
                && lhs.note == rhs.note
                && lhs.photoIDs == rhs.photoIDs
                && lhs.rows.count == rhs.rows.count
                && zip(lhs.rows, rhs.rows).allSatisfy {
                    $0.label == $1.label
                        && $0.value == $1.value }
        }
    }

    /// One composed report (the renderer's whole input).
    public struct Composed: Sendable, Equatable {
        public let typeKey: String
        public let title: String
        public let projectNumber: String
        public let sections: [Section]

        public static func == (lhs: Composed,
                               rhs: Composed) -> Bool {
            lhs.typeKey == rhs.typeKey
                && lhs.title == rhs.title
                && lhs.projectNumber == rhs.projectNumber
                && lhs.sections == rhs.sections
        }
    }

    /// The composer inputs (the caller reads the repos):
    /// D08's project/area/floor/inspector fields ride the
    /// project + the capture freeze (the location chains).
    public struct Inputs {
        public let project: ProjectRecord
        public let photos: [PhotoRecord]
        public let reportNumber: String
        /// The issues (open + resolved) for the types that
        /// carry them.
        public let issues: [IssueRecord]
        /// The remediation photo links (issue -> before/
        /// progress/after).
        public let issuePhotoLinks: [(issueID: String,
                                      photoID: String,
                                      role: String)]
        /// The measurement rows (each: label + value).
        public let measurements: [(label: String,
                                   value: String)]
        /// The confirmed OCR text rows.
        public let confirmedText: [(photoID: String,
                                     kind: String,
                                     text: String)]
        /// UO-01 L13: the branding rows (company_name /
        /// report_prefix / logo_digest) from the v11 KV - empty
        /// when unconfigured (the composer never fabricates a
        /// company).
        public let branding: [String: String]

        public init(project: ProjectRecord,
                    photos: [PhotoRecord],
                    reportNumber: String,
                    issues: [IssueRecord] = [],
                    issuePhotoLinks: [(issueID: String,
                                       photoID: String,
                                       role: String)] = [],
                    measurements: [(label: String,
                                     value: String)] = [],
                    confirmedText: [(photoID: String,
                                     kind: String,
                                     text: String)] = [],
                    branding: [String: String] = [:]) {
            self.project = project
            self.photos = photos
            self.reportNumber = reportNumber
            self.issues = issues
            self.issuePhotoLinks = issuePhotoLinks
            self.measurements = measurements
            self.confirmedText = confirmedText
            self.branding = branding
        }
    }

    static let typeTitles: [String: String] = [
        "site_photo": "Site Photo Report",
        "inspection": "Site Inspection Report",
        "daily": "Daily Site Report",
        "defect": "Defect Report",
        "before_after": "Before/After Report",
        "measurement": "Measurement Report",
        "acceptance": "Equipment Acceptance Report",
    ]

    /// Compose ONE report type's content from the real inputs.
    public static func compose(
            typeKey: String, inputs: Inputs) -> Composed {
        let project = inputs.project
        // D08: the project header rows every type carries.
        // L13: the branding rows ride the header when configured
        // (the company name above the project; the report number
        // gains the configured prefix) - unconfigured means the
        // exact legacy layout, never a fabricated company.
        let companyName = inputs.branding["company_name"]
        let reportPrefix = inputs.branding["report_prefix"]
        func projectRows() -> [(String, String)] {
            var rows: [(String, String)] = [
                ("Project", project.name),
                ("Site", project.siteAddress.isEmpty
                    ? "-" : project.siteAddress),
                ("Report No",
                 (reportPrefix?.isEmpty == false
                  ? reportPrefix! + "-" : "") + inputs.reportNumber),
                ("Date", ISO8601DateFormatter().string(
                    from: Date())),
            ]
            if let companyName, !companyName.isEmpty {
                rows.insert(("Prepared by", companyName),
                            at: 0)
            }
            return rows
        }
        func photoCountSection() -> Section {
            Section(heading: "Photo Log",
                    rows: [("Photos included",
                            "\(inputs.photos.count)")],
                    note: inputs.photos.isEmpty
                        ? "No photos captured in this project "
                          + "yet." : nil,
                    photoIDs: inputs.photos.map(\.photoID))
        }

        switch typeKey {
        case "inspection", "daily":
            // D02/D03: the site inspection / daily log - the
            // issues ledger is the core content; the daily
            // adds the day's photo log prominence
            let openCount = inputs.issues.filter {
                $0.status == .open }.count
            let resolvedCount = inputs.issues.filter {
                $0.status == .resolved }.count
            var sections = [Section(
                heading: typeKey == "daily"
                    ? "Daily Summary"
                    : "Inspection Summary",
                rows: projectRows() + [
                    ("Open issues", "\(openCount)"),
                    ("Resolved issues", "\(resolvedCount)"),
                ])]
            if !inputs.issues.isEmpty {
                sections.append(Section(
                    heading: "Issues",
                    rows: inputs.issues.map {
                        ("\($0.severity.capitalized): \($0.title)",
                         $0.status.rawValue
                             .replacingOccurrences(
                                 of: "_", with: " ")
                             .capitalized)
                    },
                    note: inputs.issues.contains {
                        $0.status == .closed }
                        ? "Closed items are recorded in the "
                          + "audit trail and not re-listed."
                        : nil))
            }
            sections.append(photoCountSection())
            return Composed(
                typeKey: typeKey,
                title: typeTitles[typeKey] ?? typeKey,
                projectNumber: project.projectID,
                sections: sections)

        case "defect", "before_after":
            // D04/D05: the defect / remediation comparison -
            // the issues WITH their photo links (the
            // before/after pairs from the real role data)
            var sections = [Section(
                heading: typeKey == "defect"
                    ? "Defect Register" : "Remediation Pairs",
                rows: projectRows())]
            let linkedIssues = inputs.issues.filter { issue in
                inputs.issuePhotoLinks.contains {
                    $0.issueID == issue.issueID } }
            if linkedIssues.isEmpty {
                sections.append(Section(
                    heading: "Linked Photos",
                    rows: [("Linked pairs", "0")],
                    note: "No remediation photo links recorded "
                        + "yet - link photos from the defect "
                        + "detail to build the pairs."))
                } else {
                    for issue in linkedIssues {
                        let links = inputs.issuePhotoLinks
                            .filter { $0.issueID == issue.issueID }
                        let before = links.first {
                            $0.role == "before" }?.photoID
                        let after = links.first {
                            $0.role == "after" }?.photoID
                        var rows: [(String, String)] = [
                            ("Severity",
                             issue.severity.capitalized),
                            ("State",
                             issue.status.rawValue
                                 .replacingOccurrences(
                                     of: "_", with: " ")
                                 .capitalized),
                        ]
                        // G11: the ownership rides the defect
                        // sections WHEN SET - an unassigned issue
                        // with no deadline renders neither row
                        // (never a fabricated owner/due)
                        if !issue.assignee.isEmpty {
                            rows.append(("Owner", issue.assignee))
                        }
                        if let due = issue.dueDate {
                            let df = DateFormatter()
                            df.dateFormat = "yyyy-MM-dd"
                            rows.append(("Due", df.string(from: due)))
                        }
                        if !issue.remediationNote.isEmpty {
                            rows.append(("Remediation note",
                                         issue.remediationNote))
                        }
                    sections.append(Section(
                        heading: "Defect: \(issue.title)",
                        rows: rows,
                        note: before != nil && after != nil
                            ? "Before and after photos linked."
                            : (before != nil
                               ? "Only a before photo linked."
                               : "No before photo linked - the "
                                 + "comparison needs both."),
                        photoIDs: links.compactMap {
                            $0.role == "before" ? $0.photoID
                                : nil }
                            + links.compactMap {
                                $0.role == "after" ? $0.photoID
                                    : nil }))
                }
            }
            // D15: the photo-count declaration rides EVERY type -
            // a defect report with zero photos must SAY zero, not
            // stay silent on the field
            sections.append(photoCountSection())
            return Composed(
                typeKey: typeKey,
                title: typeTitles[typeKey] ?? typeKey,
                projectNumber: project.projectID,
                sections: sections)

        case "measurement":
            // D06: the measurement report - the real
            // measurement rows (D10's persistence chain feeds
            // this; an empty set says so honestly)
            var sections = [Section(
                heading: "Measurements", rows: projectRows())]
            if inputs.measurements.isEmpty {
                sections.append(Section(
                    heading: "Records",
                    rows: [("Recorded measurements", "0")],
                    note: "No measurements recorded in this "
                        + "project yet."))
            } else {
                sections.append(Section(
                    heading: "Records",
                    rows: inputs.measurements.map {
                        ($0.label, $0.value) }))
            }
            sections.append(photoCountSection())
            return Composed(
                typeKey: typeKey,
                title: typeTitles[typeKey] ?? typeKey,
                projectNumber: project.projectID,
                sections: sections)

        case "acceptance":
            // D07: the equipment acceptance - the confirmed
            // OCR text IS the equipment identity (the
            // human-confirmed store's rows; unconfirmed
            // guesses never appear - the E queue's red line)
            var sections = [Section(
                heading: "Equipment Acceptance",
                rows: projectRows())]
            if inputs.confirmedText.isEmpty {
                sections.append(Section(
                    heading: "Equipment Identity",
                    rows: [("Confirmed entries", "0")],
                    note: "No confirmed equipment text in this "
                        + "project yet - confirm recognized "
                        + "text from the photo detail."))
            } else {
                sections.append(Section(
                    heading: "Equipment Identity",
                    rows: inputs.confirmedText.map {
                        ($0.kind.replacingOccurrences(
                             of: "_", with: " ").capitalized,
                         $0.text) }))
            }
            sections.append(photoCountSection())
            return Composed(
                typeKey: typeKey,
                title: typeTitles[typeKey] ?? typeKey,
                projectNumber: project.projectID,
                sections: sections)

        default:
            // site_photo (D01's inherited default): the photo
            // log report - the photos themselves are the
            // content
            return Composed(
                typeKey: "site_photo",
                title: typeTitles["site_photo"]!,
                projectNumber: project.projectID,
                sections: [Section(heading: "Site Photos",
                                   rows: projectRows()),
                           photoCountSection()])
        }
    }
}
