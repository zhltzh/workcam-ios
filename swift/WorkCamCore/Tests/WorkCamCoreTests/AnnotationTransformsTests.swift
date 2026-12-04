// UO-01 G04 rule tests: the selection transform math - scale
// and rotate around an anchor in the (u,v) space, clamped to
// the golden-vector boundary, with the degenerate inputs
// refusing rather than destroying shape evidence.

import XCTest
@testable import WorkCamGeometry

final class AnnotationTransformsTests: XCTestCase {

    func test_scale_stretches_around_the_anchor() {
        let pts = [(u: 0.4, v: 0.4), (u: 0.6, v: 0.6)]
        let out = AnnotationTransforms.scaled(
            points: pts, factor: 2.0, anchor: (0.5, 0.5))
        // distance from the anchor doubles on both axes
        XCTAssertEqual(out[0].u, 0.3, accuracy: 0.0001)
        XCTAssertEqual(out[0].v, 0.3, accuracy: 0.0001)
        XCTAssertEqual(out[1].u, 0.7, accuracy: 0.0001)
        XCTAssertEqual(out[1].v, 0.7, accuracy: 0.0001)
        // the anchor itself never moves
        let anchored = AnnotationTransforms.scaled(
            points: [(u: 0.5, v: 0.5)], factor: 3.0,
            anchor: (0.5, 0.5))
        XCTAssertEqual(anchored[0].u, 0.5)
        XCTAssertEqual(anchored[0].v, 0.5)
    }

    func test_scale_clamps_to_the_canvas_boundary() {
        // a big factor pushing past the edge clamps at [0,1] -
        // the golden-vector contract survives a violent gesture
        let out = AnnotationTransforms.scaled(
            points: [(u: 0.9, v: 0.1)], factor: 5.0,
            anchor: (0.5, 0.5))
        XCTAssertEqual(out[0].u, 1.0, accuracy: 0.0001)
        XCTAssertEqual(out[0].v, 0.0, accuracy: 0.0001)
    }

    func test_degenerate_factors_refuse_not_collapse() {
        let pts = [(u: 0.2, v: 0.3)]
        // a zero/negative factor is a NO-OP (collapsing the
        // shape would destroy its geometry evidence)
        let zeroed = AnnotationTransforms.scaled(
            points: pts, factor: 0.0, anchor: (0.5, 0.5))
        XCTAssertEqual(zeroed[0].u, pts[0].u)
        XCTAssertEqual(zeroed[0].v, pts[0].v)
        let negative = AnnotationTransforms.scaled(
            points: pts, factor: -2.0, anchor: (0.5, 0.5))
        XCTAssertEqual(negative[0].u, pts[0].u)
        XCTAssertEqual(negative[0].v, pts[0].v)
        XCTAssertTrue(AnnotationTransforms.scaled(
            points: [], factor: 2.0, anchor: (0, 0)).isEmpty)
    }

    func test_scale_factor_clamps_to_the_sane_range() {
        // 10 clamps to 5 (the burst range), never applying raw
        let out = AnnotationTransforms.scaled(
            points: [(u: 0.6, v: 0.5)], factor: 10.0,
            anchor: (0.5, 0.5))
        XCTAssertEqual(out[0].u, 1.0, accuracy: 0.0001)
    }

    func test_rotate_quarter_turn_swaps_the_axes() {
        // 90deg clockwise around the center: (0.6,0.5) ->
        // (0.5,0.6); (0.4,0.5) -> (0.5,0.4)
        let out = AnnotationTransforms.rotated(
            points: [(u: 0.6, v: 0.5), (u: 0.4, v: 0.5)],
            degrees: 90, anchor: (0.5, 0.5))
        XCTAssertEqual(out[0].u, 0.5, accuracy: 0.0001)
        XCTAssertEqual(out[0].v, 0.6, accuracy: 0.0001)
        XCTAssertEqual(out[1].u, 0.5, accuracy: 0.0001)
        XCTAssertEqual(out[1].v, 0.4, accuracy: 0.0001)
    }

    func test_rotate_keeps_radius_invariant() {
        // a 37deg turn: the distance from the anchor is
        // preserved (a rotation must never scale)
        let p = (u: 0.5 + 0.2, v: 0.5 - 0.1)
        let out = AnnotationTransforms.rotated(
            points: [p], degrees: 37, anchor: (0.5, 0.5))
        let r0 = (Foundation.pow(p.u - 0.5, 2)
            + Foundation.pow(p.v - 0.5, 2)).squareRoot()
        let r1 = (Foundation.pow(out[0].u - 0.5, 2)
            + Foundation.pow(out[0].v - 0.5, 2)).squareRoot()
        XCTAssertEqual(r0, r1, accuracy: 0.0001)
    }

    func test_rotate_zero_degrees_is_identity_and_empty_refuses() {
        let pts = [(u: 0.3, v: 0.7)]
        let identity = AnnotationTransforms.rotated(
            points: pts, degrees: 0, anchor: (0.5, 0.5))
        XCTAssertEqual(identity[0].u, pts[0].u)
        XCTAssertEqual(identity[0].v, pts[0].v)
        XCTAssertTrue(AnnotationTransforms.rotated(
            points: [], degrees: 45, anchor: (0.5, 0.5)).isEmpty)
    }

    func test_centroid_of_a_symmetric_set() {
        let c = AnnotationTransforms.centroid(
            of: [(u: 0.2, v: 0.2), (u: 0.8, v: 0.6)])
        XCTAssertEqual(c.u, 0.5, accuracy: 0.0001)
        XCTAssertEqual(c.v, 0.4, accuracy: 0.0001)
        // the empty set's centroid is the canvas center (a
        // harmless default the gesture never actually sees)
        let empty = AnnotationTransforms.centroid(of: [])
        XCTAssertEqual(empty.u, 0.5)
        XCTAssertEqual(empty.v, 0.5)
    }
}
