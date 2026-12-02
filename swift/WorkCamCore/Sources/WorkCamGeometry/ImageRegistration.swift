// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 D03..D13 (EXPERIMENT
// ISOLATION - never auto-included in first release): the
// remediation photo alignment research - feature detection,
// binary descriptors, ratio-filtered matching, RANSAC
// transforms, and the QUALITY GATE that refuses bad alignments.
//
// THE RED LINES (the D queue's own):
//   - NO unclear-license dependencies: everything is
//     self-implemented (a FAST-style corner detector, a
//     BRIEF-style binary descriptor, a seeded DLT) - the
//     algorithms are textbook forms, the code is ours.
//   - NEVER force-align a bad match: the quality gate's verdict
//     (nil) is the OUTPUT - a low-texture or ambiguous scene
//     REFUSES, and the manual alignment UI stays the user's
//     tool.
//   - NEVER touch the original: this module produces TRANSFORM
//     PARAMETERS and derived-derivative DATA; the original
//     photo and its signature are never rewritten (the
//     caller's derivative pipeline owns the copy).
//   - SYNTHETIC GRIDS verify the algorithms; no real-photo
//     precision claim exists here - the real-sample
//     evaluation (D15) is the device/review gate.
//
// The grayscale input: a compact GrayImage (w, h, row-major
// UInt8) - no framework image types (pure math, REAL Windows
// verification over synthetic grids).

import Foundation

// MARK: - the grayscale input

public struct GrayImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public func at(_ x: Int, _ y: Int) -> UInt8? {
        guard x >= 0, y >= 0, x < width, y < height else {
            return nil
        }
        return pixels[y * width + x]
    }

    /// The intensity-clamped gradient magnitude (Sobel) at a
    /// pixel - nil at the border (the detector skips those).
    func sobelMagnitude(x: Int, y: Int) -> Double? {
        guard x > 0, y > 0, x < width - 1, y < height - 1 else {
            return nil
        }
        func v(_ dx: Int, _ dy: Int) -> Double {
            Double(pixels[(y + dy) * width + (x + dx)])
        }
        let gx = -v(-1, -1) + v(1, -1)
            - 2 * v(-1, 0) + 2 * v(1, 0)
            - v(-1, 1) + v(1, 1)
        let gy = -v(-1, -1) - 2 * v(-1, 0) - v(-1, 1)
            + v(1, -1) + 2 * v(1, 0) + v(1, 1)
        return (gx * gx + gy * gy).squareRoot()
    }
}

// MARK: - D03: the corner detection (FAST-style)

public enum CornerDetection {

    /// One detected keypoint.
    public struct Keypoint: Sendable, Equatable {
        public let x: Double
        public let y: Double
        public let response: Double     // the corner score
        public init(x: Double, y: Double, response: Double) {
            self.x = x; self.y = y
            self.response = response
        }
    }

    /// D03: a FAST-9-style corner score at one pixel: 9+ of
    /// the 16 Bresenham-circle neighbors are all brighter or
    /// all darker than the center by a threshold. The response
    /// is the count (9..16) - the caller sorts by it.
    static func fast9Score(image: GrayImage,
                           x: Int, y: Int,
                           threshold: UInt8) -> Int? {
        // the 16-point circle (radius 3) offsets
        let circle: [(Int, Int)] = [
            (0, -3), (1, -3), (2, -2), (3, -1), (3, 0), (3, 1),
            (2, 2), (1, 3), (0, 3), (-1, 3), (-2, 2), (-3, 1),
            (-3, 0), (-3, -1), (-2, -2), (-1, -3),
        ]
        guard let c = image.at(x, y) else { return nil }
        // the four compass points first (the FAST short-cut)
        let compass = [circle[0], circle[4], circle[8], circle[12]]
        var bright = 0
        var dark = 0
        for (dx, dy) in compass {
            guard let n = image.at(x + dx, y + dy) else {
                return nil
            }
            if n > c &+ threshold { bright += 1 }
            else if n < c &- threshold { dark += 1 }
        }
        guard bright >= 3 || dark >= 3 else { return nil }
        // the full circle
        var fullBright = 0
        var fullDark = 0
        for (dx, dy) in circle {
            guard let n = image.at(x + dx, y + dy) else {
                return nil
            }
            if n > c &+ threshold { fullBright += 1 }
            else if n < c &- threshold { fullDark += 1 }
        }
        if fullBright >= 9 { return fullBright }
        if fullDark >= 9 { return fullDark }
        return nil
    }

