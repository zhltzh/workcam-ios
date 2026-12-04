// OVERNIGHT-OFFENSIVE-02 K03 rule tests: the Swift point-cloud
// thinning - the voxel grid-average semantics (centroids, not
// first-points; the confidence mean; the deterministic key
// walk) and the k-NN outlier removal (the named/counted
// report), plus the degenerate-input refusals.

import XCTest
@testable import WorkCamGeometry

final class PointCloudOpsTests: XCTestCase {

    func test_voxel_collapses_to_centroids() {
        // four points in ONE voxel -> one centroid at the mean
        let pts = [
            CloudPoint(x: 0.0, y: 0.0, z: 0.0, confidence: 1.0),
            CloudPoint(x: 0.1, y: 0.0, z: 0.0, confidence: 0.6),
            CloudPoint(x: 0.0, y: 0.1, z: 0.0, confidence: 0.8),
            CloudPoint(x: 0.1, y: 0.1, z: 0.0, confidence: 0.6),
        ]
        let (out, report) = try! PointCloudOps.voxelDownsample(
            points: pts, voxelSize: 1.0)
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out[0].x, 0.05, accuracy: 0.0001)
        XCTAssertEqual(out[0].y, 0.05, accuracy: 0.0001)
        // the confidence is the MEMBER MEAN (the documented
        // both-side semantics)
        XCTAssertEqual(out[0].confidence!, 0.75, accuracy: 0.0001)
        XCTAssertEqual(report.kept, 1)
        XCTAssertTrue(report.reasons[0].contains("4 -> 1"))
    }

    func test_two_voxels_two_centroids_in_key_order() {
        // one point at x~0, one at x~10, size 1: two voxels; the
        // sorted-key walk emits the LOW key first (deterministic)
        let pts = [
            CloudPoint(x: 10.0, y: 0, z: 0),
            CloudPoint(x: 0.2, y: 0, z: 0),
        ]
        let (out, _) = try! PointCloudOps.voxelDownsample(
            points: pts, voxelSize: 1.0)
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[0].x, 0.2, accuracy: 0.0001)
        XCTAssertEqual(out[1].x, 10.0, accuracy: 0.0001)
    }

    func test_degenerate_inputs_refuse() {
        XCTAssertThrowsError(try PointCloudOps.voxelDownsample(
            points: [], voxelSize: 1.0))
        XCTAssertThrowsError(try PointCloudOps.voxelDownsample(
            points: [CloudPoint(x: 0, y: 0, z: 0)],
            voxelSize: 0.0))
        XCTAssertThrowsError(try PointCloudOps.voxelDownsample(
            points: [CloudPoint(x: 0, y: 0, z: 0)],
            voxelSize: -1.0))
        XCTAssertThrowsError(try PointCloudOps.voxelDownsample(
            points: [CloudPoint(x: .nan, y: 0, z: 0)],
            voxelSize: 1.0),
            "a NaN point must refuse, never poison a centroid")
    }

    func test_outlier_removal_counts_and_names() {
        // a tight cluster + one far point: the far point's mean
        // k-NN distance exceeds mean+1*stddev and is REMOVED -
        // counted in the report
        var pts: [CloudPoint] = []
        for i in 0..<20 {
            pts.append(CloudPoint(
                x: Double(i % 4) * 0.01,
                y: Double(i / 4) * 0.01, z: 0))
        }
        pts.append(CloudPoint(x: 5.0, y: 5.0, z: 0))  // the outlier
        let (kept, report) = try! PointCloudOps.statisticalOutliers(
            points: pts, k: 3, factor: 1.0)
        XCTAssertEqual(kept.count, 20,
            "the cluster survives")
        XCTAssertEqual(report.removed, 1,
            "the outlier is removed ONCE, counted")
        XCTAssertTrue(report.reasons[0].contains("removed 1"),
            "the report NAMES the removal")
        XCTAssertEqual(report.total, pts.count)
    }

    func test_outlier_degenerate_inputs_refuse() {
        XCTAssertThrowsError(try PointCloudOps.statisticalOutliers(
            points: [], k: 1, factor: 1.0))
        XCTAssertThrowsError(try PointCloudOps.statisticalOutliers(
            points: [CloudPoint(x: 0, y: 0, z: 0)],
            k: 1, factor: 1.0),
            "k must be < n - a single point has no neighbors")
        XCTAssertThrowsError(try PointCloudOps.statisticalOutliers(
            points: (0..<10).map {
                CloudPoint(x: Double($0), y: 0, z: 0) },
            k: 3, factor: 0.0),
            "a non-positive factor would remove nothing or "
            + "everything - refuse")
    }

    func test_the_voxel_key_packs_the_axes() {
        let p = CloudPoint(x: 1.5, y: -2.5, z: 3.5)
        let key = PointCloudOps.voxelKey(p, size: 1.0)
        // floor(1.5)=1, floor(-2.5)=-3, floor(3.5)=3
        let ix = (key >> 42) & 0x1F_FFFF
        let iy = (key >> 21) & 0x1F_FFFF
        let iz = key & 0x1F_FFFF
        // -3 in 21-bit two's complement = 0x1FFFFD
        XCTAssertEqual(ix, 1)
        XCTAssertEqual(iy, 0x1F_FFFD)
        XCTAssertEqual(iz, 3)
    }
}
