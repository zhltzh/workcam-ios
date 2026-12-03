// UO-01 H19 (the G09 residue): the three-mode measurement
// calibration model. THE HARD RULES THIS ENCODES:
//   - the THREE modes (raycast / sceneDepth / smoothedSceneDepth)
//     are calibrated INDEPENDENTLY - never a shared factor, never
//     a pooled statistic (the task sheet's explicit rule)
//   - a verdict needs n >= 5 samples; below that the state is
//     honest "collecting" - never a premature factor
//   - the application gate: the median-relative RMSE decides -
//     < 5% the mode may call itself calibrated, < 10% it stays
//     usable-uncalibrated, >= 10% the factor is REFUSED (a bad
//     calibration is worse than none)
//   - the samples carry their provenance (the reference
//     instrument + the note) for the evaluation record

import Foundation

public enum CalibrationMode: String, Sendable, CaseIterable,
                             Codable {
    case raycast
    case sceneDepth
    case smoothedSceneDepth

    public var label: String {
        switch self {
        case .raycast: return "Raycast"
        case .sceneDepth: return "Scene Depth"
        case .smoothedSceneDepth: return "Smoothed Scene Depth"
        }
    }
}

public struct CalibrationSample: Sendable, Equatable, Codable {
    public let knownMeters: Double
    public let measuredMeters: Double
    public let instrument: String
    public let note: String
    public let timestamp: Date

    public init(knownMeters: Double, measuredMeters: Double,
                instrument: String, note: String = "",
                timestamp: Date = Date()) {
        self.knownMeters = knownMeters
        self.measuredMeters = measuredMeters
        self.instrument = instrument
        self.note = note
        self.timestamp = timestamp
    }
}

public enum CalibrationVerdict: Sendable, Equatable {
    /// Below the minimum sample count - keep collecting.
    case collecting(have: Int, need: Int)
    /// The gate passed - the factor may apply to this mode.
    case calibrated(n: Int, biasMeters: Double,
                    rmseMeters: Double, scaleFactor: Double,
                    medianRelativeRmse: Double)
    /// 5%..10% - the factor is recorded but the UI keeps the
    /// "geometric, not accuracy-certified" label.
    case usableUncalibrated(n: Int, medianRelativeRmse: Double)
    /// >= 10% - applying this factor would manufacture
    /// precision; refused.
    case refused(n: Int, medianRelativeRmse: Double)
}

/// One mode's calibration state machine (the three modes each
/// own one instance - the tool never pools across modes).
public struct CalibrationSession: Sendable, Equatable {
    public let mode: CalibrationMode
    public private(set) var samples: [CalibrationSample] = []

    public static let minimumSamples = 5
    /// The gate thresholds (median-relative RMSE).
    public static let calibratedBelow = 0.05
    public static let usableBelow = 0.10

    public init(mode: CalibrationMode) {
        self.mode = mode
    }

    public mutating func add(_ sample: CalibrationSample) {
        // a non-positive leg is a recording mistake: refuse it
        // from the statistics rather than poisoning the factor
        guard sample.knownMeters > 0,
              sample.measuredMeters > 0 else { return }
        samples.append(sample)
    }

    public func verdict() -> CalibrationVerdict {
        guard samples.count >= Self.minimumSamples else {
            return .collecting(have: samples.count,
                               need: Self.minimumSamples)
        }
        let bias = samples.reduce(0.0) { $0
            + $1.measuredMeters - $1.knownMeters }
            / Double(samples.count)
        let rmse = (samples.reduce(0.0) {
            let e = $1.measuredMeters - $1.knownMeters
            return $0 + e * e } / Double(samples.count))
            .squareRoot()
        // the scale factor: the MEDIAN of known/measured - one
        // outlier leg cannot drag it (the robust choice)
        let ratios = samples.map {
            $0.knownMeters / $0.measuredMeters }.sorted()
        let mid = ratios.count / 2
        let factor = ratios.count % 2 == 1
            ? ratios[mid]
            : (ratios[mid - 1] + ratios[mid]) / 2
        let knownSorted = samples.map(\.knownMeters).sorted()
        let knownMedian = knownSorted[knownSorted.count / 2]
        let rel = knownMedian > 0 ? rmse / knownMedian : .infinity
        if rel < Self.calibratedBelow {
            return .calibrated(n: samples.count,
                               biasMeters: bias,
                               rmseMeters: rmse,
                               scaleFactor: factor,
                               medianRelativeRmse: rel)
        }
        if rel < Self.usableBelow {
            return .usableUncalibrated(n: samples.count,
                                       medianRelativeRmse: rel)
        }
        return .refused(n: samples.count,
                        medianRelativeRmse: rel)
    }

    /// The B19 protocol CSV: one header + one row per sample
    /// (mode,known_m,measured_m,instrument,note,timestamp_iso).
    /// The export is the evaluation record's raw material.
    public func csv() -> String {
        var out = "mode,known_m,measured_m,instrument,note,"
            + "timestamp\n"
        let iso = ISO8601DateFormatter()
        for s in samples {
            let note = s.note.contains(",")
                ? "\"" + s.note + "\"" : s.note
            let inst = s.instrument.contains(",")
                ? "\"" + s.instrument + "\"" : s.instrument
            out += "\(mode.rawValue),\(s.knownMeters),"
                + "\(s.measuredMeters),\(inst),\(note),"
                + "\(iso.string(from: s.timestamp))\n"
        }
        return out
    }
}
