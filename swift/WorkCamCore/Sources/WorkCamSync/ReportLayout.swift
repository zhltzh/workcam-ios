// DAY-MARATHON-01 B01..B12 (was NIGHT-FINAL-02 C03): the report
// LAYOUT ENGINE - pure Foundation math, migrated from the app's
// OfflineReportRenderer so the Windows toolchain REALLY executes
// and tests it (the same route as ZipWriter/LocalSQL).
//
// THE CONTRACT (the sheet's honesty rules built in):
//   - layout math is data-IN, rects-OUT: it never touches
//     images, PDF or UIKit - the Apple layer consumes the rects
//   - photos WITHOUT on-disk bytes get placeholder cells:
//     "missing photo" is RENDERED, never fabricated (B11)
//   - evidence/trust display is per-claim (B10): capture time +
//     location state + signature state as SEPARATE strings - no
//     unified trust score exists
//   - pagination is deterministic (B08): same inputs -> the same
//     page assignment, so layout snapshots are golden vectors
//   - memory cost is O(photoCount) FRAMES (B12): the engine
//     never decodes an image - that is the renderer's job

import Foundation

// MARK: - geometry (B02/B03)

public enum ReportPageSize: String, Sendable, Equatable,
                             CaseIterable {
    case a4
    case usLetter = "us_letter"

    /// Full page size in POINTS (the PDF coordinate unit).
    public var points: (width: Double, height: Double) {
        switch self {
        case .a4: return (595.2, 841.8)
        case .usLetter: return (612.0, 792.0)
        }
    }
}

public struct ReportMargins: Sendable, Equatable {
    public let left: Double
    public let right: Double
    public let top: Double
    public let bottom: Double
    public let gutter: Double     // between grid columns

    public init(left: Double = 48, right: Double = 48,
                top: Double = 48, bottom: Double = 48,
                gutter: Double = 12) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
        self.gutter = gutter
    }

    public static let standard = ReportMargins()
}

// MARK: - the layout input (data-only; no image bytes)

public struct ReportPhotoSlot: Sendable, Equatable {
    public let photoID: String
    public let filename: String
    public let byteSize: Int
    public let hasOriginalOnDisk: Bool      // F2 fact
    public let capturedAt: Date?
    /// The per-claim trust display strings, pre-formatted by
    /// the caller from the evidence meta - the layout only
    /// places them; it never merges claims (B10).
    public let locationLine: String?        // nil = no location
    public let signatureLine: String?       // nil = unsigned

    public init(photoID: String, filename: String,
                byteSize: Int,
                hasOriginalOnDisk: Bool,
                capturedAt: Date?,
                locationLine: String?,
                signatureLine: String?) {        self.photoID = photoID
        self.filename = filename
        self.byteSize = byteSize
        self.hasOriginalOnDisk = hasOriginalOnDisk
        self.capturedAt = capturedAt
        self.locationLine = locationLine
        self.signatureLine = signatureLine
    }

    /// The honest placeholder contract (B11): missing bytes are
    /// an explicit render state, never a fabricated thumbnail.
    public var isMissing: Bool { !hasOriginalOnDisk }
}

// MARK: - the layout output

/// A positioned cell on a page. All coordinates are in points,
/// origin top-left (the renderer flips to PDF space).
public struct ReportCellRect: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double,
                height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct ReportPhotoPlacement: Sendable, Equatable {
    public let slot: ReportPhotoSlot
    public let page: Int              // 0-based
    public let cell: ReportCellRect
    public let imageArea: ReportCellRect    // inside the cell
    public let captionArea: ReportCellRect  // below the image
    public let indexOnPage: Int       // 1-based caption number

    public init(slot: ReportPhotoSlot, page: Int,
                cell: ReportCellRect, imageArea: ReportCellRect,
                captionArea: ReportCellRect, indexOnPage: Int) {
        self.slot = slot
        self.page = page
        self.cell = cell
        self.imageArea = imageArea
        self.captionArea = captionArea
        self.indexOnPage = indexOnPage
    }
}

public struct ReportTitleBlock: Sendable {
    public let page: Int               // always 0
    public let reportTitleRect: ReportCellRect
    public let metaLines: [(text: String,
                            rect: ReportCellRect)]

