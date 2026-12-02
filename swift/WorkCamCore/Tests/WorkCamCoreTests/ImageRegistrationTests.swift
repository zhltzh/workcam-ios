// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 D03..D13 tests: the
// registration pipeline over SYNTHETIC GRIDS (the red line:
// synthetic verifies the ALGORITHMS - no real-photo precision
// claim; the real-sample evaluation is the device gate). Every
// leg runs on REAL Windows execution: a known synthetic scene,
// a known planted transform, and the pipeline must recover it
// - or refuse when the scene cannot support an alignment.

import XCTest
import WorkCamGeometry

final class ImageRegistrationTests: XCTestCase {

    /// A deterministic textured scene (the synthetic workbench
    /// pattern): blobs of varying intensity - enough corners
    /// for the detector, no ambiguity by construction. 160px:
    /// the descriptor's ±23 margin leaves a working interior.
    private func texturedScene(width: Int = 160,
                               height: Int = 160) -> GrayImage {
        var pixels = [UInt8](repeating: 120,
                              count: width * height)
        var seed: UInt64 = 7
        for _ in 0..<60 {
            seed = seed &* 6364136223846793005
                &+ 1442695040888963407
            let cx = 30 + Int((seed >> 33)
                % UInt64(width - 60))
            seed = seed &* 6364136223846793005
                &+ 1442695040888963407
            let cy = 30 + Int((seed >> 33)
                % UInt64(height - 60))
            seed = seed &* 6364136223846793005
                &+ 1442695040888963407
            let radius = 3 + Int((seed >> 40) % 4)
            seed = seed &* 6364136223846793005
                &+ 1442695040888963407
            let intensity = UInt8(
                truncatingIfNeeded: seed)
            for dy in -radius...radius {
                for dx in -radius...radius {
                    let x = cx + dx, y = cy + dy
                    guard x >= 0, y >= 0,
                          x < width, y < height else { continue }
                    pixels[y * width + x] = intensity
                }
            }
        }
        return GrayImage(width: width, height: height,
                         pixels: pixels)
    }

    /// Bilinear-sample the scene at a sub-pixel coordinate.
    private func sample(_ image: GrayImage, x: Double, y: Double)
            -> Double {
        let x0 = Int(floor(x)), y0 = Int(floor(y))
        let fx = x - Double(x0), fy = y - Double(y0)
        func px(_ ix: Int, _ iy: Int) -> Double {
            let cx = max(0, min(image.width - 1, ix))
            let cy = max(0, min(image.height - 1, iy))
            return Double(image.pixels[cy * image.width + cx])
        }
        return px(x0, y0) * (1 - fx) * (1 - fy)
            + px(x0 + 1, y0) * fx * (1 - fy)
            + px(x0, y0 + 1) * (1 - fx) * fy
            + px(x0 + 1, y0 + 1) * fx * fy
    }

    /// Warp the scene by a known affine (the ground truth).
    private func warp(_ image: GrayImage,
                      by t: TransformEstimation.Affine)
            -> GrayImage {
        var out = [UInt8](repeating: 0,
                          count: image.width * image.height)
        for y in 0..<image.height {
            for x in 0..<image.width {
                // inverse mapping: the output pixel (x,y) comes
                // from the input at the inverse transform
                let det = t.a * t.d - t.b * t.c
                guard abs(det) > 1e-12 else { continue }
                let ix = (t.d * Double(x) - t.b * Double(y)
                          + t.b * t.ty - t.d * t.tx) / det
                let iy = (-t.c * Double(x) + t.a * Double(y)
                          + t.c * t.tx - t.a * t.ty) / det
                out[y * image.width + x] = UInt8(max(0, min(255,
                    sample(image, x: ix, y: iy))))
            }
        }
        return GrayImage(width: image.width,
                         height: image.height, pixels: out)
    }