    /// D03+D12: detect the keypoints, non-max-suppress by
    /// score within a radius, cap the count (the strongest N).
    /// THE LOW-TEXTURE SIGNAL: the caller reads the RAW count
    /// before the cap - a scene with few corners REFUSES (D12).
    public static func detect(
            image: GrayImage,
            threshold: UInt8 = 20,
            suppressRadius: Int = 4,
            maxKeypoints: Int = 300)
            -> (keypoints: [Keypoint], rawCount: Int) {
        var candidates: [Keypoint] = []
        for y in 3..<(image.height - 3) {
            for x in 3..<(image.width - 3) {
                if let score = fast9Score(image: image, x: x,
                                          y: y,
                                          threshold: threshold) {
                    candidates.append(Keypoint(
                        x: Double(x), y: Double(y),
                        response: Double(score)))
                }
            }
        }
        let rawCount = candidates.count
        // non-max suppression by score within the radius
        let sorted = candidates.sorted {
            $0.response > $1.response }
        var kept: [Keypoint] = []
        for k in sorted {
            let tooClose = kept.contains { existing in
                abs(existing.x - k.x) < Double(suppressRadius)
                    && abs(existing.y - k.y) < Double(suppressRadius)
            }
            if !tooClose {
                kept.append(k)
                if kept.count >= maxKeypoints { break }
            }
        }
        return (kept, rawCount)
    }
}

// MARK: - D11: the illumination normalization

public enum Illumination {

    /// D11: the per-image mean/variance normalization (the
    /// classic illumination-invariant preprocessing before
    /// descriptor matching - global, cheap, no structural
    /// assumption; a LOCAL normalization is the next candidate
    /// if the synthetic evaluation shows global is not enough).
    public static func normalize(_ image: GrayImage)
            -> GrayImage {
        let n = Double(image.pixels.count)
        let mean = image.pixels.reduce(0) {
            $0 + Double($1) } / n
        let variance = image.pixels.reduce(0.0) {
            $0 + (Double($1) - mean) * (Double($1) - mean) } / n
        let sigma = max(variance.squareRoot(), 1.0)
        let out = image.pixels.map { p -> UInt8 in
            let z = (Double(p) - mean) / sigma
            let scaled = 128.0 + 40.0 * z
            return UInt8(max(0, min(255, scaled)))
        }
        return GrayImage(width: image.width,
                         height: image.height, pixels: out)
    }
}

// MARK: - D04: the binary descriptor (BRIEF-style)

public enum BinaryDescriptor {

    public static let bitCount = 256       // 32 bytes

    /// The deterministic test-pair offsets (seeded - the same
    /// pairs for every image, the descriptor's contract).
    static let testPairs: [(Int, Int)] = {
        var pairs: [(Int, Int)] = []
        var seed: UInt64 = 0x243F6A8885A308D3
        for _ in 0..<bitCount {
            seed = seed &* 6364136223846793005
                &+ 1442695040888963407
            let a = Int((seed >> 33) % 15) - 7
            let b = Int((seed >> 47) % 15) - 7
            let c = Int((seed >> 19) % 15) - 7
            let d = Int((seed >> 9) % 15) - 7
            pairs.append((a + c * 0, b + d * 0))
            pairs[pairs.count - 1] = (a * 2 + c, b * 2 + d)
        }
        return pairs
    }()

    /// D04: compute the 256-bit descriptor at a keypoint: bit i
    /// = smooth(I(p) < I(q)) over the deterministic pair - the
    /// smoothed 3x3 box form (the noise robustness the raw
    /// pairwise comparison lacks). nil at the border.
    public static func compute(image: GrayImage,
                               at x: Double, y: Double)
            -> UInt32Array256? {
        let cx = Int(x.rounded())
        let cy = Int(y.rounded())
        // THE PAIRS REACH ±21 (a,b,c in [-7,7] combined as
        // a*2+c) plus the 3x3 box's own ±1: the border guard is
        // ±23 - found as an index-out-of-range crash by the
        // first pipeline run over the 96px synthetic grid.
        let margin = 23
        guard cx >= margin, cy >= margin,
              cx < image.width - margin,
              cy < image.height - margin else {
            return nil
        }
        func smoothed(_ px: Int, _ py: Int) -> Double {
            var sum = 0.0
            for dy in -1...1 {
                for dx in -1...1 {
                    sum += Double(
                        image.pixels[(py + dy) * image.width
                                     + (px + dx)])
                }
            }
            return sum / 9.0
        }
        var bits = UInt32Array256()
        for (i, pair) in testPairs.enumerated() {
            // the pair's two sample points around the center
            let p = smoothed(cx + pair.0, cy + pair.1)
            let q = smoothed(cx - pair.0, cy - pair.1)
            if p < q {
                bits.setBit(i)
            }
        }
        return bits
    }
}

