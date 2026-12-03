// UO-01 G08 (the C13 residue): the annotation derivative-image
// render PLAN - the pure pixel-arithmetic layer between the
// stored (u,v) annotations and the UIKit/CoreGraphics draw calls.
//
// WHY THIS SPLIT: the derivative render has two halves. The
// PIXEL MATH (normalized coords -> pixel primitives, stroke
// widths scaled, font sizes scaled, arrowheads computed) is pure
// Foundation - it runs and is pinned by tests on Windows. The
// CGContext/UIGraphicsImageRenderer COMPOSITE is the Apple-only
// half (the app-side DerivativeImageRenderer consumes this plan;
// XCODE_PENDING the run).
//
// THE RED LINE rides through the plan by construction: the plan
// describes what to DRAW OVER a copy; the original bytes and
// their digest are never a parameter, never mutated, never
// re-signed.

import Foundation

/// The pixel primitives the renderer draws over the photo copy.
/// NOTE: the associated tuples block the synthesized Equatable
/// (tuples never conformed) - == is hand-written, exactly the
/// pattern Annotation itself carries.
public enum AnnotationPrimitive: Sendable {
    /// A stroke line (arrows carry a second + third for the head).
    case line(fromPx: (Double, Double), toPx: (Double, Double),
              widthPx: Double, colorHex: String)
    /// An axis-aligned rectangle outline.
    case rectOutline(xPx: Double, yPx: Double,
                     widthPx: Double, heightPx: Double,
                     strokeWidthPx: Double, colorHex: String)
    /// An ellipse outline in the given bounding box.
    case ellipseOutline(xPx: Double, yPx: Double,
                        widthPx: Double, heightPx: Double,
                        strokeWidthPx: Double, colorHex: String)
    /// A text label anchored at its center.
    case text(content: String, centerPx: (Double, Double),
              fontPx: Double, colorHex: String)
    /// A numbered badge (the filled circle is the renderer's to
    /// fill with colorHex).
    case numberBadge(content: String, centerPx: (Double, Double),
                     fontPx: Double, colorHex: String,
                     radiusPx: Double)
}

extension AnnotationPrimitive: Equatable {
    public static func == (lhs: AnnotationPrimitive,
                           rhs: AnnotationPrimitive) -> Bool {
        switch (lhs, rhs) {
        case let (.line(a1, a2, aw, ac),
                  .line(b1, b2, bw, bc)):
            return a1 == b1 && a2 == b2 && aw == bw && ac == bc
        case let (.rectOutline(ax, ay, aw, ah, asw, ac),
                  .rectOutline(bx, by, bw, bh, bsw, bc)):
            return ax == bx && ay == by && aw == bw && ah == bh
                && asw == bsw && ac == bc
        case let (.ellipseOutline(ax, ay, aw, ah, asw, ac),
                  .ellipseOutline(bx, by, bw, bh, bsw, bc)):
            return ax == bx && ay == by && aw == bw && ah == bh
                && asw == bsw && ac == bc
        case let (.text(aText, aC, aFont, aColor),
                  .text(bText, bC, bFont, bColor)):
            return aText == bText && aC == bC && aFont == bFont
                && aColor == bColor
        case let (.numberBadge(aText, aC, aFont, aColor, aR),
                  .numberBadge(bText, bC, bFont, bColor, bR)):
            return aText == bText && aC == bC && aFont == bFont
                && aColor == bColor && aR == bR
        default:
            return false
        }
    }
}

public enum AnnotationRenderPlan: Sendable {

    /// The scale the stroke widths travel at: the editor works in
    /// the [0,1] canvas with widths 2...12 against a ~1000px
    /// reference - the plan carries the px the renderer draws.
    public static let strokeReferencePx: Double = 1000
    /// The font scale: the editor renders text at 14 * fontSize in
    /// SwiftUI points - the plan pins the same arithmetic in px.
    public static let fontBasePx: Double = 14