    public init(page: Int,
                reportTitleRect: ReportCellRect,
                metaLines: [(text: String,
                             rect: ReportCellRect)]) {
        self.page = page
        self.reportTitleRect = reportTitleRect
        self.metaLines = metaLines
    }
}

public struct ReportLayoutResult: Sendable, Equatable {
    public let pageSize: (width: Double, height: Double)
    public let pageCount: Int
    public let titleBlock: ReportTitleBlock
    public let placements: [ReportPhotoPlacement]
    public let footerRects: [ReportCellRect]    // one per page

    public init(pageSize: (width: Double, height: Double),
                pageCount: Int, titleBlock: ReportTitleBlock,
                placements: [ReportPhotoPlacement],
                footerRects: [ReportCellRect]) {
        self.pageSize = pageSize
        self.pageCount = pageCount
        self.titleBlock = titleBlock
        self.placements = placements
        self.footerRects = footerRects
    }

    public static func == (l: ReportLayoutResult,
                           r: ReportLayoutResult) -> Bool {
        l.pageSize == r.pageSize && l.pageCount == r.pageCount
            && l.titleBlock.page == r.titleBlock.page
            && l.titleBlock.reportTitleRect
                == r.titleBlock.reportTitleRect
            && l.titleBlock.metaLines.count
                == r.titleBlock.metaLines.count
            && zip(l.titleBlock.metaLines,
                   r.titleBlock.metaLines).allSatisfy {
                $0.text == $1.text && $0.rect == $1.rect }
            && l.placements == r.placements
            && l.footerRects == r.footerRects
    }
}

// MARK: - the engine

public enum ReportLayoutEngine {

    // the tuned constants (the sheet's B05/B06 knobs)
    public static let gridColumns = 2
    public static let cellImageHeight: Double = 150
    public static let captionHeight: Double = 30
    public static let cellHeight = cellImageHeight + captionHeight
    public static let titleBlockHeight: Double = 132
    public static let footerHeight: Double = 24
    public static let metaLineHeight: Double = 16
    public static let titleFontSize: Double = 22

