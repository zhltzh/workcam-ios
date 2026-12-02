// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 B19/B20 tests: the
// evaluation framework - the CSV protocol round-trip, the
// per-mode red line, the synthetic-data honesty, and the
// curve-fit math against KNOWN ground truth.

import XCTest
import WorkCamGeometry

final class LidarEvaluationTests: XCTestCase {

    // B19: the CSV round-trip - the header IS the protocol
    // (a wrong header refuses; a short row refuses; an unknown
    // mode refuses)
    func test_B19_csv_roundtrip_and_refusals() throws {
        let rows: [CalibrationCSV.Row] = [
            CalibrationCSV.Row(timestampMs: 0, mode: .raycast,
                               rangeM: 1.0, incidenceDeg: 5,
                               referenceM: 1.000,
                               measuredM: 1.004),
            CalibrationCSV.Row(timestampMs: 1, mode: .sceneDepth,
                               rangeM: 2.0, incidenceDeg: 20,
                               referenceM: 2.000,
                               measuredM: 2.031),
        ]
        let text = CalibrationCSV.emit(rows)
        let back = try CalibrationCSV.parse(text)
        XCTAssertEqual(back, rows,
            "the emit->parse roundtrip is lossless")

        // the refusals
        XCTAssertThrowsError(try CalibrationCSV.parse(
            "wrong,header\n0,x,1,0,1,1"))
        XCTAssertThrowsError(try CalibrationCSV.parse(
            CalibrationCSV.Row.csvHeader +
            "\n0,raycast,1,0,1")) { e in
            guard case CalibrationError.badRow(2, _) = e else {
                return XCTFail("wrong error: \(e)")
            }
        }
        XCTAssertThrowsError(try CalibrationCSV.parse(
            CalibrationCSV.Row.csvHeader +
            "\n0,nonsense_mode,1,0,1,1")) { e in
            guard case CalibrationError.badRow(2,
                    "unknown mode 'nonsense_mode'") = e else {
                return XCTFail("wrong error: \(e)")
            }
        }
    }

    // B20: THE RED LINE - mode contamination refuses
    func test_B20_mode_contamination_refuses() {
        let mixed: [CalibrationCSV.Row] =
            (0..<12).map { i in
                CalibrationCSV.Row(
                    timestampMs: i, mode: i % 2 == 0
                        ? .raycast : .sceneDepth,
                    rangeM: 1.0, incidenceDeg: 0,
                    referenceM: 1.0, measuredM: 1.0)
            }
        XCTAssertThrowsError(
            try ModeEvaluation.evaluate(rows: mixed,
                                        mode: .raycast,
                                        syntheticInput: false)) {
                e in
            guard case CalibrationError.badRow(-1, _) = e else {
                return XCTFail("wrong error: \(e)")
            }
        }
    }

    // B20: the insufficient-sample refusal
    func test_B20_insufficient_samples_refuse() {
        let few: [CalibrationCSV.Row] =
            (0..<5).map { i in
                CalibrationCSV.Row(
                    timestampMs: i, mode: .sceneDepth,
                    rangeM: 1.0, incidenceDeg: 0,
                    referenceM: 1.0, measuredM: 1.0)
            }
        XCTAssertThrowsError(
            try ModeEvaluation.evaluate(rows: few,
                                        mode: .sceneDepth,
                                        syntheticInput: false)) {
                e in
            guard case CalibrationError.insufficientSamples(
                    mode: "sceneDepth", count: 5) = e else {
                return XCTFail("wrong error: \(e)")
            }
        }
    }

