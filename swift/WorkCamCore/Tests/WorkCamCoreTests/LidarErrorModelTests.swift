// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 B02..B17 tests: the
// LiDAR uncertainty layer - every model's math, every mode's
// distinctness, every applicability boundary, and every red
// line (no blended precision; the void beyond the model's
// applicability is a nil, never an extrapolated number).

import XCTest
import WorkCamGeometry

final class LidarErrorModelTests: XCTestCase {

    // MARK: B02/B03 - the mode-distinct range sigmas

    func test_B03_the_three_modes_stay_distinct() {
        // THE RED LINE first: no blended number - the three
        // modes produce THREE different curves. At NEAR range
        // the candidate curves can CROSS (the raycast's
        // systematic floor meets the raw frame's quantization
        // floor - a model fact, honestly documented); the
        // distinctness assertion runs where the models
        // separate (r >= 2, the working range), and the near
        // range pins positivity instead.
        for r in [0.5, 1.0] {
            for m in DepthMode.allCases {
                let s = DepthSigmaModel.rangeSigma(meters: r,
                                                     mode: m)
                XCTAssertTrue(s.isFinite && s > 0,
                    "positive finite sigma at r=\(r), \(m)")
            }
        }
        for r in [2.0, 2.5, 5.0] {
            let raycast = DepthSigmaModel.rangeSigma(
                meters: r, mode: .raycast)
            let raw = DepthSigmaModel.rangeSigma(
                meters: r, mode: .sceneDepth)
            let smooth = DepthSigmaModel.rangeSigma(
                meters: r, mode: .smoothedSceneDepth)
            XCTAssertNotEqual(raycast, raw,
                "the modes are distinct at r=\(r)")
            XCTAssertNotEqual(raw, smooth)
            XCTAssertNotEqual(raycast, smooth)
            // the raw frame's speckle term grows ~r^2; the
            // smoothed filter shrinks it (candidate 40%)
            if r > 2.0 {
                XCTAssertGreaterThan(raw, raycast,
                    "at range the raw speckle dominates the "
                    + "fused tap")
                XCTAssertLessThan(smooth, raw)
            }
        }
    }

    func test_B03_the_raw_mode_grows_quadratically() {
        // the ToF speckle term: sigma(r) ~ 0.004*r^2 - the
        // ratio sigma(2r)/sigma(r) approaches 4 as r grows
        let s1 = DepthSigmaModel.rangeSigma(
            meters: 3.0, mode: .sceneDepth)
        let s2 = DepthSigmaModel.rangeSigma(
            meters: 6.0, mode: .sceneDepth)
        // 0.004*36+0.003 = 0.147 vs 0.004*9+0.003 = 0.039:
        // the ratio ~3.77 (approaching 4, the floor shrinks it)
        XCTAssertEqual(s2 / s1, 3.77, accuracy: 0.05)
    }

    // MARK: B04 - the incidence model and its void

    func test_B04_incidence_multiplier_grows_to_the_void() {
        // normal incidence: no penalty
        XCTAssertEqual(DepthSigmaModel.incidenceMultiplier(
            thetaDegrees: 0) ?? -1, 1.0, accuracy: 1e-9)
        // 60 degrees: 1/cos(60) = 2
        XCTAssertEqual(DepthSigmaModel.incidenceMultiplier(
            thetaDegrees: 60) ?? -1, 2.0, accuracy: 1e-9)
        // THE VOID: past 80 degrees the model is inapplicable -
        // nil, never an extrapolated number
        XCTAssertNil(DepthSigmaModel.incidenceMultiplier(
            thetaDegrees: 85),
            "past 80deg the sensor drops out - the model must "
            + "report missing, not a sigma")
        XCTAssertNil(DepthSigmaModel.incidenceMultiplier(
            thetaDegrees: -5),
            "a negative angle is a caller bug - the typed nil")
    }

    func test_B04_the_combined_sigma_scales_by_incidence() {
        let s0 = DepthSigmaModel.combinedSigma(
            meters: 2.0, incidenceDegrees: 0, mode: .sceneDepth)
        let s60 = DepthSigmaModel.combinedSigma(
            meters: 2.0, incidenceDegrees: 60,
            mode: .sceneDepth)
        XCTAssertEqual(s60! / s0!, 2.0, accuracy: 1e-9,
            "the incidence multiplies the range sigma exactly")
        XCTAssertNil(DepthSigmaModel.combinedSigma(
            meters: 2.0, incidenceDegrees: 88, mode: .sceneDepth),
            "the void propagates to the combined form")
    }