    /// Full deterministic layout: every photo lands on exactly
    /// one page-cell; pages fill top-to-bottom, columns fill
    /// left-to-right; missing-bytes photos get the SAME cell
    /// geometry (the renderer draws the honest placeholder).
    public static func layout(
        pageSize: ReportPageSize,
        margins: ReportMargins = .standard,
        project: ProjectRecord,
        reportType: String,
        reportNumber: String,
        generatedAt: Date,
        photos: [ReportPhotoSlot]
    ) -> ReportLayoutResult {
        let (pageW, pageH) = pageSize.points
        let usableW = pageW - margins.left - margins.right

        // --- the title block (page 0, fixed height B04)
        let titleRect = ReportCellRect(
            x: margins.left, y: margins.top,
            width: usableW, height: titleFontSize + 8)
        let siteLine = project.siteAddress.isEmpty
            ? "-" : project.siteAddress
        let metaLines: [(String, ReportCellRect)] = [
            "Project: \(project.name)",
            "Site: \(siteLine)",
            "Report No: \(reportNumber)",
            "Type: \(reportType)",
            "Date: \(isoDay(generatedAt))",
            "Photos: \(photos.count)",
        ].enumerated().map { i, text in
            (text, ReportCellRect(
                x: margins.left,
                y: margins.top + titleFontSize + 12
                    + Double(i) * metaLineHeight,
                width: usableW, height: metaLineHeight))
        }

        // --- the photo grid (B05): first page starts below the
        // title block; later pages start at the top margin
        let firstPageTop = margins.top + titleBlockHeight
        var placements: [ReportPhotoPlacement] = []
        var footers: [ReportCellRect] = []

        let cellW = floor((usableW
            - margins.gutter * Double(gridColumns - 1))
            / Double(gridColumns))

        var page = 0
        var cursorY = firstPageTop
        var column = 0
        var indexOnPage = 0
        let contentBottom = pageH - margins.bottom - footerHeight

        func footRect(_ p: Int) -> ReportCellRect {
            ReportCellRect(
                x: pageW - margins.right - 60,
                y: pageH - margins.bottom,
                width: 60, height: footerHeight)
        }

        for slot in photos {
            // page/column advance (B08: deterministic flow)
            if cursorY + cellHeight > contentBottom {
                footers.append(footRect(page))
                page += 1
                cursorY = margins.top
                column = 0
                indexOnPage = 0
            } else if column >= gridColumns {
                column = 0
                cursorY += cellHeight + 10
            }
            if cursorY + cellHeight > contentBottom {
                footers.append(footRect(page))
                page += 1
                cursorY = margins.top
                column = 0
                indexOnPage = 0
            }

            indexOnPage += 1
            let cellX = margins.left
                + Double(column) * (cellW + margins.gutter)
            let cell = ReportCellRect(
                x: cellX, y: cursorY,
                width: cellW, height: cellHeight)
            let image = ReportCellRect(
                x: cell.x, y: cell.y,
                width: cell.width, height: cellImageHeight)
            let caption = ReportCellRect(
                x: cell.x, y: cell.y + cellImageHeight + 2,
                width: cell.width, height: captionHeight)
            placements.append(ReportPhotoPlacement(
                slot: slot, page: page, cell: cell,
                imageArea: image, captionArea: caption,
                indexOnPage: indexOnPage))
            column += 1
        }

        // the final page's footer (+ any empty page never exists:
        // an empty photo list is REFUSED upstream, so page 0
        // always has content)
        if photos.isEmpty {
            footers.append(footRect(0))
        } else {
            footers.append(footRect(page))
        }

        // --- aspect-fit math for the renderer (B06): each
        // placement's image rect + the slot's KNOWN aspect (the
        // renderer supplies the pixel size; the fit is here so
        // the rule is testable cross-platform)
        return ReportLayoutResult(
            pageSize: (pageW, pageH),
            pageCount: footers.count,
            titleBlock: ReportTitleBlock(
                page: 0, reportTitleRect: titleRect,
                metaLines: metaLines.map {
                    (text: $0.0, rect: $0.1)
                }),
            placements: placements,
            footerRects: footers)
    }

    /// The aspect-FIT rule (B06): the image centers inside its
    /// area with NO distortion and NO cropping - a faithful
    /// record photo is never stretched to fill a cell.
    public static func aspectFitRect(
        imageSize: (width: Double, height: Double),
        in area: ReportCellRect) -> ReportCellRect {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return area
        }
        let scale = min(area.width / imageSize.width,
                        area.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return ReportCellRect(
            x: area.x + (area.width - w) / 2,
            y: area.y + (area.height - h) / 2,
            width: w, height: h)
    }

    /// Long-text height estimate (B07): caption lines wrap; the
    /// estimate is ceil(charWidthFit) * lineHeight so the caller
    /// can REFUSE over-long captions rather than clip silently.
    public static func wrappedLineCount(
        text: String, fontPoints: Double = 9,
        areaWidth: Double) -> Int {
        guard areaWidth > 0, !text.isEmpty else { return 0 }
        // ~0.5 * fontSize is the average glyph advance for
        // system fonts (a layout estimate, stated as such)
        let avgAdvance = fontPoints * 0.5
        let perLine = max(1, Int(areaWidth / avgAdvance))
        let chars = text.count
        return max(1, (chars + perLine - 1) / perLine)
    }

    /// The per-claim caption (B10): each claim is its OWN line -
    /// time, location, signature are never merged into a score.
    public static func captionLines(
        for slot: ReportPhotoSlot,
        formatter: (Date) -> String = { isoDay($0) }
    ) -> [String] {
        var lines: [String] = []
        lines.append(slot.filename)
        if let t = slot.capturedAt {
            lines.append("Captured: \(formatter(t)) "
                + "(device time - not verified)")
        } else {
            lines.append("Captured: unknown")
        }
        if let loc = slot.locationLine {
            lines.append("Location: \(loc)")
        } else {
            lines.append("Location: none recorded")
        }
        if let sig = slot.signatureLine {
            lines.append("Signature: \(sig)")
        } else {
            lines.append("Signature: not signed")
        }
        return lines
    }

    public static func isoDay(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f.string(from: d)
    }
}
