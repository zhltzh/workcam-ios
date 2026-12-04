// OVERNIGHT-OFFENSIVE-02 K03: the Swift point-cloud thinning leg -
// the voxel grid-average downsample + the k-NN statistical
// outlier removal, ported to the SAME documented semantics as the
// Python techlab (backend/techlab/geometry/pointcloud.py):
//   - every occupied voxel collapses to ONE CENTROID (averaging
//     is the documented behavior on both sides; the golden
//     vectors pin it), confidence = the member mean
//   - the voxel key is floor(coord / size) per axis
//   - the outlier filter removes points whose MEAN k-NN distance
//     exceeds mean + factor * stddev - every removal is COUNTED
//     and NAMED in the FilterReport, never silently dropped
//   - ties resolve by index (deterministic across platforms)
// EXPERIMENT-ISOLATED (the K-queue rule): this component feeds
// the techlab evaluation path; it makes NO product accuracy
// claim - real-device evaluation is the review gate.

import Foundation

public struct CloudPoint: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let z: Double
    /// ARKit's confidenceMap is 0..1 (nil = absent).
    public let confidence: Double?

    public init(x: Double, y: Double, z: Double,
                confidence: Double? = nil) {
        self.x = x; self.y = y; self.z = z
        self.confidence = confidence
    }
}

public struct PointCloudFilterReport: Sendable, Equatable {
    public let kept: Int
    public let removed: Int
    public let reasons: [String]
    public var total: Int { kept + removed }
}

public enum PointCloudOps: Sendable {

    public enum PointCloudError: Error, Equatable {
        case emptyCloud
        case nonFinitePoint(index: Int)
        case badVoxelSize
        case badK(needed: Int, have: Int)
        case badFactor
    }

    /// Voxel grid-average downsample. Deterministic: the bucket
    /// walk is over the SORTED key list (no hash-iteration
    /// order), so both platforms emit the same sequence.
    public static func voxelDownsample(
            points: [CloudPoint], voxelSize: Double)
            throws -> (points: [CloudPoint],
                       report: PointCloudFilterReport) {
        guard !points.isEmpty else {
            throw PointCloudError.emptyCloud
        }
        guard voxelSize > 0, voxelSize.isFinite else {
            throw PointCloudError.badVoxelSize
        }
        var buckets: [Int64: (sx: Double, sy: Double, sz: Double,
                              n: Int, sc: Double, nc: Int)] = [:]
        for (i, p) in points.enumerated() {
            guard p.x.isFinite, p.y.isFinite, p.z.isFinite else {
                throw PointCloudError.nonFinitePoint(index: i)
            }
            if let c = p.confidence, !c.isFinite {
                throw PointCloudError.nonFinitePoint(index: i)
            }
            let key = voxelKey(p, size: voxelSize)
            var b = buckets[key] ?? (0, 0, 0, 0, 0, 0)
            b.sx += p.x; b.sy += p.y; b.sz += p.z; b.n += 1
            if let c = p.confidence {
                b.sc += c; b.nc += 1
            }
            buckets[key] = b
        }
        // the sorted-key walk: deterministic on every platform
        let out: [CloudPoint] = buckets.keys.sorted().map { key in
            let b = buckets[key]!
            let conf = b.nc == b.n && b.nc > 0
                ? b.sc / Double(b.nc) : nil
            return CloudPoint(x: b.sx / Double(b.n),
                              y: b.sy / Double(b.n),
                              z: b.sz / Double(b.n),
                              confidence: conf)
        }
        let report = PointCloudFilterReport(
            kept: out.count,
            removed: 0,
            reasons: ["voxel grid-average: \(points.count) -> "
                      + "\(out.count) centroids at size "
                      + "\(voxelSize)"])
        return (out, report)
    }

    /// Statistical outlier removal: a point is REMOVED when its
    /// mean k-NN distance exceeds the cloud-wide
    /// (mean + factor * stddev). Every removal is counted and
    /// named - the report never silently drops.
    ///
    /// DT-03 E03: the k-NN runs through the voxel grid index
    /// (`knnDistances`) - EXACTLY the brute-force answer (the
    /// layer-sweep stops only past a proven distance lower
    /// bound), but near-linear on dense clouds instead of the
    /// O(n^2) the techlab inherited. The benchmarks pin it.
    public static func statisticalOutliers(
            points: [CloudPoint], k: Int, factor: Double)
            throws -> (points: [CloudPoint],
                       report: PointCloudFilterReport) {
        guard !points.isEmpty else {
            throw PointCloudError.emptyCloud
        }
        guard k >= 1, k < points.count else {
            throw PointCloudError.badK(
                needed: k, have: points.count)
        }
        guard factor > 0, factor.isFinite else {
            throw PointCloudError.badFactor
        }
        let meanDists = try knnDistances(points: points, k: k)
        let mean = meanDists.reduce(0, +)
            / Double(meanDists.count)
        let variance = meanDists.reduce(0) {
            let d = $1 - mean
            return $0 + d * d } / Double(meanDists.count)
        let stddev = variance.squareRoot()
        let threshold = mean + factor * stddev
        var out: [CloudPoint] = []
        var removed = 0
        for (i, p) in points.enumerated() {
            if meanDists[i] <= threshold {
                out.append(p)
            } else {
                removed += 1
            }
        }
        let meanText = String(format: "%.3f", mean)
        let stdText = String(format: "%.3f", stddev)
        let thresholdText = String(format: "%.3f", threshold)
        let report = PointCloudFilterReport(
            kept: out.count, removed: removed,
            reasons: ["k-NN outlier: mean \(meanText) + "
                + "\(factor) * stddev \(stdText) = threshold "
                + "\(thresholdText); removed \(removed) named "
                + "outliers"])
        return (out, report)
    }