    // MARK: B13/B14 - the distance and height propagation

    func test_B13_distance_sigma_is_quadrature() {
        let d = MeasurementPropagation.distanceSigma(
            sigmaA: 0.3, sigmaB: 0.4)
        XCTAssertEqual(d, 0.5, accuracy: 1e-12,
            "3-4-5 quadrature: the classic")
    }

    func test_B14_height_sigma_shape() {
        let h = MeasurementPropagation.heightSigma(
            sigmaA: 0.5, sigmaB: 0.5)
        // each vertical: 0.5*0.6=0.3; quadrature: sqrt(0.18)
        XCTAssertEqual(h, (0.18).squareRoot(), accuracy: 1e-12,
            "the vertical fraction enters by square then "
            + "quadrature")
        // full-fraction sanity: the plain quadrature form
        let h0 = MeasurementPropagation.heightSigma(
            sigmaA: 1.0, sigmaB: 1.0, verticalFraction: 1.0)
        XCTAssertEqual(h0, 2.0.squareRoot(), accuracy: 1e-12)
    }

    // MARK: B15 - the angle propagation and its blowup guard

    func test_B15_angle_sigma_delta_method() {
        // a 45-degree angle with equal component sigmas: the
        // linearization gives sigma_theta = sigma / (sqrt(2)*r)
        let s = MeasurementPropagation.angleSigma(
            dxMeters: 1.0, dyMeters: 1.0,
            sigmaHorizontal: 0.01, sigmaVertical: 0.01)
        // denom = 2; gdx = -0.5, gdy = 0.5 -> var = 0.5*1e-4
        XCTAssertEqual(s ?? -1,
            (0.5 * 1e-4).squareRoot(), accuracy: 1e-12)
        // THE GUARD: a near-zero baseline is VOID (the angle is
        // meaningless across a sub-sigma span)
        XCTAssertNil(MeasurementPropagation.angleSigma(
            dxMeters: 1e-6, dyMeters: 1e-6,
            sigmaHorizontal: 0.01, sigmaVertical: 0.01),
            "an angle over a sub-sigma baseline is void")
    }

    // MARK: B16 - the polygon area sigma

    func test_B16_polygon_area_sigma_matches_rectangle() {
        // a 1x1 square with isotropic sigma: the shoelace
        // partials' variance - cross-checked against the
        // inherited rectangle form's shape
        let v: [(x: Double, y: Double)] =
            [(0, 0), (1, 0), (1, 1), (0, 1)]
        let s = MeasurementPropagation.polygonAreaSigma(
            vertices: v, sigmaX: 0.01, sigmaY: 0.01)
        XCTAssertNotNil(s)
        // the shoelace partials on the unit square: dA/dx_i =
        // 0.5*(1 or -1), same for y - 4 vertices x 2 coords:
        // var = 4*(0.5^2)*1e-4*2 = 2e-4 -> sigma ~ 0.01414
        XCTAssertEqual(s ?? -1, (2.0 * 1e-4).squareRoot(),
                       accuracy: 1e-12)
        // the degenerate refusals
        XCTAssertNil(MeasurementPropagation.polygonAreaSigma(
            vertices: [(0, 0), (1, 1)], sigmaX: 0.01,
            sigmaY: 0.01),
            "two vertices do not make a polygon")
    }

    // MARK: B10 - the MAD rejection

    func test_B10_mad_rejects_the_planted_outliers() {
        // 40 clean values ~1.00 +- 0.02, 3 planted at 1.30
        var clean: [Double] = []
        for i in 0..<40 {
            clean.append(1.0 + 0.02 * sin(Double(i)))
        }
        let planted = clean + [1.30, 1.31, 0.70]
        let result = RobustStats.madReject(values: planted)
        XCTAssertNotNil(result)
        XCTAssertEqual(result!.kept.count, 40,
            "the clean sample survives in full")
        XCTAssertEqual(result!.rejected.count, 3,
            "the planted outliers are rejected")
        // THE DEGENERATE: an all-identical sample has MAD 0 -
        // the typed nil (the caller's degenerate handling)
        XCTAssertNil(RobustStats.madReject(
            values: [5, 5, 5, 5]),
            "a zero-MAD sample is degenerate - no fence")
    }

