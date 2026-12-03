// WORKCAM PRODUCT SOURCE - UO-01 G08 (the C13 residue): the
// annotation derivative-image renderer. THE PIXEL MATH lives in
// WorkCamGeometry.AnnotationRenderPlan (Windows-verified 7/7);
// this file is the UIKit composite that executes the plan over a
// COPY of the original and writes the derivative file.
//
// THE RED LINES (G15's residue, enforced here by construction):
//   - reads the original from Originals/<shard>/<digest>.jpg,
//     writes ONLY to Derivatives/<shard>/<digest>-annot-<rev>.jpg
//   - the original bytes, their digest, and the photo row are
//     never parameters of a write
//   - the derivative is JPEG (quality 0.92); a failed render
//     throws - no partial file is ever reported as success
//
// XCODE_PENDING: the UIGraphicsImageRenderer/CGContext run is
// Apple-only; the plan it consumes is DESKTOP_VERIFIED.

import UIKit
import WorkCamGeometry

enum DerivativeImageError: Error, Equatable {
    case originalMissing(digest: String)
    case planEmpty
    case renderFailed(reason: String)
    case writeFailed(reason: String)
}

final class DerivativeImageRenderer {

    /// Render the annotated derivative for one photo.
    /// - Parameters:
    ///   - originalDigest: the photo's SHA-256 (the ORIGINAL's
    ///     address - read-only here).
    ///   - annotations: the v8/v9 rows (kind/points/color/width/
    ///     text/marker/fontSize).
    ///   - sessionRevision: stamped into the filename so repeated
    ///     saves never collide with older derivatives.
    /// - Returns: the derivative file's URL.
    static func renderAnnotated(
            originalDigest: String,
            annotations: [(kind: String,
                           points: [(u: Double, v: Double)],
                           colorHex: String, strokeWidth: Double,
                           textContent: String?,
                           markerNumber: Int?, fontSize: Double)],
            sessionRevision: Int) throws -> URL {
        guard !annotations.isEmpty else {
            throw DerivativeImageError.planEmpty
        }
        let fm = FileManager.default
        guard let docs = try? fm.url(
                for: .documentDirectory, in: .userDomainMask,
                appropriateFor: nil, create: false) else {
            throw DerivativeImageError.renderFailed(
                reason: "no document directory")
        }
        let shard = String(originalDigest.prefix(2))
        let originalURL = docs.appendingPathComponent("Originals")
            .appendingPathComponent(shard)
            .appendingPathComponent("\(originalDigest).jpg")
        guard let original = UIImage(contentsOfFile:
                originalURL.path) else {
            throw DerivativeImageError.originalMissing(
                digest: originalDigest)
        }
        let sizePx = (Double(original.size.width
                             * original.scale),
                      Double(original.size.height
                             * original.scale))
        let plan = AnnotationRenderPlan.plan(
            annotations: annotations,
            canvasSize: (widthPx: sizePx.0,
                          heightPx: sizePx.1))
        guard !plan.isEmpty else {
            throw DerivativeImageError.planEmpty
        }

        // the composite: the original + the plan, at the
        // original's own resolution
        let format = UIGraphicsImageRendererFormat()
        format.scale = original.scale
        let renderer = UIGraphicsImageRenderer(
            size: original.size, format: format)
        let composite = renderer.image { ctx in
            original.draw(at: .zero)
            draw(plan, into: ctx.cgContext,
                 scale: original.scale)
        }
        guard let data = composite.jpegData(
                compressionQuality: 0.92) else {
            throw DerivativeImageError.renderFailed(
                reason: "JPEG encode failed")
        }
        let derivDir = docs.appendingPathComponent("Derivatives")
            .appendingPathComponent(shard)
        try? fm.createDirectory(
            at: derivDir, withIntermediateDirectories: true)
        let outURL = derivDir.appendingPathComponent(
            "\(originalDigest)-annot-\(sessionRevision).jpg")
        do {
            try data.write(to: outURL)
        } catch {
            throw DerivativeImageError.writeFailed(
                reason: String(describing: error))
        }
        return outURL
    }

    /// Execute the pixel plan into a CGContext. The primitives
    /// are already in PIXELS - the context here is the scaled
    /// (UIKit) space, so the transform divides back.
    private static func draw(_ plan: [AnnotationPrimitive],
                             into cg: CGContext?,
                             scale: CGFloat) {
        guard let cg else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.scaleBy(x: 1 / scale, y: 1 / scale)
        for primitive in plan {
            switch primitive {
            case let .line(from, to, width, colorHex):
                cg.strokeColor = colorHex
                cg.setLineWidth(CGFloat(width))
                cg.setLineCap(.round)
                cg.move(to: CGPoint(x: from.0, y: from.1))
                cg.addLine(to: CGPoint(x: to.0, y: to.1))
                cg.strokePath()
            case let .rectOutline(x, y, w, h, sw, colorHex):
                cg.strokeColor = colorHex
                cg.setLineWidth(CGFloat(sw))
                cg.stroke(CGRect(x: x, y: y, width: w, height: h))
            case let .ellipseOutline(x, y, w, h, sw, colorHex):
                cg.strokeColor = colorHex
                cg.setLineWidth(CGFloat(sw))
                cg.strokeEllipse(in: CGRect(x: x, y: y,
                                            width: w, height: h))
            case let .text(content, center, font, colorHex):
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(
                        ofSize: CGFloat(font)),
                    .foregroundColor: color(fromHex: colorHex),
                ]
                let attributed = NSAttributedString(
                    string: content, attributes: attrs)
                let bounds = attributed.size()
                attributed.draw(at: CGPoint(
                    x: center.0 - bounds.width / 2,
                    y: center.1 - bounds.height / 2))
            case let .numberBadge(content, center, font, colorHex,
                                  radius):
                let circle = CGRect(
                    x: center.0 - radius, y: center.1 - radius,
                    width: radius * 2, height: radius * 2)
                cg.setFillColor(color(fromHex: colorHex))
                cg.fillEllipse(in: circle)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(
                        ofSize: CGFloat(font)),
                    .foregroundColor: UIColor.white,
                ]
                let attributed = NSAttributedString(
                    string: content, attributes: attrs)
                let bounds = attributed.size()
                attributed.draw(at: CGPoint(
                    x: center.0 - bounds.width / 2,
                    y: center.1 - bounds.height / 2))
            }
        }
    }

    private static func color(fromHex hex: String) -> UIColor {
        var value: UInt64 = 0
        let cleaned = hex.replacingOccurrences(
            of: "#", with: "")
        guard cleaned.count == 6,
              Scanner(string: cleaned).scanHexInt64(&value)
        else { return .red }
        return UIColor(red:
                CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