/// A 256-bit descriptor value (the storage + the Hamming
/// distance).
public struct UInt32Array256: Sendable, Equatable {
    // 256 bits = 8 x UInt32
    var words: [UInt32] = [0, 0, 0, 0, 0, 0, 0, 0]

    public init() {}

    public mutating func setBit(_ i: Int) {
        words[i / 32] |= (1 << UInt32(i % 32))
    }

    public func hamming(_ other: UInt32Array256) -> Int {
        var distance = 0
        for w in 0..<8 {
            distance += (words[w] ^ other.words[w])
                .nonzeroBitCount
        }
        return distance
    }
}

// MARK: - D05/D06: the matching with the ratio + mutual checks

public enum DescriptorMatching {

    public struct Match: Sendable, Equatable {
        public let queryIndex: Int
        public let trainIndex: Int
        public let distance: Int
        public let ratio: Double      // best / second-best
    }

    /// D05+D06: match with BOTH gates - Lowe's ratio (best /
    /// second-best < 0.8: the ambiguous corner REFUSES - D06)
    /// and the mutual-best check (a must be b's best too -
    /// the one-way match's classic repeatability hole).
    public static func match(
            query: [UInt32Array256],
            train: [UInt32Array256],
            ratioThreshold: Double = 0.8)
            -> [Match] {
        var result: [Match] = []
        for (qi, q) in query.enumerated() {
            var best = Int.max
            var second = Int.max
            var bestIndex = -1
            for (ti, t) in train.enumerated() {
                let d = q.hamming(t)
                if d < best {
                    second = best
                    best = d
                    bestIndex = ti
                } else if d < second {
                    second = d
                }
            }
            guard bestIndex >= 0, second < Int.max else {
                continue
            }
            let ratio = Double(best) / Double(max(second, 1))
            guard ratio < ratioThreshold else { continue }
            // the mutual check: q must be train[best]'s best too
            let target = train[bestIndex]
            var tBest = Int.max
            var tBestIndex = -1
            for (qi2, q2) in query.enumerated() {
                let d = q2.hamming(target)
                if d < tBest {
                    tBest = d
                    tBestIndex = qi2
                }
            }
            guard tBestIndex == qi else { continue }
            result.append(Match(queryIndex: qi,
                                trainIndex: bestIndex,
                                distance: best,
                                ratio: ratio))
        }
        return result
    }
}

// MARK: - D07/D08/D09: the RANSAC transform estimation

public enum TransformEstimation {

    public struct PointPair: Sendable, Equatable {
        public let from: (x: Double, y: Double)
        public let to: (x: Double, y: Double)
        public init(from: (Double, Double),
                   to: (Double, Double)) {
            self.from = from
            self.to = to
        }

        // manual Equatable (the tuples do not synthesize)
        public static func == (lhs: PointPair,
                               rhs: PointPair) -> Bool {
            lhs.from.x == rhs.from.x
                && lhs.from.y == rhs.from.y
                && lhs.to.x == rhs.to.x
                && lhs.to.y == rhs.to.y
        }
    }

    /// The 2x3 affine transform (D08) in row-major order:
    /// [a b tx; c d ty].
    public struct Affine: Sendable, Equatable {
        public let a: Double, b: Double, tx: Double
        public let c: Double, d: Double, ty: Double

        public init(a: Double, b: Double, tx: Double,
                    c: Double, d: Double, ty: Double) {
            self.a = a; self.b = b; self.tx = tx
            self.c = c; self.d = d; self.ty = ty
        }

        public func apply(_ x: Double, _ y: Double)
                -> (Double, Double) {
            (a * x + b * y + tx, c * x + d * y + ty)
        }

        /// The affine from 3 correspondences (the closed form).
        public static func fromThree(
                _ pairs: [PointPair]) -> Affine? {
            guard pairs.count == 3 else { return nil }
            // solve the 6x6 (two independent 3x3 systems)
            let m = [[pairs[0].from.x, pairs[0].from.y, 1],
                     [pairs[1].from.x, pairs[1].from.y, 1],
                     [pairs[2].from.x, pairs[2].from.y, 1]]
            guard let sx = solve3(m, [
                        pairs[0].to.x, pairs[1].to.x,
                        pairs[2].to.x]),
                  let sy = solve3(m, [
                        pairs[0].to.y, pairs[1].to.y,
                        pairs[2].to.y]) else {
                return nil
            }
            return Affine(a: sx[0], b: sx[1], tx: sx[2],
                          c: sy[0], d: sy[1], ty: sy[2])
        }
    }

