// WORKCAM PRODUCT SOURCE - FINAL-MARATHON-03 G02..G05 tests:
// the three depth detectors + the combined gate - synthetic
// depth maps, real Windows execution.

import XCTest
import WorkCamGeometry

final class DepthDetectorTests: XCTestCase {

    // G02: the low-confidence rejection (and the absent-
    // confidence honesty)
    func test_G02_low_confidence_rejects() {
        XCTAssertTrue(DepthDetection.lowConfidence(
            DepthSample(x: 1, y: 1, depthM: 2.0,
                        confidence: 0.3)),
            "under the floor rejects")
        XCTAssertFalse(DepthDetection.lowConfidence(
            DepthSample(x: 1, y: 1, depthM: 2.0,
                        confidence: 0.8)))
        XCTAssertFalse(DepthDetection.lowConfidence(
            DepthSample(x: 1, y: 1, depthM: 2.0,
                        confidence: nil)),
            "an absent confidence is NOT a low one - the API's "
            + "shape varies (the honest distinction)")
        // the custom floor (the calibrated form's path)
        XCTAssertTrue(DepthDetection.lowConfidence(
            DepthSample(x: 1, y: 1, depthM: 2.0,
                        confidence: 0.6), floor: 0.7))
    }

    // G03: the mixed-pixel edge detector (the depth
    // discontinuity beyond the plausible step)
    func test_G03_edge_anomaly_detects_the_discontinuity() {
        // a flat neighborhood: no anomaly
        let flatCenter = DepthSample(x: 5, y: 5, depthM: 2.0,
                                     confidence: 0.9)
        let flatNeighbors = [
            DepthSample(x: 4, y: 5, depthM: 2.01,
                        confidence: 0.9),
            DepthSample(x: 6, y: 5, depthM: 1.99,
                        confidence: 0.9),
            DepthSample(x: 5, y: 4, depthM: 2.0,
                        confidence: 0.9),
            DepthSample(x: 5, y: 6, depthM: 2.02,
                        confidence: 0.9),
        ]
        XCTAssertFalse(DepthDetection.isEdgeAnomaly(
            center: flatCenter, neighbors: flatNeighbors))

        // the mixed-pixel edge: one neighbor at half the depth
        // (the fore/back blend the B02 taxonomy named)
        let edgeNeighbors = [
            DepthSample(x: 4, y: 5, depthM: 1.0,
                        confidence: 0.9),
            DepthSample(x: 6, y: 5, depthM: 2.0,
                        confidence: 0.9),
            DepthSample(x: 5, y: 4, depthM: 2.0,
                        confidence: 0.9),
        ]
        XCTAssertTrue(DepthDetection.isEdgeAnomaly(
            center: flatCenter, neighbors: edgeNeighbors),
            "a 50% discontinuity is the mixed-pixel signature")
    }

    // G04: the hole fraction (the occlusion/void honesty)
    func test_G04_hole_fraction() {
        let full = (0..<10).map {
            DepthSample(x: $0, y: 0, depthM: 1.0,
                        confidence: 0.9) }
        XCTAssertEqual(DepthDetection.holeFraction(
            samples: full) ?? -1, 0.0, accuracy: 1e-9)
        var withHoles = full
        withHoles[3].depthM = nil
        withHoles[7].depthM = nil
        XCTAssertEqual(DepthDetection.holeFraction(
            samples: withHoles) ?? -1, 0.2, accuracy: 1e-9)
        XCTAssertNil(DepthDetection.holeFraction(samples: []),
            "the empty region is the typed nil")
    }

    // G05: the combined gate - the named reasons + the
    // acceptance bar
    func test_G05_combined_gate() {
        // a healthy region: accepted, no reasons
        let healthy = (0..<8).map {
            DepthSample(x: $0, y: 0, depthM: 2.0,
                        confidence: 0.9) }
        let v1 = DepthDetection.assessRegion(healthy)
        XCTAssertTrue(v1.accepted)
        XCTAssertTrue(v1.reasons.isEmpty)

        // a degraded region: half low-confidence -> refuses
        // with the named reasons
        var degraded = healthy
        for i in 0..<4 {
            degraded[i] = DepthSample(
                x: i, y: 0, depthM: 2.0, confidence: 0.2)
        }
        let v2 = DepthDetection.assessRegion(degraded)
        XCTAssertFalse(v2.accepted)
        XCTAssertTrue(v2.reasons.contains {
            $0.contains("Low-confidence") })

        // a holey region: 40% unobserved -> the void named
        var holey = healthy
        holey[0].depthM = nil
        holey[2].depthM = nil
        holey[4].depthM = nil
        holey[6].depthM = nil
        let v3 = DepthDetection.assessRegion(holey)
        XCTAssertFalse(v3.accepted)
        XCTAssertTrue(v3.reasons.contains {
            $0.contains("unobserved") })

        // the empty region: the typed refusal
        let v4 = DepthDetection.assessRegion([])
        XCTAssertFalse(v4.accepted)
        XCTAssertTrue(v4.reasons.contains {
            $0.contains("No depth readings") })
    }
}
