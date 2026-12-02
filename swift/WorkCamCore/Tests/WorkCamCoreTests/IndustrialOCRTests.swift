// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 E04..E12 tests: the
// OCR pre-processing and parsing over SYNTHETIC nameplates (the
// red line: synthetic verifies the algorithms - no real-sample
// accuracy claim; the recognition itself is the device gate).

import XCTest
import WorkCamGeometry

final class IndustrialOCRTests: XCTestCase {

    // MARK: E07 - the blur assessment

    func test_E07_blur_score_separates_sharp_from_flat() {
        // a sharp checkerboard edge pattern vs a flat wash
        var sharpPixels = [UInt8]()
        for y in 0..<64 {
            for x in 0..<64 {
                sharpPixels.append(
                    (x / 4 + y / 4) % 2 == 0 ? 20 : 220)
            }
        }
        let sharp = GrayImage(width: 64, height: 64,
                              pixels: sharpPixels)
        let flat = GrayImage(width: 64, height: 64,
                             pixels: [UInt8](repeating: 128,
                                             count: 64 * 64))
        let sharpScore = OCRQuality.blurScore(sharp)
        let flatScore = OCRQuality.blurScore(flat)
        XCTAssertGreaterThan(sharpScore, 1000,
            "the checkerboard's Laplacian variance is high")
        XCTAssertEqual(flatScore, 0, accuracy: 1e-9,
            "the flat wash has zero variance")
        // the assessment verdicts follow
        let a1 = OCRQuality.assess(sharp)
        XCTAssertTrue(a1.readable)
        let a2 = OCRQuality.assess(flat)
        XCTAssertFalse(a2.readable,
            "the flat wash is the soft frame - the honest "
            + "verdict")
        XCTAssertTrue(a2.verdicts.contains {
            $0.contains("soft") })
    }

    // MARK: E06 - the glare and low-light detection

    func test_E06_glare_and_low_light_verdicts() {
        // a dark capture: 80% pixels at 20
        let darkPixels = [UInt8](repeating: 20, count: 80 * 80)
            + [UInt8](repeating: 128, count: 80 * 80 * 3)
        // 75% dark - actually build the right ratio: 80x80
        var pixels = [UInt8](repeating: 128, count: 160 * 160)
        for i in 0..<(pixels.count * 4 / 5) {
            pixels[i] = 20
        }
        // a sharp edge somewhere to avoid the blur verdict
        for y in 60..<100 { for x in 60..<64 {
            pixels[y * 160 + x] = 200
        } }
        let dark = GrayImage(width: 160, height: 160,
                             pixels: pixels)
        let a = OCRQuality.assess(dark)
        XCTAssertGreaterThan(a.lowLightFraction, 0.5)
        XCTAssertFalse(a.readable)
        XCTAssertTrue(a.verdicts.contains {
            $0.contains("Low light") })

        // a blown-out capture: a bright blob > the threshold
        var glarePixels = [UInt8](repeating: 128,
                                  count: 160 * 160)
        for y in 40..<80 { for x in 40..<120 {
            glarePixels[y * 160 + x] = 250
        } }
        let glare = GrayImage(width: 160, height: 160,
                              pixels: glarePixels)
        let a2 = OCRQuality.assess(glare)
        XCTAssertGreaterThan(a2.glareFraction, 0.1)
        XCTAssertTrue(a2.verdicts.contains {
            $0.contains("Glare") })
    }

    // MARK: E04 - the gamma lift

    func test_E04_gamma_lift_brightens_the_dark() {
        let darkPixels = [UInt8](repeating: 40,
                                 count: 64 * 64)
        let dark = GrayImage(width: 64, height: 64,
                             pixels: darkPixels)
        let lifted = OCREnhancement.gammaLift(dark, gamma: 0.5)
        let before = Int(dark.pixels[0])
        let after = Int(lifted.pixels[0])
        XCTAssertGreaterThan(after, before,
            "the gamma 0.5 lifts 40 toward the midtones")
        XCTAssertEqual(after, 101, accuracy: 2,
            "40/255=0.157 -> 0.157^0.5=0.396 -> 0.396*255=101 "
            + "(the documented candidate behavior)")
    }

    // MARK: E05 - the contrast stretch

    func test_E05_contrast_stretch_expands_the_range() {
        var pixels = [UInt8](repeating: 100, count: 64 * 64)
        for i in 0..<pixels.count / 3 { pixels[i] = 110 }
        for i in pixels.count / 3..<pixels.count {
            pixels[i] = 90
        }
        let compressed = GrayImage(width: 64, height: 64,
                                   pixels: pixels)
        let stretched = OCREnhancement.contrastStretch(
            compressed)
        let maxBefore = pixels.max()!
        let minBefore = pixels.min()!
        let afterMax = Int(stretched.pixels.max()!)
        let afterMin = Int(stretched.pixels.min()!)
        XCTAssertGreaterThan(afterMax - afterMin,
                             Int(maxBefore) - Int(minBefore),
            "the stretch expands the used range")
    }

