// TM-05 C03: capture-time location snapshot pinning + freshness.
// The advisory layer over CaptureContext: it never deletes data and
// never auto-downgrades evidence - it REPORTS the snapshot age so
// the UI/verifier can label honestly. REAL Windows execution.

import Foundation
import WorkCamModels

public enum LocationSnapshotVerdict: Codable, Sendable,
                                      Equatable {
    /// fix sampled <= 15s before the shutter: current snapshot.
    case fresh
    /// <= 60s: usable, labeled with its age (advisory).
    case acceptable(ageSeconds: Double)
    /// > 60s: the fix predates the shot meaningfully - kept, but
    /// the label must say "position fix was N seconds old".
    case stale(ageSeconds: Double)
    /// present WITHOUT a fix time: the age is unknowable - never
    /// presented as fresh.
    case unknownAge
    /// missing-with-reason contexts have nothing to evaluate.
    case notApplicable

    private enum CodingKeys: String, CodingKey {
        case kind, ageSeconds = "age_seconds"
    }
    private enum Kind: String, Codable {
        case fresh, acceptable, stale, unknownAge, notApplicable
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .kind) {
        case .fresh: self = .fresh
        case .acceptable:
            self = .acceptable(
                ageSeconds: try c.decode(Double.self,
                                          forKey: .ageSeconds))
        case .stale:
            self = .stale(
                ageSeconds: try c.decode(Double.self,
                                          forKey: .ageSeconds))
        case .unknownAge: self = .unknownAge
        case .notApplicable: self = .notApplicable
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .fresh:
            try c.encode(Kind.fresh, forKey: .kind)
        case .acceptable(let a):
            try c.encode(Kind.acceptable, forKey: .kind)
            try c.encode(a, forKey: .ageSeconds)
        case .stale(let a):
            try c.encode(Kind.stale, forKey: .kind)
            try c.encode(a, forKey: .ageSeconds)
        case .unknownAge:
            try c.encode(Kind.unknownAge, forKey: .kind)
        case .notApplicable:
            try c.encode(Kind.notApplicable, forKey: .kind)
        }
    }
}

public enum LocationSnapshotPolicy {
    public static let freshMaxAgeSeconds: Double = 15
    public static let acceptableMaxAgeSeconds: Double = 60

    /// Evaluate the pinned snapshot against the context's own
    /// sample time. Clock-rollback hostile: a fix time in the
    /// FUTURE of the shutter is an unknowable age (never negative,
    /// never "extra fresh").
    public static func evaluate(_ context: CaptureContext)
            -> LocationSnapshotVerdict {
        guard case .present(_, _, _, _, let fixTime?)
                = context.location else {
            if case .present = context.location {
                return .unknownAge      // present but no fix time
            }
            return .notApplicable       // missing-with-reason
        }
        let age = context.sampleTime.timeIntervalSince(fixTime)
        guard age >= 0 else {
            return .unknownAge          // fix clocked after shutter
        }
        if age <= freshMaxAgeSeconds {
            return .fresh
        }
        if age <= acceptableMaxAgeSeconds {
            return .acceptable(ageSeconds: age)
        }
        return .stale(ageSeconds: age)
    }

    /// Burst isolation check (C03): photos in one session that
    /// reuse the SAME fix grow its age shot by shot - the verdict
    /// sequence must be non-improving (fresh -> acceptable -> stale
    /// is legal; stale -> fresh with the same fix is impossible).
    public static func burstVerdicts(
        _ contexts: [CaptureContext]) -> [LocationSnapshotVerdict] {
        contexts.map { evaluate($0) }
    }
}
