// DT-03 E03/E15 rule tests: the grid k-NN - EXACTNESS first
// (the indexed answer equals the brute answer on adversarial
// clouds: uniform, clustered, sparse, collinear, duplicated),
// then the complexity pin (10k points inside a generous wall -
// the quadratic brute would take minutes; the indexed sweep
// finishes in seconds).

import XCTest
@testable import WorkCamGeometry

final class GridKnnExactnessTests: XCTestCase {

    /// The brute reference: the exact per-point mean k-NN.
    private func bruteMeans(_ pts: [CloudPoint], k: Int)
            -> [Double] {
        var out = [Double](repeating: 0, count: pts.count)
        for i in pts.indices {
            var d: [Double] = []
            for j in pts.indices where j != i {
                let dx = pts[i].x - pts[j].x,
                    dy = pts[i].y - pts[j].y,
                    dz = pts[i].z - pts[j].z
                d.append((dx * dx + dy * dy + dz * dz)
                    .squareRoot())
            }
            d.sort()
            out[i] = d.prefix(k).reduce(0, +) / Double(k)
        }
        return out
    }

    private func assertExact(_ pts: [CloudPoint], k: Int,
                             _ label: String,
                             accuracy: Double = 0.001) throws {
        let got = try PointCloudOps.knnDistances(
            points: pts, k: k)
        let want = bruteMeans(pts, k: k)
        XCTAssertEqual(got.count, want.count)
        for i in got.indices {
            XCTAssertEqual(got[i], want[i], accuracy: accuracy,
                "\(label): point \(i) diverged from the brute "
                + "answer")
        }
    }

    func test_exact_on_a_uniform_cloud() throws {
        var pts: [CloudPoint] = []
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        for _ in 0..<400 {
            pts.append(CloudPoint(x: next() * 10,
                                  y: next() * 10,
                                  z: next() * 10))
        }
        try assertExact(pts, k: 3, "uniform")
        try assertExact(pts, k: 8, "uniform k=8")
    }

    func test_exact_on_clusters_and_a_far_outlier() throws {
        var pts: [CloudPoint] = []
        for c in 0..<3 {
            for i in 0..<80 {
                pts.append(CloudPoint(
                    x: Double(c) * 50 + Double(i % 8) * 0.1,
                    y: Double(i / 8) * 0.1,
                    z: Double(i % 5) * 0.05))
            }
        }
        pts.append(CloudPoint(x: 5000, y: -5000, z: 5000))
        try assertExact(pts, k: 5, "clustered+outlier")
    }

    func test_exact_on_sparse_and_collinear() throws {
        // sparse: points far apart - the sweep runs to the
        // full-sweep stop; the answer still matches brute
        var sparse: [CloudPoint] = []
        for i in 0..<40 {
            sparse.append(CloudPoint(
                x: Double(i) * 37.0, y: Double(i) * -11.0,
                z: Double(i) * 53.0))
        }
        try assertExact(sparse, k: 3, "sparse")
        // collinear: degenerate geometry, many equal distances
        var line: [CloudPoint] = []
        for i in 0..<100 {
            line.append(CloudPoint(x: Double(i), y: 0, z: 0))
        }
        try assertExact(line, k: 4, "collinear")
        // duplicated points: zero-distance neighbors
        var dup: [CloudPoint] = []
        for _ in 0..<60 {
            dup.append(CloudPoint(x: 1.5, y: 2.5, z: 3.5))
            dup.append(CloudPoint(x: 1.5, y: 2.5, z: 3.500001))
        }
        try assertExact(dup, k: 6, "duplicated")
    }

    /// THE complexity pin: 10,000 points. The brute force at
    /// this size is ~5e7 second-by-second comparisons (minutes);
    /// the indexed sweep must finish inside a generous CI wall.
    /// The timing prints for the benchmark record - the ASSERT
    /// only guards the quadratic-regression cliff.
    func test_E15_ten_thousand_points_inside_the_wall() throws {
        var pts: [CloudPoint] = []
        pts.reserveCapacity(10_000)
        var seed: UInt64 = 0xDEADBEEFCAFEBABE
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        for _ in 0..<10_000 {
            pts.append(CloudPoint(x: next() * 100,
                                  y: next() * 100,
                                  z: next() * 100))
        }
        let t0 = DispatchTime.now()
        let (kept, report) = try PointCloudOps.statisticalOutliers(
            points: pts, k: 6, factor: 2.5)
        let elapsed = Double(
            DispatchTime.now().uptimeNanoseconds
                - t0.uptimeNanoseconds) / 1_000_000_000
        print("E15 grid k-NN: 10,000 pts, k=6 -> "
              + String(format: "%.2f", elapsed) + "s; kept "
              + "\(kept.count) / removed \(report.removed)")
        XCTAssertLessThan(elapsed, 25.0,
            "the indexed sweep regressed toward the quadratic "
            + "cliff (brute at this size is minutes)")
        XCTAssertEqual(kept.count + report.removed, 10_000)
    }

    /// The outlier semantics ride through the new index: the
    /// same tight-cluster + far-point verdict as the OO-03
    /// brute suite pinned.
    func test_outlier_verdict_unchanged_through_the_index()
            throws {
        var pts: [CloudPoint] = []
        for i in 0..<20 {
            pts.append(CloudPoint(
                x: Double(i % 4) * 0.01,
                y: Double(i / 4) * 0.01, z: 0))
        }
        pts.append(CloudPoint(x: 5.0, y: 5.0, z: 0))
        let (kept, report) = try PointCloudOps.statisticalOutliers(
            points: pts, k: 3, factor: 1.0)
        XCTAssertEqual(kept.count, 20)
        XCTAssertEqual(report.removed, 1)
    }
}