    /// D09: the 3x3 homography (row-major). The 4-point DLT
    /// without normalization (the synthetic evaluation's
    /// scales are controlled; the next candidate adds the
    /// Hartley normalization if real samples need it).
    public struct Homography: Sendable, Equatable {
        public let h: [Double]     // 9 values, row-major

        public init(h: [Double]) { self.h = h }

        public func apply(_ x: Double, _ y: Double)
                -> (Double, Double) {
            let w = h[6] * x + h[7] * y + h[8]
            guard abs(w) > 1e-12 else {
                return (.nan, .nan)
            }
            return ((h[0] * x + h[1] * y + h[2]) / w,
                    (h[3] * x + h[4] * y + h[5]) / w)
        }

        /// The homography from 4 correspondences (the direct
        /// linear transform's minimal form).
        public static func fromFour(
                _ pairs: [PointPair]) -> Homography? {
            guard pairs.count == 4 else { return nil }
            // the 8x8 system: each pair gives 2 rows
            var A: [[Double]] = []
            var b: [Double] = []
            for p in pairs {
                let (x, y) = p.from
                let (u, v) = p.to
                A.append([x, y, 1, 0, 0, 0,
                          -u * x, -u * y])
                b.append(u)
                A.append([0, 0, 0, x, y, 1,
                          -v * x, -v * y])
                b.append(v)
            }
            guard let h8 = solve8(A, b) else { return nil }
            return Homography(h: [h8[0], h8[1], h8[2],
                                  h8[3], h8[4], h8[5],
                                  h8[6], h8[7], 1.0])
        }
    }

    /// D07: the RANSAC affine - the robust estimate that
    /// survives the mismatches the descriptor gates let
    /// through. Deterministic (seeded) - reproducible
    /// research runs.
    public static func ransacAffine(
            pairs: [PointPair],
            tolerance: Double = 2.0,
            maxIterations: Int = 200,
            seed: UInt64 = 0xDEADBEEF)
            -> (affine: Affine, inliers: [PointPair],
                inlierRatio: Double)? {
        guard pairs.count >= 6 else { return nil }
        var rng = seed
        func next() -> Int {
            rng = rng &* 6364136223846793005
                &+ 1442695040888963407
            return Int((rng >> 33) % UInt64(pairs.count))
        }
        var bestInliers: [PointPair] = []
        var bestModel: Affine?
        for _ in 0..<maxIterations {
            // 3 distinct samples
            var sample: [PointPair] = []
            while sample.count < 3 {
                let candidate = pairs[next()]
                if !sample.contains(candidate) {
                    sample.append(candidate)
                }
            }
            guard let model = Affine.fromThree(sample) else {
                continue
            }
            let inliers = pairs.filter { p in
                let (px, py) = model.apply(p.from.x, p.from.y)
                let dx = px - p.to.x
                let dy = py - p.to.y
                return (dx * dx + dy * dy).squareRoot()
                    <= tolerance
            }
            if inliers.count > bestInliers.count {
                bestInliers = inliers
                bestModel = model
            }
        }
        guard let model = bestModel,
              bestInliers.count >= 3 else { return nil }
        // the refit over the consensus (the least-squares
        // affine over the inliers - the RANSAC's final step)
        let refit = leastSquaresAffine(bestInliers) ?? model
        return (refit, bestInliers,
                Double(bestInliers.count) / Double(pairs.count))
    }

    /// The least-squares affine over n pairs (the normal
    /// equations of the 6-parameter system).
    public static func leastSquaresAffine(
            _ pairs: [PointPair]) -> Affine? {
        guard pairs.count >= 3 else { return nil }
        // accumulate the 3x3 normal equations twice (x and y)
        var S: [[Double]] = [[0, 0, 0], [0, 0, 0], [0, 0, 0]]
        var bx = [0.0, 0.0, 0.0]
        var by = [0.0, 0.0, 0.0]
        for p in pairs {
            let f: [Double] = [p.from.x, p.from.y, 1]
            for r in 0..<3 {
                for c in 0..<3 {
                    S[r][c] += f[r] * f[c]
                }
                bx[r] += f[r] * p.to.x
                by[r] += f[r] * p.to.y
            }
        }
        guard let sx = solve3(S, bx), let sy = solve3(S, by)
        else { return nil }
        return Affine(a: sx[0], b: sx[1], tx: sx[2],
                      c: sy[0], d: sy[1], ty: sy[2])
    }

    // MARK: - the linear solves