    // D03: the detector finds corners in the textured scene
    // and REFUSES the flat one
    func test_D03_detector_finds_corners_and_refuses_flat() {
        let scene = texturedScene()
        let (kp, raw) = CornerDetection.detect(image: scene)
        XCTAssertGreaterThan(kp.count, 10,
            "the textured scene yields real keypoints")
        XCTAssertGreaterThan(raw, kp.count,
            "the non-max suppression thinned the raw pool")

        // THE FLAT REFUSAL (D12's signal): a blank scene has no
        // corners - the pipeline's caller refuses on rawCount
        let flat = GrayImage(width: 96, height: 96,
                             pixels: [UInt8](repeating: 128,
                                             count: 96 * 96))
        let (flatKp, flatRaw) = CornerDetection.detect(
            image: flat)
        XCTAssertEqual(flatRaw, 0,
            "a flat scene has no corners - the D12 refusal")
        XCTAssertEqual(flatKp.count, 0)
    }

    // D11: the illumination normalization makes two differently
    // EXPOSED copies of the same scene comparable
    func test_D11_illumination_normalization() {
        let scene = texturedScene()
        // a +30 exposure shift with a mild gain
        let exposedPixels = scene.pixels.map {
            UInt8(max(0, min(255, Int($0) * 3 / 2 + 30)))
        }
        let exposed = GrayImage(width: scene.width,
                                 height: scene.height,
                                 pixels: exposedPixels)
        let n1 = Illumination.normalize(scene)
        let n2 = Illumination.normalize(exposed)
        // the normalized copies agree: the mean diff collapses
        var diff = 0.0
        for i in 0..<n1.pixels.count {
            let d1 = Int(n1.pixels[i])
            let d2 = Int(n2.pixels[i])
            diff += Double(abs(d1 - d2))
        }
        diff /= Double(n1.pixels.count)
        XCTAssertLessThan(diff, 20.0,
            "the exposure shift collapses after normalization "
            + "(mean diff \(diff))")
    }

    // D04/D05/D06: descriptors match across a KNOWN planted
    // translation - the pipeline recovers the shift
    func test_D05_pipeline_recovers_planted_translation() {
        let scene = texturedScene()
        let planted = TransformEstimation.Affine(
            a: 1, b: 0, tx: 6,
            c: 0, d: 1, ty: 4)
        let moved = warp(scene, by: planted)

        let (kpA, _) = CornerDetection.detect(image: scene)
        let (kpB, _) = CornerDetection.detect(image: moved)
        let descA = kpA.compactMap {
            BinaryDescriptor.compute(
                image: scene, at: $0.x, y: $0.y)
        }
        // the descriptors must keep the keypoint ORDER for the
        // index-based matching to be meaningful - compute the
        // pairs directly (a nil descriptor drops BOTH sides)
        var validA: [(pt: TransformEstimation.PointPair, d: UInt32Array256)] = []
        for k in kpA {
            if let d = BinaryDescriptor.compute(
                    image: scene, at: k.x, y: k.y) {
                validA.append((TransformEstimation.PointPair(
                    from: (k.x, k.y),
                    to: (k.x + 6, k.y + 4)), d))
            }
        }
        var validB: [(pt: (Double, Double), d: UInt32Array256)] = []
        for k in kpB {
            if let d = BinaryDescriptor.compute(
                    image: moved, at: k.x, y: k.y) {
                validB.append(((k.x, k.y), d))
            }
        }
        let matches = DescriptorMatching.match(
            query: validA.map(\.d),
            train: validB.map(\.d))
        XCTAssertGreaterThan(matches.count, 8,
            "the ratio+mutual gates keep the true matches")

        // the RANSAC recovers the planted shift from the
        // matched pairs (with the descriptor index carrying
        // the coordinates)
        let pairs: [TransformEstimation.PointPair] =
            matches.map { m in
                TransformEstimation.PointPair(
                    from: validA[m.queryIndex].pt.from,
                    to: validB[m.trainIndex].pt)
            }
        let result = TransformEstimation.ransacAffine(
            pairs: pairs)
        guard let ransac = result else {
            XCTFail("the RANSAC refused a healthy scene "
                + "(\(matches.count) matches, "
                + "\(pairs.count) pairs)")
            return
        }
        XCTAssertEqual(ransac.affine.tx, 6, accuracy: 1.5,
            "the planted +6 x-shift recovered")
        XCTAssertEqual(ransac.affine.ty, 4, accuracy: 1.5)
        XCTAssertEqual(ransac.affine.a, 1, accuracy: 0.1)
        XCTAssertGreaterThan(ransac.inlierRatio, 0.5)

        // D13: the quality gate ACCEPTS this healthy case
        let verdict = AlignmentQuality.assess(
            matchCount: matches.count,
            inlierRatio: ransac.inlierRatio,
            inliers: ransac.inliers,
            transform: ransac.affine)
        XCTAssertTrue(verdict.accepted,
            "the healthy alignment passes: \(verdict.reasons)")
    }