    /// Build the pixel plan for one annotation set.
    /// - Parameters:
    ///   - annotations: (kind, points [(u,v)], colorHex,
    ///     strokeWidth, textContent, markerNumber, fontSize)
    ///     tuples - the v8/v9 row shape, no storage dependency.
    ///   - canvasSize: the PHOTO's pixel size the overlay targets
    ///     (the derivative copies the original's dimensions).
    public static func plan(
        annotations: [(kind: String, points: [(u: Double, v: Double)],
                       colorHex: String, strokeWidth: Double,
                       textContent: String?, markerNumber: Int?,
                       fontSize: Double)],
        canvasSize: (widthPx: Double, heightPx: Double)
    ) -> [AnnotationPrimitive] {
        guard canvasSize.widthPx > 0, canvasSize.heightPx > 0,
              !annotations.isEmpty else { return [] }
        let sx = canvasSize.widthPx
        let sy = canvasSize.heightPx
        // the stroke scale: widths were authored against the
        // 1000px reference canvas
        let strokeScale = min(sx, sy) / strokeReferencePx
        func px(_ p: (u: Double, v: Double))
                -> (Double, Double) { (p.u * sx, p.v * sy) }

        var out: [AnnotationPrimitive] = []
        // draw in the stored z order (the caller sorts; the plan
        // preserves the input order - the renderer's stacking is
        // the array order)
        for a in annotations {
            let widthPx = max(1, a.strokeWidth * strokeScale)
            let fontPx = fontBasePx * a.fontSize
                * (min(sx, sy) / strokeReferencePx)
            switch a.kind {
            case "arrow", "measurement_line":
                guard a.points.count >= 2,
                      let from = a.points.first,
                      let to = a.points.last else { continue }
                let f = px(from); let t = px(to)
                out.append(.line(fromPx: f, toPx: t,
                                 widthPx: widthPx,
                                 colorHex: a.colorHex))
                if a.kind == "arrow" {
                    // the arrowhead: two 12px-reference wings at
                    // +/- 30 degrees (the same geometry the editor
                    // draws - kept in one place)
                    let angle = atan2(t.1 - f.1, t.0 - f.0)
                    let headRef: Double = 12 * strokeScale
                    for wing in [angle - .pi / 6,
                                 angle + .pi / 6] {
                        out.append(.line(
                            fromPx: t,
                            toPx: (t.0 - headRef * cos(wing),
                                   t.1 - headRef * sin(wing)),
                            widthPx: widthPx,
                            colorHex: a.colorHex))
                    }
                }
            case "rectangle":
                guard a.points.count >= 2,
                      let p1 = a.points.first,
                      let p2 = a.points.last else { continue }
                let a1 = px(p1); let b2 = px(p2)
                out.append(.rectOutline(
                    xPx: min(a1.0, b2.0), yPx: min(a1.1, b2.1),
                    widthPx: abs(b2.0 - a1.0),
                    heightPx: abs(b2.1 - a1.1),
                    strokeWidthPx: widthPx,
                    colorHex: a.colorHex))
            case "ellipse":
                guard a.points.count >= 2,
                      let p1 = a.points.first,
                      let p2 = a.points.last else { continue }
                let a1 = px(p1); let b2 = px(p2)
                out.append(.ellipseOutline(
                    xPx: min(a1.0, b2.0), yPx: min(a1.1, b2.1),
                    widthPx: abs(b2.0 - a1.0),
                    heightPx: abs(b2.1 - a1.1),
                    strokeWidthPx: widthPx,
                    colorHex: a.colorHex))
            case "text":
                guard let content = a.textContent,
                      let p = a.points.first else { continue }
                out.append(.text(content: content, centerPx: px(p),
                                 fontPx: fontPx,
                                 colorHex: a.colorHex))
            case "number_marker":
                guard let p = a.points.first else { continue }
                out.append(.numberBadge(
                    content: String(a.markerNumber ?? 1),
                    centerPx: px(p), fontPx: fontPx,
                    colorHex: a.colorHex,
                    radiusPx: fontPx * 0.9 + 6 * strokeScale))
            default:
                // the freehand/polygon kinds: the plan draws the
                // polyline segment by segment (the renderer's path
                // stroke would smooth - the plan stays explicit)
                guard a.points.count >= 2 else { continue }
                for pair in zip(a.points, a.points.dropFirst()) {
                    out.append(.line(fromPx: px(pair.0),
                                     toPx: px(pair.1),
                                     widthPx: widthPx,
                                     colorHex: a.colorHex))
                }
            }
        }
        return out
    }
}