    // MARK: B12 - the plane degeneracy verdicts

    func test_B12_degeneracy_verdicts() {
        let sigma = 0.01
        // OK: a healthy patch
        XCTAssertEqual(PlaneDegeneracy.assess(
            points: [
                Point3(x: 0, y: 0, z: 0),
                Point3(x: 1, y: 0, z: 0),
                Point3(x: 0, y: 1, z: 0),
                Point3(x: 1, y: 1, z: 0),
            ], sigmaClass: sigma), .ok)
        // too few
        XCTAssertEqual(PlaneDegeneracy.assess(
            points: [Point3(x: 0, y: 0, z: 0)], sigmaClass: sigma),
            .tooFewPoints)
        // collinear: three points on a line, healthy extent
        XCTAssertEqual(PlaneDegeneracy.assess(
            points: [
                Point3(x: 0, y: 0, z: 0),
                Point3(x: 0.5, y: 0, z: 0),
                Point3(x: 1.0, y: 0, z: 0),
                Point3(x: 1.5, y: 0, z: 0),
            ], sigmaClass: sigma), .collinear,
            "a line of points defines no plane normal")
        // sub-sigma extent: a 3cm patch with a 1cm sigma class
        XCTAssertEqual(PlaneDegeneracy.assess(
            points: [
                Point3(x: 0, y: 0, z: 0),
                Point3(x: 0.01, y: 0, z: 0),
                Point3(x: 0, y: 0.01, z: 0),
                Point3(x: 0.01, y: 0.01, z: 0),
            ], sigmaClass: 0.01), .extentBelowSigma,
            "a sub-sigma patch's normal is noise")
    }

    // MARK: B08/B09 - the fusion candidates

    func test_B08_median_fuse_resists_outliers() {
        let static1 = [1.00, 1.01, 0.99, 1.30, 1.00, 0.70]
        let fused = FrameFusion.medianFuse(samples: static1,
                                           motion: false)
        // the median over the full window resists BOTH planted
        // outliers (the mean would shift toward them)
        XCTAssertEqual(fused ?? -1, 1.0, accuracy: 0.005)
        // in motion the window shrinks to 3 (the recent
        // frames): the median of the last three
        let moving = FrameFusion.medianFuse(
            samples: static1, motion: true)
        XCTAssertNotNil(moving)
        let last3 = Array(static1.suffix(3))
        XCTAssertEqual(moving ?? -1,
                       last3.sorted()[1], accuracy: 1e-12)
    }

    func test_B09_inverse_variance_fuse_weights_by_sigma() {
        // two independent mode readings: the tighter one wins
        let fused = FrameFusion.inverseVarianceFuse(
            readings: [(value: 1.10, sigma: 0.02),
                       (value: 1.00, sigma: 0.10)])
        // weights 2500 : 100 -> the fused value ~ 1.096
        XCTAssertEqual(fused?.value ?? -1, 1.096,
                       accuracy: 1e-3,
            "the 5x-tighter reading carries 25x the weight")
        // the fused sigma is BETTER than the best input
        XCTAssertLessThan(fused!.sigma, 0.02)
        // the typed refusals
        XCTAssertNil(FrameFusion.inverseVarianceFuse(readings: []),
            "an empty fusion is void")
        XCTAssertNil(FrameFusion.inverseVarianceFuse(
            readings: [(value: 1.0, sigma: 0)]),
            "a non-positive sigma is a caller bug - the nil")
    }

    // MARK: B17 - flatness: noise vs deformation (the candidate
    // classifier's honest boundary)