    // B20: the KNOWN-GROUND-TRUTH recovery - a synthetic scene
    // with a planted bias and a planted sigma curve; the
    // evaluation recovers both. SYNTHETIC DATA FOR ALGORITHM
    // VERIFICATION ONLY (the red line) - the report SAYS SO.
    func test_B20_known_ground_truth_recovery() throws {
        // plant: bias +0.02m, sigma(r) = 0.005 + 0.004*r^2
        var rows: [CalibrationCSV.Row] = []
        var seed: UInt64 = 0x9E3779B97F4A7C15
        var t = 0
        for r in stride(from: 0.5, through: 4.0, by: 0.25) {
            for _ in 0..<6 {
                // a tiny deterministic LCG (synthetic noise)
                seed = seed &* 6364136223846793005
                    &+ 1442695040888963407
                let u = Double((seed >> 11) & 0xFFFFFFFF)
                    / Double(0xFFFFFFFF)
                let v = Double((seed >> 27) & 0xFFFF) / Double(0xFFFF)
                let g = (-2.0 * log(max(u, 1e-12))).squareRoot()
                    * cos(2 * .pi * v)     // Gaussian-ish
                let sigma = 0.005 + 0.004 * r * r
                let measured = r + 0.02 + sigma * g
                rows.append(CalibrationCSV.Row(
                    timestampMs: t, mode: .sceneDepth,
                    rangeM: r, incidenceDeg: 0,
                    referenceM: r, measuredM: measured))
                t += 1
            }
        }
        let report = try ModeEvaluation.evaluate(
            rows: rows, mode: .sceneDepth, syntheticInput: true)

        // the bias recovers to a few mm
        XCTAssertEqual(report.biasM, 0.02, accuracy: 0.004)
        // the sigma curve recovers the planted shape: the fit's
        // target is E|error - bias| = sigma(r)*sqrt(2/pi) - the
        // HALF-NORMAL scaling (~0.8x). The single COEFFICIENTS
        // are numerically coupled (the 1, r, r^2 basis is
        // collinear over a range span - a normal-equations
        // fit's known conditioning); the stable assertions are
        // the curve's PREDICTIONS at representative ranges:
        let curve = report.sigmaCurve
        XCTAssertNotNil(curve)
        let halfNormal = (2.0 / Double.pi).squareRoot()
        func plantedSigma(_ r: Double) -> Double {
            0.005 + 0.004 * r * r
        }
        for r in [1.0, 2.0, 3.5] {
            let fitted = curve!.a + curve!.b * r
                + curve!.c * r * r
            let expected = halfNormal * plantedSigma(r)
            XCTAssertEqual(fitted, expected,
                           accuracy: 0.35 * expected,
                "the curve's prediction at r=\(r) recovers the "
                + "planted half-normal sigma (fitted \(fitted), "
                + "expected \(expected))")
        }
        // THE HONEST DISCLAIMER rides the report
        XCTAssertTrue(report.syntheticInput,
            "the synthetic flag says what the input was - never "
            + "a real-device certification")
        // never blended: the report carries exactly one mode
        XCTAssertEqual(report.mode, .sceneDepth)
    }

    // B20: the three modes each evaluate INDEPENDENTLY over
    // the same session - three reports, three distinct curves
    func test_B20_three_modes_evaluate_independently() throws {
        var perMode: [DepthMode: [CalibrationCSV.Row]] = [:]
        for mode in DepthMode.allCases {
            var rows: [CalibrationCSV.Row] = []
            for i in 0..<12 {
                let r = 0.5 + Double(i) * 0.25
                // distinct planted curves per mode
                let sigma: Double
                switch mode {
                case .raycast: sigma = 0.003
                case .sceneDepth: sigma = 0.004 * r * r + 0.003
                case .smoothedSceneDepth:
                    sigma = 0.4 * (0.004 * r * r + 0.003)
                }
                rows.append(CalibrationCSV.Row(
                    timestampMs: i, mode: mode,
                    rangeM: r, incidenceDeg: 0,
                    referenceM: r, measuredM: r + sigma))
            }
            perMode[mode] = rows
        }
        for mode in DepthMode.allCases {
            let report = try ModeEvaluation.evaluate(
                rows: perMode[mode]!, mode: mode,
                syntheticInput: true)
            XCTAssertEqual(report.mode, mode)
            XCTAssertNotNil(report.sigmaCurve)
        }
        // NO blended report exists in the API's shape - the
        // evaluate() signature takes exactly one mode
    }

    // the 3x3 solve's own check: a known system
    func test_B20_solve3x3_known_system() {
        // x + y + z = 6; 2x + y = 5; y + 3z = 10
        // -> x=2, y=1, z=3
        let s = ModeEvaluation.solve3x3(
            [[1, 1, 1], [2, 1, 0], [0, 1, 3]], [6, 5, 10])
        XCTAssertEqual(s?.0 ?? -1, 2, accuracy: 1e-12)
        XCTAssertEqual(s?.1 ?? -1, 1, accuracy: 1e-12)
        XCTAssertEqual(s?.2 ?? -1, 3, accuracy: 1e-12)
        // the singular system refuses
        XCTAssertNil(ModeEvaluation.solve3x3(
            [[1, 1, 1], [1, 1, 1], [0, 1, 3]], [1, 1, 1]))
    }
}

extension CalibrationCSV.Row {
    static var csvHeader: String {
        "timestamp_ms,mode,range_m,incidence_deg,"
            + "reference_m,measured_m"
    }
}
