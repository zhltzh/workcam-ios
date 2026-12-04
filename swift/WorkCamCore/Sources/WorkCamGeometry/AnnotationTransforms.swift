// UO-01 G04 (the per-object residue): the selection transform
// math - scale and rotate a point set around an anchor, in the
// editor's normalized (u,v) space. Pure Foundation (Windows-
// verified); the gesture wiring in AnnotationEditorView consumes
// these with the same pre-gesture-snapshot idempotency rule G01
// established for moves.
//
// THE CONTRACTS:
//  - scale: every point moves relative to the anchor by the
//    factor; the result clamps to [0,1] (the golden-vector
//    space's hard boundary)
//  - rotate: positive degrees = clockwise ON SCREEN (u right,
//    v DOWN - the editor's coordinate system, NOT math's)
//  - degenerate input: an empty set returns empty; a factor of
//    0 refuses (collapsing an annotation to a point destroys
//    evidence of its shape - a no-op is the honest answer)
//  - the callers pass the PRE-GESTURE snapshot (the same rule
//    as G01's move) so repeated gesture events never compound

import Foundation

public enum AnnotationTransforms {

    /// Scale the points around the anchor. The factor is
    /// clamped to a sane burst range (0.2...5) before use; a
    /// factor outside is clamped, never applied raw.
    public static func scaled(
            points: [(u: Double, v: Double)],
            factor: Double,
            anchor: (u: Double, v: Double))
            -> [(u: Double, v: Double)] {
        guard !points.isEmpty else { return [] }
        guard factor > 0 else { return points }
        let f = max(0.2, min(5.0, factor))
        return points.map {
            (clamp01(anchor.u + ($0.u - anchor.u) * f),
             clamp01(anchor.v + ($0.v - anchor.v) * f))
        }
    }

    /// Rotate the points around the anchor. Positive degrees =
    /// clockwise on screen (the (u,v) right/down space).
    public static func rotated(
            points: [(u: Double, v: Double)],
            degrees: Double,
            anchor: (u: Double, v: Double))
            -> [(u: Double, v: Double)] {
        guard !points.isEmpty else { return [] }
        let rad = degrees * .pi / 180
        let cosA = cos(rad)
        let sinA = sin(rad)
        return points.map {
            let du = $0.u - anchor.u
            let dv = $0.v - anchor.v
            return (clamp01(anchor.u + du * cosA - dv * sinA),
                    clamp01(anchor.v + du * sinA + dv * cosA))
        }
    }

    /// The selection's natural anchor: the centroid of the
    /// point set (the gesture's pivot when no finer anchor is
    /// available).
    public static func centroid(
            of points: [(u: Double, v: Double)])
            -> (u: Double, v: Double) {
        guard !points.isEmpty else { return (0.5, 0.5) }
        let n = Double(points.count)
        return (points.map(\.u).reduce(0, +) / n,
                points.map(\.v).reduce(0, +) / n)
    }

    private static func clamp01(_ x: Double) -> Double {
        max(0.0, min(1.0, x))
    }
}
