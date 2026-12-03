// UO-01 G08 rule tests: the derivative render's PIXEL MATH - the
// normalized (u,v) annotations become exact pixel primitives at
// the photo's own resolution; stroke widths and fonts scale with
// the canvas; the arrowhead geometry matches the editor's; the
// degenerate inputs refuse silently (empty plan, never a crash).

import XCTest
@testable import WorkCamGeometry

final class AnnotationRenderPlanTests: XCTestCase {

    private typealias Row = (kind: String,
                             points: [(u: Double, v: Double)],
                             colorHex: String, strokeWidth: Double,
                             textContent: String?,
                             markerNumber: Int?, fontSize: Double)

    func test_empty_and_degenerate_refuse() {
        XCTAssertEqual(AnnotationRenderPlan.plan(annotations: [],
            canvasSize: (1000, 1000)), [])
        // zero-size canvas: nothing to draw on
        XCTAssertEqual(AnnotationRenderPlan.plan(
            annotations: [("arrow",
                          [(0.1, 0.1), (0.9, 0.9)],
                          "#FF0000", 4, nil, nil, 1.0)],
            canvasSize: (0, 0)), [])
    }

    func test_arrow_maps_to_line_plus_head() {
        let plan = AnnotationRenderPlan.plan(
            annotations: [("arrow",
                          [(0.25, 0.5), (0.75, 0.5)],
                          "#FF3B30", 8, nil, nil, 1.0)],
            canvasSize: (1000, 1000))
        // the shaft + exactly two head wings
        XCTAssertEqual(plan.count, 3)
        guard case let .line(f, t, width, color)? = plan.first
        else { return XCTFail("the shaft is not a line") }
        XCTAssertEqual(f.0, 250); XCTAssertEqual(f.1, 500)
        XCTAssertEqual(t.0, 750); XCTAssertEqual(t.1, 500)
        XCTAssertEqual(width, 8)      // 1000px canvas == the ref
        XCTAssertEqual(color, "#FF3B30")
        // a wing lands BELOW the tip's y (the -30deg wing goes up,
        // the +30 goes down - both must not be the tip itself)
        var ys: [Double] = []
        for case let .line(_, to, _, _) in plan.dropFirst() {
            ys.append(to.1)
        }
        XCTAssertEqual(Set(ys).count, 2)
        XCTAssertFalse(ys.allSatisfy { $0 == 500 })
    }

    func test_stroke_scales_with_the_short_side() {
        // a 2000px canvas doubles the widths; a 500px halves them
        let wide = AnnotationRenderPlan.plan(
            annotations: [("measurement_line",
                          [(0, 0), (1, 1)], "#000000", 4,
                          nil, nil, 1.0)],
            canvasSize: (2000, 2000))
        guard case let .line(_, _, w2, _)? = wide.first else {
            return XCTFail()
        }
        XCTAssertEqual(w2, 8, accuracy: 0.001)
        let tall = AnnotationRenderPlan.plan(
            annotations: [("measurement_line",
                          [(0, 0), (1, 1)], "#000000", 4,
                          nil, nil, 1.0)],
            canvasSize: (500, 500))
        guard case let .line(_, _, w5, _)? = tall.first else {
            return XCTFail()
        }
        XCTAssertEqual(w5, 2, accuracy: 0.001)
    }

    func test_rect_and_ellipse_bounding_boxes() {
        let plan = AnnotationRenderPlan.plan(
            annotations: [
                ("rectangle", [(0.9, 0.1), (0.1, 0.9)],
                 "#0066CC", 4, nil, nil, 1.0),
                ("ellipse", [(0.2, 0.2), (0.4, 0.6)],
                 "#34C759", 4, nil, nil, 1.0),
            ],
            canvasSize: (1000, 1000))
        XCTAssertEqual(plan.count, 2)
        guard case let .rectOutline(x, y, w, h, _, _)? = plan.first
        else { return XCTFail() }
        // the reverse-drag rectangle normalizes to the bbox
        XCTAssertEqual(x, 100); XCTAssertEqual(y, 100)
        XCTAssertEqual(w, 800); XCTAssertEqual(h, 800)
        guard case let .ellipseOutline(ex, ey, ew, eh, _, _) =
            plan.last else { return XCTFail() }
        XCTAssertEqual(ex, 200); XCTAssertEqual(ey, 200)
        XCTAssertEqual(ew, 200); XCTAssertEqual(eh, 400)
    }

    func test_text_and_number_carry_the_font_scale() {
        let plan = AnnotationRenderPlan.plan(
            annotations: [
                ("text", [(0.5, 0.5)], "#FFFFFF", 4,
                 "Watch the step", nil, 2.0),
                ("number_marker", [(0.3, 0.3)], "#FF9500", 4,
                 nil, 7, 1.5),
            ],
            canvasSize: (1000, 1000))
        guard case let .text(content, center, font, color)? =
            plan.first else { return XCTFail() }
        XCTAssertEqual(content, "Watch the step")
        XCTAssertEqual(center.0, 500); XCTAssertEqual(center.1, 500)
        XCTAssertEqual(font, 28, accuracy: 0.001)   // 14 * 2.0
        XCTAssertEqual(color, "#FFFFFF")
        guard case let .numberBadge(label, c2, font2, color2,
                                    radius)? = plan.last
        else { return XCTFail() }
        XCTAssertEqual(label, "7")
        XCTAssertEqual(c2.0, 300)
        XCTAssertEqual(font2, 21, accuracy: 0.001)   // 14 * 1.5
        XCTAssertEqual(color2, "#FF9500")
        XCTAssertGreaterThan(radius, font2)
    }

    func test_polyline_expands_to_segments() {
        let plan = AnnotationRenderPlan.plan(
            annotations: [("polygon",
                          [(0.1, 0.1), (0.5, 0.2), (0.8, 0.8)],
                          "#000000", 3, nil, nil, 1.0)],
            canvasSize: (1000, 1000))
        XCTAssertEqual(plan.count, 2)      // n-1 segments
        for case .line(_, _, _, _) in plan { }
    }

    func test_unknown_kind_is_skipped_never_crashes() {
        let plan = AnnotationRenderPlan.plan(
            annotations: [("point", [(0.5, 0.5)], "#000", 4,
                          nil, nil, 1.0)],
            canvasSize: (1000, 1000))
        XCTAssertTrue(plan.isEmpty,
            "the plan has no pixel shape for a bare point")
    }
}
