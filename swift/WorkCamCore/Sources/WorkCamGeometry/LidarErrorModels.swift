// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 B02..B17: the LiDAR
// measurement UNCERTAINTY layer - the error models the
// MeasurementCore math sits on. Pure math: REAL Windows
// verification. The algorithm geometry (distance/area/plane
// fitting/RANSAC) is INHERITED - this file adds what was
// missing: where the SIGMA comes from, how it propagates, and
// when the estimates degenerate.
//
// THE RED LINES (the B queue's own):
//   - Every model documents its ASSUMPTIONS and APPLICABILITY;
//     the coefficients are CANDIDATE defaults, NOT calibrated
//     device constants.
//   - NO millimeter/centimeter precision claims: without a real
//     device calibration the numbers are MODEL INTERVALS, never
//     certified accuracy. The CalibrationProfile (inherited)
//     is the ONLY place a real calibration can enter.
//   - The three ARKit depth modes (Raycast / Scene Depth /
//     Smoothed Scene Depth) are kept DISTINCT: each model names
//     the mode it serves - never a single blended "LiDAR
//     precision" number.

import Foundation

// MARK: - B02: the depth error source taxonomy

/// The independent depth-uncertainty sources, classified.
/// Each case's documentation IS the model's applicability
/// statement (the B queue's red line).
public enum DepthErrorSource: String, Sendable, CaseIterable {
    /// Shot noise / speckle: scales with the square of range
    /// for ToF phase wrapping (the dominant term past ~3m on
    /// the scanner mode). Assumption: a direct-return ToF
    /// sensor; multi-path scenes inflate this term.
    case rangeSquaredNoise
    /// Angular quantization: the ray's angular step maps to an
    /// arc-length error ~ r * d(theta) - dominant for edge
    /// points at long range. Assumption: fixed FOV grid.
    case angularQuantization
    /// Incidence-angle spread (B04's model): energy per unit
    /// surface drops as cos(theta), the return SNR drops with
    /// it, the depth variance grows ~ 1/cos²(theta).
    /// Assumption: a Lambertian-ish diffuse surface; mirrors
    /// and dark absorbers break it (both produce dropouts,
    /// not smooth degradation - detected separately).
    case incidenceAngleSpread
    /// Multi-path / mixed-pixel returns at depth edges: the
    /// reported depth is a BLEND of fore and back surfaces.
    /// This source is NOT smooth - it produces outlier clusters
    /// that B10's statistical rejection and B06's edge
    /// detection exist to catch.
    case mixedPixelEdges
    /// The smoothing pass's own latency: Smoothed Scene Depth
    /// trades temporal stability for a motion-induced bias
    /// when the device moves during the window. Applies ONLY
    /// to the smoothed mode - the raw modes do not carry it.
    case smoothingLatencyBias

    public var affectsSmoothedOnly: Bool {
        self == .smoothingLatencyBias
    }
}

// MARK: - B03/B04: the range + incidence sigma models

public enum DepthSigmaModel {

    /// B03: the range-dependent depth sigma (1-sigma, meters)
    /// for ONE mode - never blended. The candidate coefficients:
    ///   - raycast: the API ray's fused estimate (lower variance
    ///     at the tap point, but the anchor is feature-dependent
    ///     - the model interval is honest about it)
    ///   - sceneDepth: the raw per-pixel frame (the speckle +
    ///     quantization terms dominate)
    ///   - smoothedSceneDepth: the temporal filter's output (the
    ///     range terms shrink, B02's latency bias enters - a
    ///     motion-aware candidate)
    ///
    /// APPLICABILITY: the coefficients are CANDIDATE defaults
    /// from the sensor family's physics - a REAL calibration
    /// (B19's CSV + the inherited CalibrationProfile) is the
    /// only way they become device numbers. The models are
    /// comparative (which mode to trust at which range), never
    /// certified accuracy.
    public static func rangeSigma(
            meters: Double,
            mode: DepthMode) -> Double {
        switch mode {
        case .raycast:
            // fused: the systematic term dominates near, the
            // fusion's feature anchor adds a mild range growth
            return 0.005 + 0.002 * meters
        case .sceneDepth:
            // speckle ~ r^2 (the ToF family's phase noise) + a
            // fixed quantization floor
            let speckle = 0.004 * meters * meters
            return max(0.006, speckle + 0.003)
        case .smoothedSceneDepth:
            // the temporal filter shrinks the random terms
            // (candidate: 40% of the raw frame's sigma)
            let raw = 0.004 * meters * meters + 0.003
            return max(0.005, 0.4 * raw)
        }
    }

