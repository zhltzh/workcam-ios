// WORKCAM PRODUCT SOURCE - D02/D03/D11..D13: the FULLY OFFLINE
// PDF report renderer. Windows-owned product file.
//
// THE FIX (overnight-01 blocker #4): reports generate LOCALLY
// with zero network - UIGraphicsPDFRenderer (the native iOS PDF
// engine) composes the document; photos render from the local
// digest store; the file lands in the app container with a
// returned URL the preview/share sheet consumes.
//
// XCODE_PENDING: UIGraphicsPDFRenderer is UIKit - compiles on
// Apple platforms. The layout model (margins, pagination,
// section tree, page numbers, the photo grid) is product source.

import UIKit
import PDFKit
import WorkCamModels

enum OfflineReportError: Error, Equatable {
    case noPhotosSelected
    case renderFailed(reason: String)
    case writeFailed
}

/// The offline report document. One instance = one PDF.
final class OfflineReportRenderer {

    // page geometry (D11: A4 / US Letter at 72dpi)
    static let a4 = CGRect(x: 0, y: 0, width: 595.2,
                           height: 841.8)
    static let letter = CGRect(x: 0, y: 0, width: 612,
                              height: 792)

    private let pageSize: CGRect
    private let margin: CGFloat = 48

    // the running page state (D13: page numbers)
    private var pageNumber = 0
    private var renderer: UIGraphicsPDFRenderer!

    init(pageKind: String) {
        let rect = pageKind.lowercased() == "letter"
            ? Self.letter : Self.a4
        self.pageSize = rect
    }

    // MARK: - the entry point (D02)

    /// Render one report fully offline. Returns the file URL.
    func render(project: ProjectRecord,
                photos: [PhotoRecord],
                reportType: String,
                reportNumber: String) throws -> URL {
        guard !photos.isEmpty else {
            throw OfflineReportError.noPhotosSelected
        }
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String:
                "\(reportType) - \(project.name)",
            kCGPDFContextCreator as String: "WorkCam",
        ]
        renderer = UIGraphicsPDFRenderer(
            bounds: pageSize, format: format)

        let data = renderer.pdfData { ctx in
            // PAGE 1: the title block (D14: numbering + dates)
            ctx.beginPage()
            pageNumber = 1
            drawTitleBlock(project: project,
                           reportType: reportType,
                           reportNumber: reportNumber)

            // the photo sections (D12: scaling + cropping + the
            // E02 coordinate contract for annotations)
            drawPhotos(photos: photos, in: ctx)

            // the footer on every page (D13: page numbers)
            drawFooter()
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "WorkCam-\(reportType)-\(reportNumber).pdf")
        do {
            try data.write(to: url)
            return url
        } catch {
            throw OfflineReportError.writeFailed
        }
    }

    // MARK: - the title block

    private func drawTitleBlock(project: ProjectRecord,
                                reportType: String,
                                reportNumber: String) {
        let titleFont = UIFont.systemFont(
            ofSize: 22, weight: .bold)
        let subFont = UIFont.systemFont(ofSize: 11)
        let ink = UIColor.black

        ("\(reportType.replacingOccurrences(of: "_", with: " "))"
            + " Report" as NSString).draw(
            at: CGPoint(x: margin, y: margin),
            withAttributes: [.font: titleFont, .color: ink])

        // single-line interpolations only (Swift string
        // literals can never span lines inside \(...))
        let dateText = Date().formatted(
            .dateTime.month().day().year())
        let lines: [String] = [
            "Project: \(project.name)",
            "Site: \(project.siteAddress)",
            "Report No: \(reportNumber)",
            "Date: \(dateText)",
            "Photos: included below",
        ]
        var y: CGFloat = margin + 34
        for line in lines {
            (line as NSString).draw(
                at: CGPoint(x: margin, y: y),
                withAttributes: [.font: subFont, .color: ink])
            y += 16
        }
    }

    // MARK: - the photo grid (D12: aspect-fill + crop)

    private func drawPhotos(photos: [PhotoRecord],
                            in ctx: UIGraphicsPDFRendererContext) {
        // 2 columns; each cell aspect-fit within its frame
        let usable = pageSize.width - margin * 2
        let cellW = (usable - 12) / 2
        let cellH: CGFloat = 150
        var x = margin
        var y: CGFloat = margin + 130

        for (index, photo) in photos.enumerated() {
            // new page when the current one runs out (D13:
            // cross-page flow)
            if y + cellH > pageSize.height - margin - 24 {
                drawFooter()
                ctx.beginPage()
                pageNumber += 1
                y = margin
            }
            let frame = CGRect(x: x, y: y,
                               width: cellW, height: cellH)
            drawPhotoCell(photo: photo, frame: frame,
                          index: index + 1)
            x += cellW + 12
            if x + cellW > pageSize.width - margin {
                x = margin
                y += cellH + 34
            }
        }
    }

    private func drawPhotoCell(photo: PhotoRecord,
                               frame: CGRect, index: Int) {
        let captionFont = UIFont.systemFont(ofSize: 9)
        // the image area + the caption strip
        let imageFrame = CGRect(
            x: frame.minX, y: frame.minY,
            width: frame.width,
            height: frame.height - 18)
        if let digest = photo.originalSHA256,
           let image = PhotoThumbView.image(digest: digest) {
            // aspect-fit inside the cell (D12: no distortion)
            let fit = aspectFitRect(
                imageSize: image.size, in: imageFrame)
            image.draw(in: fit)
        } else {
            // honest placeholder when bytes are missing - never a
            // fabricated photo
            UIColor.systemGray5.setFill()
            UIBezierPath(roundedRect: imageFrame,
                         cornerRadius: 6).fill()
            ("Photo not on device" as NSString).draw(
                at: CGPoint(x: imageFrame.minX + 8,
                            y: imageFrame.minY + 8),
                withAttributes: [
                    .font: captionFont,
                    .color: UIColor.darkGray])
        }
        let caption = "\(index). \(photo.originalFilename)"
        (caption as NSString).draw(
            at: CGPoint(x: frame.minX,
                        y: imageFrame.maxY + 2),
            withAttributes: [.font: captionFont,
                             .color: UIColor.black])
    }

    private func aspectFitRect(imageSize: CGSize,
                               in rect: CGRect) -> CGRect {
        let scale = min(rect.width / imageSize.width,
                        rect.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: rect.midX - w / 2,
                      y: rect.midY - h / 2,
                      width: w, height: h)
    }

    // MARK: - the footer (D13: page numbers)

    private func drawFooter() {
        let font = UIFont.systemFont(ofSize: 9)
        ("Page \(pageNumber)" as NSString).draw(
            at: CGPoint(x: pageSize.width - margin - 40,
                        y: pageSize.height - 20),
            withAttributes: [.font: font, .color: UIColor.black])
    }
}
