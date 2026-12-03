// FM-03 E07 rule tests: the decode budget never upscales, caps by
// area with the aspect intact, names budget-busting decodes, and
// refuses degenerate inputs.

import XCTest
@testable import WorkCamSync

final class ImageDecodeBudgetTests: XCTestCase {

    private let budget = ImageDecodeBudget(budgetBytes: 1024 * 1024)

    func test_never_upscales() {
        // a 400x300 source for a 1000x1000 target: native, no cap
        let d = budget.decide(sourceWidth: 400, sourceHeight: 300,
                              targetWidth: 1000, targetHeight: 1000)
        XCTAssertFalse(d.capped)
        XCTAssertEqual(d.maxPixelSize, 400)
        XCTAssertEqual(d.estimatedBytes, 400 * 300 * 4)
    }

    func test_exact_fit_is_native() {
        // source == target area: the boundary belongs to native
        let d = budget.decide(sourceWidth: 1000, sourceHeight: 1000,
                              targetWidth: 1000, targetHeight: 1000)
        XCTAssertFalse(d.capped)
        XCTAssertEqual(d.maxPixelSize, 1000)
    }

    func test_cap_matches_area_and_keeps_aspect() {
        // 8000x6000 (48MP) shown in a 400x300 cell: the decode must
        // land near 400x300, never at 8000x6000, aspect 4:3 intact
        let d = budget.decide(sourceWidth: 8000, sourceHeight: 6000,
                              targetWidth: 400, targetHeight: 300)
        XCTAssertTrue(d.capped)
        XCTAssertEqual(d.maxPixelSize, 400)
        // 400x300*4 = 480,000 bytes - a 48MP decode is 192MB
        XCTAssertEqual(d.estimatedBytes, 400 * 300 * 4)
    }

    func test_portrait_source_landscape_target() {
        // 6000x8000 portrait into a 900x400 banner: area-matched,
        // long side is the HEIGHT; aspect 3:4 preserved
        let d = budget.decide(sourceWidth: 6000, sourceHeight: 8000,
                              targetWidth: 900, targetHeight: 400)
        XCTAssertTrue(d.capped)
        // scale = sqrt(360000/48000000) ~ 0.0866; w' ~ 520, h' ~ 693
        XCTAssertEqual(d.maxPixelSize, 693)
        // the estimated pixel count proves the aspect survived
        XCTAssertEqual(d.estimatedBytes / 4, 520 * 693)
    }

    func test_budget_bust_is_named_never_silent() {
        // a 100x100 budget against a 400x300 target: even native
        // busts it - the decision must SAY so
        let tiny = ImageDecodeBudget(budgetBytes: 100 * 100 * 4)
        let d = tiny.decide(sourceWidth: 400, sourceHeight: 300,
                            targetWidth: 800, targetHeight: 600)
        XCTAssertFalse(d.capped)
        XCTAssertTrue(d.exceedsBudget)
        // and a capped decode can bust a small budget too
        let d2 = tiny.decide(sourceWidth: 8000, sourceHeight: 6000,
                             targetWidth: 400, targetHeight: 300)
        XCTAssertTrue(d2.capped)
        XCTAssertTrue(d2.exceedsBudget)
    }

    func test_cap_fits_within_budget() {
        // the normal phone case: a 48MP shot into a cell, 1MiB
        // budget - comfortably inside
        let d = budget.decide(sourceWidth: 8000, sourceHeight: 6000,
                              targetWidth: 400, targetHeight: 300)
        XCTAssertFalse(d.exceedsBudget)
    }

    func test_minimum_dimensions_are_legal() {
        // 1x1 is the smallest legal input on both sides. Degenerate
        // inputs (0 or negative) are PRECONDITION traps by design -
        // a caller bug must crash loudly, never silently decode -
        // so they cannot be asserted inside a test process (the
        // runner dies with the trap; observed once, then this test
        // was written to state the boundary instead).
        let d = budget.decide(sourceWidth: 1, sourceHeight: 1,
                              targetWidth: 1, targetHeight: 1)
        XCTAssertFalse(d.capped)
        XCTAssertEqual(d.maxPixelSize, 1)
        XCTAssertEqual(d.estimatedBytes, 4)
        XCTAssertFalse(d.exceedsBudget)
    }
}