    /// B04: the incidence-angle multiplier. A surface tilted
    /// theta from the ray's axis returns less energy per unit
    /// area (Lambertian ~ cos(theta)); the variance grows as
    /// the inverse square of the returned SNR factor:
    /// sigma(theta) = sigma(0) / cos(theta), theta in [0, 80deg].
    ///
    /// ASSUMPTIONS: diffuse return; theta measured from the
    /// ray's axis (the dot product of the ray direction and the
    /// surface normal); past ~80 degrees the model is VOID -
    /// real sensors drop out rather than degrade smoothly (the
    /// caller must treat >80deg as a MISSING reading, never an
    /// extrapolated sigma).
    public static func incidenceMultiplier(
            thetaDegrees: Double) -> Double? {
        guard thetaDegrees >= 0, thetaDegrees <= 80 else {
            return nil      // the void: honest nil, no sigma
        }
        let radians = thetaDegrees * .pi / 180
        let cos = Foundation.cos(radians)
        guard cos > 0.15 else { return nil }
        return 1.0 / cos
    }

    /// The combined depth sigma for one reading: the mode's
    /// range sigma scaled by the incidence multiplier. nil =
    /// the reading is in the void (incidence past the model's
    /// applicability) - the caller reports it missing, never
    /// fabricates a number.
    public static func combinedSigma(
            meters: Double,
            incidenceDegrees: Double,
            mode: DepthMode) -> Double? {
        guard let m = incidenceMultiplier(
                thetaDegrees: incidenceDegrees) else {
            return nil
        }
        return rangeSigma(meters: meters, mode: mode) * m
    }
}

/// The three ARKit depth modes - kept DISTINCT everywhere (the
/// B queue's red line: never a blended precision number).
public enum DepthMode: String, Sendable, CaseIterable {
    case raycast
    case sceneDepth
    case smoothedSceneDepth
}

// MARK: - B13..B16: the uncertainty propagation

public enum MeasurementPropagation {

    /// B13: the distance sigma between two points from their
    /// per-point depth sigmas (the horizontal components carry
    /// a fraction of the depth sigma - candidate: the angular
    /// grid maps depth uncertainty into lateral uncertainty at
    /// long range; the inherited simple form covers the
    /// isotropic case).
    public static func distanceSigma(
            sigmaA: Double, sigmaB: Double) -> Double {
        // quadrature: independent point errors
        (sigmaA * sigmaA + sigmaB * sigmaB).squareRoot()
    }

    /// B14: the HEIGHT (vertical delta) sigma. The vertical
    /// component of each point's error is a fraction of its
    /// depth sigma (candidate: 60% - the depth axis is largely
    /// along the ray, the vertical shares the scene's
    /// elevation structure). A REAL calibration replaces the
    /// fraction; the model's job is the SHAPE (quadrature of
    /// the two points' vertical fractions).
    public static func heightSigma(
            sigmaA: Double, sigmaB: Double,
            verticalFraction: Double = 0.6) -> Double {
        let va = sigmaA * verticalFraction
        let vb = sigmaB * verticalFraction
        return (va * va + vb * vb).squareRoot()
    }

    /// B15: the ANGLE sigma by the delta method: for an angle
    /// atan2(dy, dx) between two points, the sigma propagates
    /// from the horizontal and vertical component sigmas.
    /// Returns radians. The candidate assumes the two points'
    /// errors independent; small-angle regimes near
    /// dx -> 0 blow up - the guard returns nil there (an angle
    /// measured across a near-zero baseline is VOID).
    public static func angleSigma(
            dxMeters: Double, dyMeters: Double,
            sigmaHorizontal: Double,
            sigmaVertical: Double) -> Double? {
        let denom = dxMeters * dxMeters + dyMeters * dyMeters
        guard denom > 1e-9 else { return nil }
        // d(theta)/d(dx) = -dy / denom; d(theta)/d(dy) = dx /
        // denom - the standard linearization
        let gdx = -dyMeters / denom
        let gdy = dxMeters / denom
        let var2 = gdx * gdx * sigmaHorizontal * sigmaHorizontal
            + gdy * gdy * sigmaVertical * sigmaVertical
        return var2.squareRoot()
    }

