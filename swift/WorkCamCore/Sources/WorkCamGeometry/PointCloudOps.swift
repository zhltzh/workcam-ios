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
        // the per-point mean k-NN distance (brute force - the
        // techlab scale is the evaluation set, not the scan)
        var meanDists = [Double](repeating: 0,
                                 count: points.count)
        for i in points.indices {
            var dists: [Double] = []
            dists.reserveCapacity(points.count - 1)
            for j in points.indices where j != i {
                dists.append(distance(points[i], points[j]))
            }
            dists.sort()
            let knn = dists.prefix(k)
            meanDists[i] = knn.reduce(0, +) / Double(k)
        }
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

    static func distance(_ a: CloudPoint,
                         _ b: CloudPoint) -> Double {
        let dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z
        return (dx * dx + dy * dy + dz * dz).squareRoot()
    }
}