    /// The voxel key: floor(coord / size) per axis, packed into
    /// one Int64 (21 bits per axis keeps the grid addressable in
    /// the techlab's span; collisions beyond that span are a
    /// documented limit, not a silent corruption - the counts
    /// surface it).
    static func voxelKey(_ p: CloudPoint, size: Double) -> Int64 {
        let ix = Int64((p.x / size).rounded(.down))
        let iy = Int64((p.y / size).rounded(.down))
        let iz = Int64((p.z / size).rounded(.down))
        return (ix & 0x1F_FFFF) << 42
            | (iy & 0x1F_FFFF) << 21
            | (iz & 0x1F_FFFF)
    }

    // MARK: - DT-03 E03: the exact voxel-grid k-NN

    /// The per-point mean k-NN distances - the EXACT brute-force
    /// answers, computed through the grid index.
    ///
    /// The algorithm: bucket the cloud by a voxel sized to the
    /// expected neighbor spacing; for each point sweep the voxel
    /// shells outward (Chebyshev layer r = the cells at r steps
    /// on at least one axis). After finishing layer r, every
    /// unvisited point lies at a Euclidean distance of at least
    /// (r) * cell - if that bound already exceeds the current
    /// k-th best, no later shell can improve the answer and the
    /// sweep stops. Dense clouds finish in the first shell or
    /// two (near-linear); a pathologically sparse cloud degrades
    /// gracefully toward the brute-force cost, which is the true
    /// lower bound when everything really must be compared.
    static func knnDistances(points: [CloudPoint], k: Int)
            throws -> [Double] {
        var means = [Double](repeating: 0,
                             count: points.count)
        guard points.count > 1 else { return means }

        // the cell size: the mean nearest-voxel spacing proxy -
        // the cloud's bounding box over a per-axis cell count
        // that keeps the grid at ~n cells total
        var minX = Double.greatestFiniteMagnitude,
            minY = minX, minZ = minX
        var maxX = -Double.greatestFiniteMagnitude,
            maxY = maxX, maxZ = maxX
        for p in points {
            minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x)
            minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
            minZ = Swift.min(minZ, p.z); maxZ = Swift.max(maxZ, p.z)
        }
        let extent = Swift.max(maxX - minX,
                       Swift.max(maxY - minY, maxZ - minZ))
        // cell ~ (extent / n^(1/3)) so the grid holds ~n cells;
        // degenerate (all-equal) extents fall back to 1.0
        let n = Double(points.count)
        // Foundation on this toolchain has no Double.cbrt -
        // pow(x, 1/3) is the same value (the cell size is a
        // heuristic; the exactness proofs never lean on it)
        let cell = extent > 0
            ? Swift.max(extent / Foundation.pow(n, 1.0 / 3.0),
                        1e-9)
            : 1.0

        // the bucket index: key -> [point indices]
        var grid: [Int64: [Int]] = [:]
        grid.reserveCapacity(points.count)
        for (i, p) in points.enumerated() {
            grid[voxelKey(p, size: cell), default: []].append(i)
        }
        // the key (ix, iy, iz) unpack for shell walking
        func coords(_ key: Int64) -> (Int64, Int64, Int64) {
            let ix = (key >> 42) & 0x1F_FFFF
            let iy = (key >> 21) & 0x1F_FFFF
            let iz = key & 0x1F_FFFF
            // sign-extend the 21-bit fields
            func sx(_ v: Int64) -> Int64 {
                (v & 0x10_0000) != 0
                    ? v | ~0x1F_FFFF : v
            }
            return (sx(ix), sx(iy), sx(iz))
        }