    static func solve3(_ a: [[Double]], _ b: [Double])
            -> [Double]? {
        var m = a, v = b
        for col in 0..<3 {
            var pivot = col
            var best = abs(m[col][col])
            for r in (col + 1)..<3 where abs(m[r][col]) > best {
                best = abs(m[r][col]); pivot = r
            }
            guard best > 1e-12 else { return nil }
            if pivot != col {
                m.swapAt(pivot, col); v.swapAt(pivot, col)
            }
            for r in (col + 1)..<3 {
                let f = m[r][col] / m[col][col]
                for c in col..<3 {
                    m[r][c] -= f * m[col][c]
                }
                v[r] -= f * v[col]
            }
        }
        var x = [Double](repeating: 0, count: 3)
        for r in stride(from: 2, through: 0, by: -1) {
            var acc = v[r]
            for c in (r + 1)..<3 {
                acc -= m[r][c] * x[c]
            }
            x[r] = acc / m[r][r]
        }
        return x
    }

    static func solve8(_ a: [[Double]], _ b: [Double])
            -> [Double]? {
        let n = 8
        var m = a
        var v = b
        for col in 0..<n {
            var pivot = col
            var best = abs(m[col][col])
            for r in (col + 1)..<n
                    where abs(m[r][col]) > best {
                best = abs(m[r][col]); pivot = r
            }
            guard best > 1e-12 else { return nil }
            if pivot != col {
                m.swapAt(pivot, col); v.swapAt(pivot, col)
            }
            for r in (col + 1)..<n {
                let f = m[r][col] / m[col][col]
                for c in col..<n {
                    m[r][c] -= f * m[col][c]
                }
                v[r] -= f * v[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for r in stride(from: n - 1, through: 0, by: -1) {
            var acc = v[r]
            for c in (r + 1)..<n {
                acc -= m[r][c] * x[c]
            }
            x[r] = acc / m[r][r]
        }
        return x
    }
}

// MARK: - D13: the alignment quality gate

public enum AlignmentQuality {

    public struct Verdict: Sendable, Equatable {
        public let accepted: Bool
        public let inlierRatio: Double
        public let residualRMS: Double
        public let reasons: [String]
    }

    /// D13 (THE NEVER-FORCE-ALIGN GATE): the thresholds a
    /// candidate alignment must clear. Each threshold's
    /// rationale is the reason string it produces - the UI
    /// shows exactly WHY the alignment refused.
    public static func assess(
            matchCount: Int,
            inlierRatio: Double,
            inliers: [TransformEstimation.PointPair],
            transform: TransformEstimation.Affine)
            -> Verdict {
        var reasons: [String] = []
        // the minimum inliers (below 8 the affine is
        // underdetermined by noise)
        if inliers.count < 8 {
            reasons.append("Too few inlier matches "
                + "(\(inliers.count)) - at least 8 are needed to "
                + "trust an alignment")
        }
        // the consensus ratio (below 50% the matches disagree -
        // the scene is likely ambiguous or the descriptor gate
        // leaked)
        if inlierRatio < 0.5 {
            reasons.append(String(format:
                "Only %.0f%% of matches agree - the scene is "
                + "ambiguous or repetitive", inlierRatio * 100))
        }
        // the residual RMS (above 1.5px the transform does not
        // explain the matches - a poor model or non-planar
        // content)
        var sum = 0.0
        for p in inliers {
            let (px, py) = transform.apply(p.from.x, p.from.y)
            let dx = px - p.to.x
            let dy = py - p.to.y
            sum += dx * dx + dy * dy
        }
        let rms = inliers.isEmpty
            ? .infinity
            : (sum / Double(inliers.count)).squareRoot()
        if rms > 1.5 {
            reasons.append(String(format:
                "The alignment residual is %.1f px - too rough "
                + "for a trustworthy comparison", rms))
        }
        // the coverage (D12's low-texture refusal at the
        // pipeline level): the inliers must SPREAD - a tight
        // cluster verifies one spot, not the frame
        if inliers.count >= 4 {
            var minX = Double.greatestFiniteMagnitude
            var maxX = -Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude
            var maxY = -Double.greatestFiniteMagnitude
            for p in inliers {
                minX = min(minX, p.from.x)
                maxX = max(maxX, p.from.x)
                minY = min(minY, p.from.y)
                maxY = max(maxY, p.from.y)
            }
            // the honest candidate: the spread must exceed 5%
            // of the assumed 480px working frame in BOTH axes
            if maxX - minX < 24 || maxY - minY < 24 {
                reasons.append(
                    "The confident matches cluster in one spot - "
                    + "the rest of the frame is unverified")
            }
        }
        return Verdict(
            accepted: reasons.isEmpty,
            inlierRatio: inlierRatio,
            residualRMS: rms,
            reasons: reasons)
    }
}