    /// B16: the AREA sigma from the polygon's edge sigmas (the
    /// inherited propagateAreaSigma covers the rectangle case;
    /// this generalizes to the shoelace form for n vertices):
    /// sigma_A = sqrt(sum over edges of (dA/d(edge))^2 *
    /// sigma_edge^2) with the shoelace partials. The vertices'
    /// sigma enters per-coordinate (independent x/y).
    public static func polygonAreaSigma(
            vertices: [(x: Double, y: Double)],
            sigmaX: Double, sigmaY: Double) -> Double? {
        let n = vertices.count
        guard n >= 3 else { return nil }
        // shoelace: A = 0.5 * sum (x_i * y_{i+1} - x_{i+1} *
        // y_i); the partials per vertex coordinate are linear
        // in the neighbors - build the variance by accumulation
        var variance = 0.0
        for i in 0..<n {
            let j = (i + 1) % n
            let k = (n + i - 1) % n
            // dA/dx_i = 0.5 * (y_{i+1} - y_{i-1})
            // dA/dy_i = 0.5 * (x_{i-1} - x_{i+1})
            let dAdx = 0.5 * (vertices[j].y - vertices[k].y)
            let dAdy = 0.5 * (vertices[k].x - vertices[j].x)
            variance += dAdx * dAdx * sigmaX * sigmaX
                + dAdy * dAdy * sigmaY * sigmaY
        }
        return variance.squareRoot()
    }
}

// MARK: - B10: the statistical outlier rejection

public enum RobustStats {

    /// B10: the MAD (median absolute deviation) fence - the
    /// robust z-score that survives the outlier contamination
    /// a mean/std fence does not. Points whose |x - median| /
    /// (1.4826 * MAD) exceeds the threshold are REJECTED.
    /// Returns nil when MAD is zero (a degenerate sample: all
    /// identical values - the caller's degenerate handling).
    public static func madReject(
            values: [Double],
            zThreshold: Double = 3.5)
            -> (kept: [Double], rejected: [Double])? {
        guard values.count >= 3 else { return nil }
        let sorted = values.sorted()
        let median = sorted[values.count / 2]
        let absDevs = values.map {
            abs($0 - median) }.sorted()
        let mad = absDevs[absDevs.count / 2]
        guard mad > 0 else { return nil }
        let scale = 1.4826 * mad
        var kept: [Double] = []
        var rejected: [Double] = []
        for v in values {
            let robustZ = abs(v - median) / scale
            if robustZ > zThreshold {
                rejected.append(v)
            } else {
                kept.append(v)
            }
        }
        return (kept, rejected)
    }
}

// MARK: - B12: the plane-fit degeneration verdicts

public enum PlaneDegeneracy {

    /// B12: the fit's degeneration verdicts - the conditions
    /// under which the PlaneFit's numbers STOP meaning
    /// anything. Each verdict is the honest refusal, never a
    /// silently-wrong estimate.
    public enum Verdict: String, Sendable, Equatable {
        case ok
        /// Too few points to define a plane (3 is the bare
        /// minimum; 4+ for any residual to exist).
        case tooFewPoints
        /// The points are (near-)COLLINEAR: the cross product's
        /// magnitude collapses; a "plane" through them is
        /// arbitrary - the normal is void.
        case collinear
        /// The spread is planar but the EXTENT is tiny relative
        /// to the sigma (a sub-sigma patch: the fitted normal is
        /// noise). APPLICABILITY: extent < 4x the sigma class.
        case extentBelowSigma
    }