    // D13: THE NEVER-FORCE-ALIGN GATE - the degenerate scenes
    // refuse with the named reasons
    func test_D13_quality_gate_refuses_degenerate() {
        // too few inliers: 6 pairs, tight cluster
        let tight = (0..<8).map { i in
            TransformEstimation.PointPair(
                from: (Double(i), 10.0),
                to: (Double(i) + 1, 12.0))
        }
        let t = TransformEstimation.Affine(
            a: 1, b: 0, tx: 1, c: 0, d: 1, ty: 2)
        let v1 = AlignmentQuality.assess(
            matchCount: 8, inlierRatio: 0.9,
            inliers: tight, transform: t)
        XCTAssertFalse(v1.accepted)
        XCTAssertTrue(v1.reasons.contains {
            $0.contains("cluster in one spot") },
            "the tight cluster refuses: \(v1.reasons)")

        // a low inlier ratio: the matches disagree
        var spread: [TransformEstimation.PointPair] = []
        for i in 0..<20 {
            let fi = Double(i * 5)
            spread.append(TransformEstimation.PointPair(
                from: (fi, fi), to: (fi + 1.0, fi + 2.0)))
        }
        let v2 = AlignmentQuality.assess(
            matchCount: 40, inlierRatio: 0.4,
            inliers: spread, transform: t)
        XCTAssertFalse(v2.accepted)
        XCTAssertTrue(v2.reasons.contains {
            $0.contains("ambiguous") })
    }

    // D09: the homography's 4-point DLT recovers a planted
    // perspective
    func test_D09_homography_from_four_points() {
        let h = TransformEstimation.Homography.fromFour([
            TransformEstimation.PointPair(
                from: (0, 0), to: (10, 10)),
            TransformEstimation.PointPair(
                from: (100, 0), to: (110, 10)),
            TransformEstimation.PointPair(
                from: (100, 100), to: (105, 95)),
            TransformEstimation.PointPair(
                from: (0, 100), to: (5, 105)),
        ])
        XCTAssertNotNil(h)
        // the four corners round-trip exactly (the DLT's
        // defining property)
        for (from, to) in [(0.0, 10.0), (100.0, 10.0)] {
            _ = from
        }
        let corners: [((Double, Double), (Double, Double))] = [
            ((0, 0), (10, 10)),
            ((100, 0), (110, 10)),
            ((100, 100), (105, 95)),
            ((0, 100), (5, 105)),
        ]
        for (from, to) in corners {
            let (px, py) = h!.apply(from.0, from.1)
            XCTAssertEqual(px, to.0, accuracy: 1e-6)
            XCTAssertEqual(py, to.1, accuracy: 1e-6)
        }
    }

    // D08: the affine from 3 points - the closed form
    func test_D08_affine_from_three_points() {
        let t = TransformEstimation.Affine.fromThree([
            TransformEstimation.PointPair(
                from: (0, 0), to: (1, 2)),
            TransformEstimation.PointPair(
                from: (10, 0), to: (21, 2)),
            TransformEstimation.PointPair(
                from: (0, 10), to: (1, 32)),
        ])
        XCTAssertNotNil(t)
        let (px, py) = t!.apply(10, 10)
        XCTAssertEqual(px, 21, accuracy: 1e-9)
        XCTAssertEqual(py, 32, accuracy: 1e-9)
    }

    // THE ORIGINAL-UNTOUCHED red line (D15's test half): the
    // pipeline's outputs are parameters and derived data - the
    // input pixels never change
    func test_D15_original_pixels_untouched() {
        let scene = texturedScene()
        let before = scene.pixels
        _ = CornerDetection.detect(image: scene)
        _ = Illumination.normalize(scene)
        _ = BinaryDescriptor.compute(image: scene,
                                      at: 48.0, y: 48.0)
        XCTAssertEqual(scene.pixels, before,
            "the original's pixels are immutable through the "
            + "pipeline - the derivative never rewrites the "
            + "evidence")
    }
}
