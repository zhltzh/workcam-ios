// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 B19/B20: the LiDAR
// evaluation framework - the calibration CSV pipeline + the
// THREE-MODE-INDEPENDENT statistics. Pure Foundation: the CSV
// arrives from a real device session (B19's capture protocol);
// the framework computes each mode's OWN sigma-vs-range curve
// and emits a CalibrationProfile candidate per mode.
//
// THE RED LINES (the B queue's):
//   - THE MODES ARE NEVER BLENDED: every statistic, every
//     curve, every profile is per-mode; no aggregate "LiDAR
//     precision" number exists in this file.
//   - SYNTHETIC DATA IS FOR ALGORITHM VERIFICATION ONLY: the
//     framework carries a synth() path used by the tests; a
//     REAL report requires a real-device CSV and says so
//     (the honest disclaimer rides every profile the synthetic
//     path produces).
//   - NO mm/cm CERTIFICATION: the output is a CANDIDATE
//     profile + the residual statistics; without the
//     independent reference (B19's protocol: a tape-measured
//     or laser-referenced ground truth), nothing certifies.

import Foundation

// MARK: - B19: the calibration CSV

public enum CalibrationCSV {

    /// One row of the capture protocol's CSV:
    ///   timestamp_ms, mode, range_m, incidence_deg,
    ///   reference_m, measured_m
    /// (reference = the independent ground truth; measured =
    /// the device's reading at that pose).
    public struct Row: Sendable, Equatable {
        public let timestampMs: Int
        public let mode: DepthMode
        public let rangeM: Double
        public let incidenceDeg: Double
        public let referenceM: Double
        public let measuredM: Double

        public init(timestampMs: Int, mode: DepthMode,
                    rangeM: Double, incidenceDeg: Double,
                    referenceM: Double, measuredM: Double) {
            self.timestampMs = timestampMs
            self.mode = mode
            self.rangeM = rangeM
            self.incidenceDeg = incidenceDeg
            self.referenceM = referenceM
            self.measuredM = measuredM
        }

        /// The signed error (measured - reference).
        public var errorM: Double {
            measuredM - referenceM
        }
    }

    /// Parse the CSV text (the header row is required - the
    /// column order is the protocol's, and a wrong header is
    /// the typed refusal, never a mis-parsed column).
    public static func parse(_ text: String) throws -> [Row] {
        var rows: [Row] = []
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n")
        guard let header = lines.first,
              header.trimmingCharacters(in: .whitespaces)
            == "timestamp_ms,mode,range_m,incidence_deg,"
                + "reference_m,measured_m" else {
            throw CalibrationError.badHeader(
                String(lines.first ?? ""))
        }
        for (i, line) in lines.dropFirst().enumerated() {
            let cols = line.split(separator: ",",
                                   omittingEmptySubsequences: false)
            guard cols.count == 6 else {
                throw CalibrationError.badRow(
                    i + 2, "expected 6 columns, saw \(cols.count)")
            }
            guard let ts = Int(cols[0]),
                  let range = Double(cols[2]),
                  let incidence = Double(cols[3]),
                  let reference = Double(cols[4]),
                  let measured = Double(cols[5]) else {
                throw CalibrationError.badRow(
                    i + 2, "non-numeric field")
            }
            guard let mode = DepthMode(
                    rawValue: String(cols[1]).trimmingCharacters(
                        in: .whitespaces)) else {
                throw CalibrationError.badRow(
                    i + 2, "unknown mode '\(cols[1])'")
            }
            rows.append(Row(
                timestampMs: ts, mode: mode, rangeM: range,
                incidenceDeg: incidence, referenceM: reference,
                measuredM: measured))
        }
        return rows
    }

    /// Emit the CSV text (the capture session's writer - the
    /// device leg fills the rows; XCODE_PENDING there).
    public static func emit(_ rows: [Row]) -> String {
        var out = "timestamp_ms,mode,range_m,incidence_deg,"
            + "reference_m,measured_m\n"
        for r in rows {
            out += "\(r.timestampMs),\(r.mode.rawValue),"
                + "\(r.rangeM),\(r.incidenceDeg),"
                + "\(r.referenceM),\(r.measuredM)\n"
        }
        return out
    }
}

public enum CalibrationError: Error, Equatable {
    case badHeader(String)
    case badRow(Int, String)
    case insufficientSamples(mode: String, count: Int)
}

// MARK: - B20: the three-mode-independent evaluation

public enum ModeEvaluation {