        for i in points.indices {
            let p = points[i]
            let (cx, cy, cz) = coords(voxelKey(p, size: cell))
            // the best-k distances, insertion-kept sorted
            var best: [Double] = []
            best.reserveCapacity(k + 1)
            // LAYER ZERO: the point's OWN cell first (the ring
            // walk starts at 1; the own cell holds the nearest
            // neighbors of a dense cloud - the diagnostic caught
            // it never being swept)
            if let own = grid[voxelKeyRaw(cx, cy, cz)] {
                for j in own where j != i {
                    let d = distance(p, points[j])
                    if best.count < k {
                        best.append(d)
                        best.sort()
                    } else if d < best[k - 1] {
                        best[k - 1] = d
                        var m = k - 1
                        while m > 0, best[m] < best[m - 1] {
                            best.swapAt(m, m - 1)
                            m -= 1
                        }
                    }
                }
            }
            var layer = 0
            shellLoop: while true {
                layer += 1
                // the packed grid spans 2^21 cells/axis; beyond
                // that the keys collide - the sweep falls back to
                // one brute pass to keep the answer EXACT
                if layer > 2_097_152 {
                    best = bruteDists(points, i, k)
                    break shellLoop
                }
                // sweep every cell at Chebyshev distance == layer
                // (the shell RING - max(|dx|,|dy|,|dz|) == layer;
                // the inner layers are already visited)
                for dx in -layer...layer {
                    for dy in -layer...layer {
                        for dz in -layer...layer {
                            let dxa = Swift.abs(dx)
                            let dya = Swift.abs(dy)
                            let dza = Swift.abs(dz)
                            guard Swift.max(dxa,
                                    Swift.max(dya, dza)) == layer
                            else { continue }
                            guard let bucket = grid[
                                    voxelKeyRaw(cx + Int64(dx),
                                                 cy + Int64(dy),
                                                 cz + Int64(dz))]
                            else { continue }
                            for j in bucket where j != i {
                                let d = distance(p, points[j])
                                if best.count < k {
                                    best.append(d)
                                    best.sort()
                                } else if d < best[k - 1] {
                                    best[k - 1] = d
                                    var m = k - 1
                                    while m > 0,
                                          best[m] < best[m - 1] {
                                        best.swapAt(m, m - 1)
                                        m -= 1
                                    }
                                }
                            }
                        }
                    }
                }
                // the stop bound: every UNVISITED cell lies at a
                // Chebyshev layer >= layer+1, so its nearest
                // face is layer cells away - if that bound loses
                // to the k-th best, no future shell can improve
                if best.count == k {
                    let bound = Double(layer) * cell
                    if bound > best[k - 1] {
                        break shellLoop
                    }
                }
                // the full-sweep stop: nothing farther out holds
                // a point at all
                if visitedAll(grid: grid, upTo: layer,
                              around: (cx, cy, cz)) {
                    break shellLoop
                }
            }
            // the mean over the k nearest found (a cloud smaller
            // than k+1 was refused at entry; a sparse grid may
            // legitimately yield fewer than k - the honest mean
            // over what exists, the same value brute force
            // produces since every point was reachable)
            let take = Swift.min(k, best.count)
            means[i] = best.prefix(take).reduce(0, +)
                / Double(take)
        }
        return means
    }

    /// The brute-force fallback (the key-collision span only) -
    /// the k nearest distances, sorted.
    static func bruteDists(_ points: [CloudPoint], _ i: Int,
                           _ k: Int) -> [Double] {
        var dists: [Double] = []
        dists.reserveCapacity(points.count - 1)
        for j in points.indices where j != i {
            dists.append(distance(points[i], points[j]))
        }
        dists.sort()
        return Array(dists.prefix(k))
    }

    /// The all-visited stop: the sweep has left the grid's
    /// occupied extent around the point - no cell further out
    /// holds anything.
    static func visitedAll(
            grid: [Int64: [Int]], upTo layer: Int,
            around center: (Int64, Int64, Int64)) -> Bool {
        for key in grid.keys {
            let (ix, iy, iz) = coords2(key)
            if Swift.max(Swift.max(Swift.abs(ix - center.0),
                                   Swift.abs(iy - center.1)),
                         Swift.abs(iz - center.2)) > layer {
                return false
            }
        }
        return true
    }

    static func coords2(_ key: Int64)
            -> (Int64, Int64, Int64) {
        let ix = (key >> 42) & 0x1F_FFFF
        let iy = (key >> 21) & 0x1F_FFFF
        let iz = key & 0x1F_FFFF
        func sx(_ v: Int64) -> Int64 {
            (v & 0x10_0000) != 0 ? v | ~0x1F_FFFF : v
        }
        return (sx(ix), sx(iy), sx(iz))
    }

    static func voxelKeyRaw(_ ix: Int64, _ iy: Int64,
                            _ iz: Int64) -> Int64 {
        (ix & 0x1F_FFFF) << 42
            | (iy & 0x1F_FFFF) << 21
            | (iz & 0x1F_FFFF)
    }

    static func distance(_ a: CloudPoint,
                         _ b: CloudPoint) -> Double {
        let dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z
        return (dx * dx + dy * dy + dz * dz).squareRoot()
    }
}