    // MARK: E09 - the model parsing

    func test_E09_model_labeled_and_never_invented() {
        let plate = """
        ACME Pumps
        Model: CR-15/3 A-P
        Max head: 42 m
        """
        let model = NameplateParsing.parseModel(from: plate)
        XCTAssertEqual(model?.value, "CR-15/3 A-P")
        XCTAssertEqual(model?.normalizedValue, "CR-15/3 A-P")

        // the unlabeled plate: NO model is invented
        let unlabeled = """
        ACME Pumps
        CR-15/3 A-P
        1.5 kW
        """
        XCTAssertNil(NameplateParsing.parseModel(from: unlabeled),
            "the parser never invents a model from an "
            + "unlabeled line")
    }

    // MARK: E10 - the serial parsing and its red line

    func test_E10_serial_labeled_and_hinted_only() {
        let plate = """
        S/N: A7B-9042-XK11
        Serial no.: 99120045
        ABC-1234-DEF-78
        just a pump
        """
        let serials = NameplateParsing.parseSerial(from: plate)
        XCTAssertEqual(serials.count, 3,
            "2 labeled + 1 strong-unlabeled candidate")
        XCTAssertEqual(serials[0].value, "A7B-9042-XK11")
        XCTAssertEqual(serials[1].value, "99120045")
        XCTAssertTrue(serials[2].confidenceHint
            .contains("REQUIRES confirmation"),
            "the unlabeled pattern is HINTED, never "
            + "auto-filled - the red line")

        // the red line's other half: nothing but ordinary text
        let plain = "just a pump"
        XCTAssertTrue(NameplateParsing
            .parseSerial(from: plain).isEmpty,
            "no serial is fabricated from plain text")
    }

    // MARK: E11/E12 - the electrical parsing + the sanity flags

    func test_E11_E12_electrical_parse_and_anomaly_flags() {
        let plate = """
        230V ~ 50Hz
        rated current: 6.3 A
        input power: 1.5 kW
        700V
        """
        let fields = NameplateParsing.parseElectrical(from: plate)
        XCTAssertEqual(fields.count, 5,
            "230V, 50Hz, 6.3A, 1.5kW, 700V")
        XCTAssertEqual(fields[0].value, "230V")
        XCTAssertEqual(fields[1].value, "50Hz")

        // E12: the 700V reading is OUTSIDE the sane family -
        // the flag names it for the confirmation UI
        let verdicts = NameplateParsing.sanityVerdicts(
            for: fields)
        XCTAssertEqual(verdicts.count, 1)
        XCTAssertTrue(verdicts[0].contains("700V"))
        XCTAssertTrue(verdicts[0].contains("verify"))

        // the 50Hz passes silently (the family verdict)
        let sane = NameplateParsing.parseElectrical(
            from: "230V ~ 50Hz")
        XCTAssertTrue(NameplateParsing
            .sanityVerdicts(for: sane).isEmpty,
            "the sane ratings carry no flags")
    }

    // MARK: E03 - the perspective correction (the D-queue
    // homography reused: the nameplate's four corners to the
    // axis-aligned rectangle)

    func test_E03_perspective_correction_reuses_homography() {
        // the photographed nameplate: a mild perspective (the
        // far edge narrower) - the four corners to the
        // axis-aligned 300x200 target
        let h = TransformEstimation.Homography.fromFour([
            TransformEstimation.PointPair(
                from: (52, 40), to: (0, 0)),
            TransformEstimation.PointPair(
                from: (348, 52), to: (300, 0)),
            TransformEstimation.PointPair(
                from: (340, 240), to: (300, 200)),
            TransformEstimation.PointPair(
                from: (60, 230), to: (0, 200)),
        ])
        XCTAssertNotNil(h)
        // the corners land exactly on the target rectangle
        let corners: [((Double, Double), (Double, Double))] = [
            ((52, 40), (0, 0)), ((348, 52), (300, 0)),
            ((340, 240), (300, 200)), ((60, 230), (0, 200)),
        ]
        for (from, to) in corners {
            let (px, py) = h!.apply(from.0, from.1)
            XCTAssertEqual(px, to.0, accuracy: 1e-6)
            XCTAssertEqual(py, to.1, accuracy: 1e-6)
        }
    }
}