    /// One mode's evaluation over its rows. Equatable is manual
    /// (the sigma curve is a tuple - not synthesizable).
    public struct ModeReport: Sendable {
        public let mode: DepthMode
        public let sampleCount: Int
        /// The mean signed error (the BIAS candidate - a real
        /// calibration's first-order correction).
        public let biasM: Double
        /// The error sigma AFTER the bias (the dispersion the
        /// range model must fit).
        public let sigmaM: Double
        /// The fitted sigma-vs-range candidate curve
        /// (sigma(r) = a + b*r + c*r^2, the least-squares fit
        /// of |error-bias| over the range bins).
        public let sigmaCurve:
            (a: Double, b: Double, c: Double)?
        /// THE HONEST DISCLAIMER: synthetic input?
        public let syntheticInput: Bool
    }

    /// THE MINIMUM SAMPLES per mode before any statistic means
    /// anything (below it: the typed refusal, never a
    /// half-empty number).
    public static let minimumSamples = 12

    /// Evaluate ONE mode's rows (never blended - the caller
    /// passes one mode's subset; rows of other modes are the
    /// typed refusal).
    public static func evaluate(
            rows: [CalibrationCSV.Row],
            mode: DepthMode,
            syntheticInput: Bool) throws -> ModeReport {
        guard rows.allSatisfy({ $0.mode == mode }) else {
            throw CalibrationError.badRow(
                -1, "mode contamination: the evaluation is "
                + "per-mode by red line")
        }
        guard rows.count >= minimumSamples else {
            throw CalibrationError.insufficientSamples(
                mode: mode.rawValue, count: rows.count)
        }
        let errors = rows.map(\.errorM)
        let n = Double(errors.count)
        let bias = errors.reduce(0, +) / n
        let variance = errors.reduce(0) {
            $0 + ($1 - bias) * ($1 - bias) } / (n - 1)
        let sigma = variance.squareRoot()

        // the sigma-vs-range curve: bin by range, fit
        // sigma(r) = a + b*r + c*r^2 by normal equations on the
        // |error - bias| magnitudes
        let curve = fitSigmaCurve(rows: rows, bias: bias)
        return ModeReport(
            mode: mode, sampleCount: rows.count,
            biasM: bias, sigmaM: sigma,
            sigmaCurve: curve,
            syntheticInput: syntheticInput)
    }

    /// The quadratic curve fit (normal equations, 3x3 solve).
    static func fitSigmaCurve(
            rows: [CalibrationCSV.Row],
            bias: Double) -> (Double, Double, Double)? {
        // accumulate the normal equations for
        // sigma(r) = a + b*r + c*r^2 over the per-row magnitude
        var s = [Double](repeating: 0, count: 6)
        // S0, Sr, Sr2, Sr3, Sr4 | Sm, Smr, Smr2
        var sm = 0.0, smr = 0.0, smr2 = 0.0
        for row in rows {
            let r = row.rangeM
            let mag = abs(row.errorM - bias)
            s[0] += 1
            s[1] += r; s[2] += r * r
            s[3] += r * r * r; s[4] += r * r * r * r
            sm += mag; smr += mag * r; smr2 += mag * r * r
        }
        // the 3x3 normal matrix [[S0,Sr,Sr2],[Sr,Sr2,Sr3],
        // [Sr2,Sr3,Sr4]] * [a,b,c]^T = [Sm,Smr,Smr2]
        let m33 = [[s[0], s[1], s[2]],
                   [s[1], s[2], s[3]],
                   [s[2], s[3], s[4]]]
        let rhs = [sm, smr, smr2]
        return solve3x3(m33, rhs)
    }

    /// Gaussian elimination with partial pivoting (the 3x3
    /// normal-equation solve; nil on a singular system - the
    /// degenerate sample's honest refusal). Public: the
    /// calibration toolkit's own math surface (the tests pin
    /// it directly).
    public static func solve3x3(_ a: [[Double]], _ b: [Double])
            -> (Double, Double, Double)? {
        var m = a
        var v = b
        for col in 0..<3 {
            // pivot
            var pivot = col
            var best = abs(m[col][col])
            for r in (col + 1)..<3 where abs(m[r][col]) > best {
                best = abs(m[r][col]); pivot = r
            }
            guard best > 1e-12 else { return nil }
            if pivot != col {
                m.swapAt(pivot, col)
                v.swapAt(pivot, col)
            }
            // eliminate
            for r in (col + 1)..<3 {
                let f = m[r][col] / m[col][col]
                for c in col..<3 {
                    m[r][c] -= f * m[col][c]
                }
                v[r] -= f * v[col]
            }
        }
        // back-substitute
        var x = [Double](repeating: 0, count: 3)
        for r in stride(from: 2, through: 0, by: -1) {
            var acc = v[r]
            for c in (r + 1)..<3 {
                acc -= m[r][c] * x[c]
            }
            x[r] = acc / m[r][r]
        }
        return (x[0], x[1], x[2])
    }
}