    func test_B17_flatness_noise_vs_deformation_boundary() {
        // THE CANDIDATE RULE (documented applicability): a
        // patch is DEFORMED when its residual spread exceeds
        // the sigma class the readings carry - below that, the
        // residual is indistinguishable from depth noise (the
        // honest verdict is "flat within noise", never a
        // warped-surface claim)
        let sigma = 0.01
        // a flat patch with sub-sigma residual: flat within
        // noise
        let flat: [Point3] = [
            Point3(x: 0, y: 0, z: 0.002),
            Point3(x: 1, y: 0, z: -0.002),
            Point3(x: 0, y: 1, z: 0.001),
            Point3(x: 1, y: 1, z: -0.001),
        ]
        let flatSpread = Self.residualSpread(flat)
        XCTAssertLessThan(flatSpread, sigma,
            "sub-sigma residual: FLAT WITHIN NOISE")
        // a warped patch: a true 2D BOWL over a grid (z =
        // 0.4*((x-0.5)^2 + (y-0.5)^2)) - no plane contains it;
        // the residual RMS is far above the sigma class
        var warped: [Point3] = []
        for i in 0..<6 {
            for j in 0..<6 {
                let x = Double(i) * 0.2
                let y = Double(j) * 0.2
                let z = 0.4 * ((x - 0.5) * (x - 0.5)
                    + (y - 0.5) * (y - 0.5))
                warped.append(Point3(x: x, y: y, z: z))
            }
        }
        let warpedSpread = Self.residualSpread(warped)
        XCTAssertGreaterThan(warpedSpread, sigma,
            "a multi-sigma bow is a DEFORMATION, not noise "
            + "(spread \(warpedSpread) vs sigma \(sigma))")
    }

    // MARK: B18 - the repeat-measurement stability

    func test_B18_repeat_measurement_stability_converges() {
        // THE STABILITY CONTRACT: a static tap's N readings
        // under a fixed sigma produce a sample whose own sigma
        // converges to the reading sigma - and whose MEAN's
        // standard error shrinks as 1/sqrt(N). THE RED LINE:
        // this is the STATISTICAL convergence of the model, not
        // a device claim - a real device's repeatability rides
        // the B19 CSV (the real-device disclaimer stands).
        func seededGaussians(_ n: Int, sigma: Double,
                             seed: inout UInt64) -> [Double] {
            (0..<n).map { _ in
                seed = seed &* 6364136223846793005
                    &+ 1442695040888963407
                let u = Double((seed >> 11) & 0xFFFFFFFF)
                    / Double(0xFFFFFFFF)
                let v = Double((seed >> 27) & 0xFFFF) / Double(0xFFFF)
                return (-2.0 * log(max(u, 1e-12))).squareRoot()
                    * cos(2 * .pi * v) * sigma
            }
        }
        var seed: UInt64 = 42
        let sigma = 0.01
        // N=16 readings: the sample's spread is within the
        // sigma's expectation band (chi-square tolerance)
        let s16 = seededGaussians(16, sigma: sigma, seed: &seed)
        let mean16 = s16.reduce(0, +) / 16
        let sd16 = (s16.reduce(0) {
            $0 + ($1 - mean16) * ($1 - mean16) } / 15)
            .squareRoot()
        XCTAssertEqual(sd16, sigma, accuracy: 0.5 * sigma,
            "the 16-reading spread converges to the reading "
            + "sigma (chi-square band)")
        // N=64: the mean's standard error is half the N=16 one
        // (1/sqrt(4) - the classic 1/sqrt(N) shrink)
        let s64a = seededGaussians(64, sigma: sigma, seed: &seed)
        let s64b = seededGaussians(64, sigma: sigma, seed: &seed)
        let mA = s64a.reduce(0, +) / 64
        let mB = s64b.reduce(0, +) / 64
        // both means sit within ~3 standard errors of 0
        let se = sigma / 8.0        // sigma/sqrt(64)
        XCTAssertLessThan(abs(mA), 3 * se)
        XCTAssertLessThan(abs(mB), 3 * se)
        // the B08 median-fusion leg pairs with this: the fused
        // central estimate over the 64 sits inside the band too
        let median = FrameFusion.medianFuse(samples: s64a,
                                            motion: false)
        XCTAssertLessThan(abs(median ?? 99), 3 * se,
            "the median fusion converges with the mean's band")
    }

    /// The residual RMS about the best-fit plane (the inherited
    /// LSQ fit's residualRMS - the flatness classifier's input).
    static func residualSpread(_ points: [Point3]) -> Double {
        guard let fit = try? fitPlaneLeastSquares(points)
        else { return .infinity }
        return fit.residualRMS
    }
}