    /// The degeneracy check. The caller passes the points and
    /// the sigma class the fit's inputs carry (the mode's range
    /// sigma - the same DepthSigmaModel the readings came
    /// through).
    public static func assess(
            points: [Point3],
            sigmaClass: Double) -> Verdict {
        guard points.count >= 3 else { return .tooFewPoints }
        // the collinearity probe: the SVD-free form - the
        // largest spread direction vs the second (the cross
        // product of the two centred edge vectors)
        let n = points.count
        var centroid = Point3(x: 0, y: 0, z: 0)
        for p in points {
            centroid = Point3(x: centroid.x + p.x / Double(n),
                              y: centroid.y + p.y / Double(n),
                              z: centroid.z + p.z / Double(n))
        }
        // the maximal cross-product magnitude over centred
        // point triples (an O(n) approximation: the first,
        // mid, and farthest-from-line points)
        let a = points[0]
        let mid = points[n / 2]
        let v1 = Point3(x: mid.x - a.x, y: mid.y - a.y,
                        z: mid.z - a.z)
        var farthest = points[1]
        var bestD2 = -1.0
        for p in points.dropFirst() {
            let d2 = (p.x - a.x) * (p.x - a.x)
                + (p.y - a.y) * (p.y - a.y)
                + (p.z - a.z) * (p.z - a.z)
            if d2 > bestD2 { bestD2 = d2; farthest = p }
        }
        let v2 = Point3(x: farthest.x - a.x,
                        y: farthest.y - a.y,
                        z: farthest.z - a.z)
        let cross = Point3(
            x: v1.y * v2.z - v1.z * v2.y,
            y: v1.z * v2.x - v1.x * v2.z,
            z: v1.x * v2.y - v1.y * v2.x)
        let crossMag = (cross.x * cross.x + cross.y * cross.y
                        + cross.z * cross.z).squareRoot()
        // the extent: the max pairwise spread of the sample
        // (approximated by the two anchors above)
        let extent = bestD2.squareRoot()
        // APPLICABILITY (the model's honesty): the cross product
        // scales as extent^2 - a "near-collinear" sample has
        // crossMag << extent^2. The candidate ratio: below 1%
        // of extent^2 is collinear; the extent itself must
        // exceed 4x the sigma class for the normal to mean
        // anything.
        if extent < 4 * sigmaClass {
            return .extentBelowSigma
        }
        if crossMag < 0.01 * extent * extent {
            return .collinear
        }
        return .ok
    }
}

// MARK: - B08/B09: the multi-frame fusion candidates

public enum FrameFusion {

    /// B08: the recursive MEDIAN-of-N filter - the robust
    /// central estimator over the last N frames' depths at one
    /// tap (resists the mixed-pixel outliers; the arithmetic
    /// mean does not). APPLICABILITY: static scenes - the
    /// smoothed-mode latency bias (B02) grows with the window
    /// when the device moves; the caller supplies the motion
    /// flag and the window shrinks accordingly.
    public static func medianFuse(
            samples: [Double],
            motion: Bool) -> Double? {
        guard !samples.isEmpty else { return nil }
        let window = motion ? min(samples.count, 3)
                           : samples.count
        let recent = samples.suffix(window)
        let sorted = recent.sorted()
        let n = sorted.count
        if n % 2 == 1 { return sorted[n / 2] }
        return 0.5 * (sorted[n / 2 - 1] + sorted[n / 2])
    }

    /// B09: the inverse-variance weighted fusion of INDEPENDENT
    /// readings (e.g. the three modes' estimates at one tap).
    /// The weights are the sigmas' inverse squares; the fused
    /// sigma is the harmonic form. APPLICABILITY: the readings
    /// must be INDEPENDENT estimates of the SAME true depth -
    /// the raw and smoothed frames are NOT independent (the
    /// smoothed one is built FROM the raw one); the honest use
    /// is fusing across MODES at one tap, never frames within
    /// a mode. A non-positive sigma is the typed refusal.
    public static func inverseVarianceFuse(
            readings: [(value: Double, sigma: Double)])
            -> (value: Double, sigma: Double)? {
        guard !readings.isEmpty else { return nil }
        var weightSum = 0.0
        var weightedSum = 0.0
        for r in readings {
            guard r.sigma > 0 else { return nil }
            let w = 1.0 / (r.sigma * r.sigma)
            weightSum += w
            weightedSum += w * r.value
        }
        guard weightSum > 0 else { return nil }
        return (weightedSum / weightSum,
                1.0 / weightSum.squareRoot())
    }
}
