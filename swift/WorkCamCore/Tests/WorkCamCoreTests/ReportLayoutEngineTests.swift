// DAY-MARATHON-01 B01..B12 tests: the report layout engine -
// REAL Windows Swift 6.4.3 execution (the layout math migrated
// out of the app exactly so these tests can run here).

import XCTest
import WorkCamSync
import WorkCamModels

final class ReportLayoutEngineTests: XCTestCase {

    private func project() -> ProjectRecord {
        ProjectRecord(
            projectID: "p1", name: "Tower A",
            description: "", siteAddress: "Site 1",
            status: "active", revision: 1,
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0))
    }

    private func slot(_ id: String,
                      onDisk: Bool = true,
                      captured: Date? = Date(timeIntervalSince1970: 1_700_000_000),
                      location: String? = "40.41, -3.70 (GNSS)",
                      signature: String? = "signed (V1.1)"
    ) -> ReportPhotoSlot {
        ReportPhotoSlot(
            photoID: id, filename: "photo-\(id).jpg",
            byteSize: 1024, hasOriginalOnDisk: onDisk,
            capturedAt: captured,
            locationLine: location, signatureLine: signature)
    }

    // MARK: B02/B03 geometry

    func test_page_sizes_are_the_pdf_point_standards() {
        XCTAssertEqual(ReportPageSize.a4.points.width, 595.2)
        XCTAssertEqual(ReportPageSize.a4.points.height, 841.8)
        XCTAssertEqual(ReportPageSize.usLetter.points.width, 612)
        XCTAssertEqual(ReportPageSize.usLetter.points.height, 792)
    }

    // MARK: B04 title block

    func test_title_block_carries_all_project_metadata() {
        let r = ReportLayoutEngine.layout(
            pageSize: .a4, project: project(),
            reportType: "inspection", reportNumber: "R-001",
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            photos: [slot("1")])
        let texts = r.titleBlock.metaLines.map(\.text)
        XCTAssertEqual(texts.count, 6)
        XCTAssertTrue(texts[0].contains("Tower A"))
        XCTAssertTrue(texts[1].contains("Site 1"))
        XCTAssertTrue(texts[2].contains("R-001"))
        XCTAssertTrue(texts[5].contains("1"))
        // the title rect sits at the top margin, full usable width
        XCTAssertEqual(r.titleBlock.reportTitleRect.y, 48)
        XCTAssertEqual(r.titleBlock.reportTitleRect.width,
                       595.2 - 96, accuracy: 0.01)
    }

    // MARK: B05/B08 grid + pagination

    func test_two_columns_fill_left_to_right() {
        let r = ReportLayoutEngine.layout(
            pageSize: .a4, project: project(),
            reportType: "t", reportNumber: "R",
            generatedAt: Date(timeIntervalSince1970: 0),
            photos: [slot("1"), slot("2"), slot("3")])
        let p0 = r.placements.filter { $0.page == 0 }
        XCTAssertEqual(p0.count, 3)
        // same row: first two columns share y; different x
        XCTAssertEqual(p0[0].cell.y, p0[1].cell.y)
        XCTAssertGreaterThan(p0[1].cell.x, p0[0].cell.x)
        // the third wraps to the next row (same column 0)
        XCTAssertEqual(p0[2].cell.x, p0[0].cell.x)
        XCTAssertGreaterThan(p0[2].cell.y, p0[0].cell.y)
        // caption numbers are per-page 1-based
        XCTAssertEqual(p0.map(\.indexOnPage), [1, 2, 3])
    }

    func test_pagination_splits_when_the_page_is_full() {
        // A4 fits floor((841.8-48-132-48-24)/182) = ~2 rows/page
        // after the title page start; 12 photos must span pages
        let photos = (1...12).map { slot("\($0)") }
        let r = ReportLayoutEngine.layout(
            pageSize: .a4, project: project(),
            reportType: "t", reportNumber: "R",
            generatedAt: Date(timeIntervalSince1970: 0),
            photos: photos)
        XCTAssertGreaterThanOrEqual(r.pageCount, 2)
        XCTAssertEqual(r.placements.count, 12)
        XCTAssertEqual(r.footerRects.count, r.pageCount)
        // every page's footer sits at the same bottom position
        for f in r.footerRects {
            XCTAssertEqual(f.y, 841.8 - 48, accuracy: 0.01)
        }
    }

    func test_layout_is_deterministic() {
        let photos = (1...9).map { slot("\($0)") }
        let a = ReportLayoutEngine.layout(
            pageSize: .usLetter, project: project(),
            reportType: "t", reportNumber: "R",
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            photos: photos)
        let b = ReportLayoutEngine.layout(
            pageSize: .usLetter, project: project(),
            reportType: "t", reportNumber: "R",
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            photos: photos)
        XCTAssertEqual(a, b)
    }

    // MARK: B11 the honest placeholder

    func test_missing_photo_keeps_its_cell_and_is_marked() {
        let r = ReportLayoutEngine.layout(
            pageSize: .a4, project: project(),
            reportType: "t", reportNumber: "R",
            generatedAt: Date(timeIntervalSince1970: 0),
            photos: [slot("missing", onDisk: false),
                     slot("present")])
        // the missing photo occupies the SAME grid cell geometry
        let m = r.placements.first { $0.slot.photoID == "missing" }
        XCTAssertNotNil(m)
        XCTAssertTrue(m!.slot.isMissing)
        XCTAssertEqual(m!.cell.width,
                       r.placements[1].cell.width)
        XCTAssertEqual(m!.cell.height,
                       r.placements[1].cell.height)
    }

    // MARK: B06 aspect fit

    func test_aspect_fit_never_distorts() {
        let area = ReportCellRect(x: 0, y: 0, width: 200,
                                  height: 100)
        // landscape image fits width-wise
        let fit = ReportLayoutEngine.aspectFitRect(
            imageSize: (400, 100), in: area)
        XCTAssertEqual(fit.width, 200, accuracy: 0.01)
        XCTAssertEqual(fit.height, 50, accuracy: 0.01)
        XCTAssertEqual(fit.y, 25, accuracy: 0.01)  // centered
        // portrait image fits height-wise
        let fit2 = ReportLayoutEngine.aspectFitRect(
            imageSize: (100, 400), in: area)
        XCTAssertEqual(fit2.height, 100, accuracy: 0.01)
        XCTAssertEqual(fit2.width, 25, accuracy: 0.01)
        XCTAssertEqual(fit2.x, 87.5, accuracy: 0.01)
        // degenerate size: the area itself (never a zero rect)
        let fit3 = ReportLayoutEngine.aspectFitRect(
            imageSize: (0, 0), in: area)
        XCTAssertEqual(fit3, area)
    }

    // MARK: B07 long text

    func test_wrapped_line_count_grows_with_length() {
        let n1 = ReportLayoutEngine.wrappedLineCount(
            text: "short", areaWidth: 100)
        let n2 = ReportLayoutEngine.wrappedLineCount(
            text: String(repeating: "x", count: 200),
            areaWidth: 100)
        XCTAssertGreaterThanOrEqual(n1, 1)
        XCTAssertGreaterThan(n2, n1)
        // empty text: zero lines (the caller omits the row)
        XCTAssertEqual(ReportLayoutEngine.wrappedLineCount(
            text: "", areaWidth: 100), 0)
    }

    // MARK: B10 per-claim captions

    func test_captions_keep_claims_separate_with_honest_words() {
        let lines = ReportLayoutEngine.captionLines(
            for: slot("1", captured: nil, location: nil,
                      signature: nil))
        XCTAssertEqual(lines[1], "Captured: unknown")
        XCTAssertEqual(lines[2], "Location: none recorded")
        XCTAssertEqual(lines[3], "Signature: not signed")

        let signed = ReportLayoutEngine.captionLines(
            for: slot("2"))
        XCTAssertTrue(signed[1].contains("device time - not verified"))
        XCTAssertTrue(signed[3].contains("signed"))
        // 4 claims = 4 separate lines - never a merged score
        XCTAssertEqual(signed.count, 4)
    }

    // MARK: B12 memory cost

    func test_cost_is_frames_not_pixels() {
        // 1000 photos: the result holds 1000 rect-frames (~O(photos)
        // metadata); the engine never sees image bytes - there is
        // no decode API on it at all (pinned by compilation)
        let photos = (1...1000).map { slot("\($0)") }
        let r = ReportLayoutEngine.layout(
            pageSize: .a4, project: project(),
            reportType: "t", reportNumber: "R",
            generatedAt: Date(timeIntervalSince1970: 0),
            photos: photos)
        XCTAssertEqual(r.placements.count, 1000)
        XCTAssertGreaterThan(r.pageCount, 100)
        XCTAssertEqual(r.footerRects.count, r.pageCount)
    }
}
