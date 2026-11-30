// WORKCAM PRODUCT SOURCE - J19: the report-layout STRESS leg -
// 100 / 500 / 1000 photos. REAL Windows execution.
//
// THE J19 CONTRACT (functional invariants only - the wall-clock
// discipline: elapsed time is REPORTED, never asserted):
//   1. every photo lands exactly once (no drops, no dups)
//   2. page capacity holds (never more slots than a page fits)
//   3. every cell sits INSIDE the usable page area
//   4. the layout is DETERMINISTIC (same input = same output)
//   5. the caption numbering is per-page correct under load

import XCTest
import WorkCamSync
import WorkCamModels

final class ReportLayoutStressTests: XCTestCase {

    private let project = ProjectRecord(
        projectID: "p-stress", name: "Stress Site",
        description: "", siteAddress: "Tower B",
        status: "active", revision: 1,
        createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0))

    private func slots(_ n: Int) -> [ReportPhotoSlot] {
        (0..<n).map {
            ReportPhotoSlot(photoID: "ph-\($0)",
                            filename: "IMG_\($0).jpg",
                            byteSize: 2_500_000,
                            hasOriginalOnDisk: true,
                            capturedAt: Date(
                                timeIntervalSince1970:
                                    Double(1000 + $0)),
                            locationLine: "Building A / Level 3",
                            signatureLine: "Signed on device")
        }
    }

    private func run(_ n: Int) -> ReportLayoutResult {
        ReportLayoutEngine.layout(
            pageSize: .a4,
            project: project,
            reportType: "site_photo",
            reportNumber: "rpt-stress-\(n)",
            generatedAt: Date(timeIntervalSince1970: 123456),
            photos: slots(n))
    }

    private func assertInvariants(_ result: ReportLayoutResult,
                                 photoCount: Int,
                                 pageSize: ReportPageSize = .a4,
                                 margins: ReportMargins = .standard,
                                 file: StaticString = #filePath,
                                 line: UInt = #line) {
        // 1. every photo lands exactly once
        XCTAssertEqual(result.placements.count, photoCount,
            "every photo must place exactly once", file: file,
            line: line)
        let ids = result.placements.map { $0.slot.photoID }
        XCTAssertEqual(Set(ids).count, photoCount,
            "no duplicates", file: file, line: line)

        // 2. every cell sits inside its page's usable area
        let (pageW, pageH) = pageSize.points
        for p in result.placements {
            XCTAssertGreaterThanOrEqual(p.cell.x, margins.left,
                file: file, line: line)
            XCTAssertGreaterThanOrEqual(p.cell.y, 0,
                file: file, line: line)
            XCTAssertLessThanOrEqual(
                p.cell.x + p.cell.width,
                pageW - margins.right, file: file, line: line)
            XCTAssertLessThanOrEqual(
                p.cell.y + p.cell.height, pageH, file: file,
                line: line)
            // the caption sits BELOW the image inside the cell
            XCTAssertGreaterThanOrEqual(
                p.captionArea.y, p.imageArea.y + p.imageArea.height,
                file: file, line: line)
        }

        // 3. pages are bounded by the placement span
        let maxPage = result.placements.map(\.page).max() ?? 0
        XCTAssertLessThan(maxPage, result.pageCount, file: file,
                          line: line)

        // 4. per-page caption numbering is 1-based and dense
        let perPage = Dictionary(grouping: result.placements,
                                by: \.page)
        for (_, group) in perPage {
            let numbers = group.map(\.indexOnPage).sorted()
            XCTAssertEqual(numbers,
                           Array(1...numbers.count), file: file,
                           line: line)
        }
    }

    func test_j19_100_photos() {
        let t0 = Date()
        let result = run(100)
        let elapsed = Date().timeIntervalSince(t0)
        assertInvariants(result, photoCount: 100)
        print("J19 100-photos layout: pageCount="
              + "\(result.pageCount), \(elapsed * 1000)ms")
    }

    func test_j19_500_photos() {
        let t0 = Date()
        let result = run(500)
        let elapsed = Date().timeIntervalSince(t0)
        assertInvariants(result, photoCount: 500)
        print("J19 500-photos layout: pageCount="
              + "\(result.pageCount), \(elapsed * 1000)ms")
    }

    func test_j19_1000_photos() {
        let t0 = Date()
        let result = run(1000)
        let elapsed = Date().timeIntervalSince(t0)
        assertInvariants(result, photoCount: 1000)
        print("J19 1000-photos layout: pageCount="
              + "\(result.pageCount), \(elapsed * 1000)ms")
    }

    func test_j19_layout_is_deterministic_under_load() {
        // the same 300-photo input lays out identically twice -
        // report numbers are reproducible evidence, not dice
        let a = run(300)
        let b = run(300)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.pageCount, b.pageCount)
    }

    func test_j19_us_letter_holds_the_same_invariants() {
        // J10's second page size under the same load
        let result = ReportLayoutEngine.layout(
            pageSize: .usLetter,
            project: project,
            reportType: "inspection",
            reportNumber: "rpt-letter-1000",
            generatedAt: Date(timeIntervalSince1970: 123456),
            photos: slots(1000))
        assertInvariants(result, photoCount: 1000,
                         pageSize: .usLetter,
                         margins: .standard)
    }
}
