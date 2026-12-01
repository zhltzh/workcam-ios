// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 B03: the WALL-CLOCK
// GUARD - system-time back-jump / step detection.
//
// THE B01 AUDIT FOUND: TM59's model guards the MONOTONIC chain
// (a reboot breaks it -> UNKNOWN), but nothing watches the WALL
// clock. A user (or a misbehaving NTP client) can move the wall
// clock HOURS between the anchor and the capture - the monotonic
// chain stays unbroken, the extrapolation keeps computing, and
// the wall clock silently disagrees with it.
//
// THE DETECTOR: at anchor time, record the wall-monotonic OFFSET
// (wall - monotonic). At capture time, recompute it. The two
// offsets must agree within the drift budget - a large
// deviation means the WALL clock moved while the monotonic
// clock did not: the system time was changed.
//
// THE HONESTY (B's red line): this detects CHANGE, not intent -
// a legit NTP correction, a timezone-crossing device, and a
// deliberate tamper all produce the same signature. The verdict
// is an ANOMALY WITH EVIDENCE (the signed deviation), never an
// accusation; and it never claims to catch every tampering
// method (nothing below the threshold is proven clean).

import Foundation

public struct WallClockBaseline: Sendable, Equatable {
    public let anchorWall: Date
    public let anchorMonotonicSeconds: Double
    public let bootID: String

    public init(anchorWall: Date,
                anchorMonotonicSeconds: Double,
                bootID: String) {
        self.anchorWall = anchorWall
        self.anchorMonotonicSeconds = anchorMonotonicSeconds
        self.bootID = bootID
    }
}

public enum WallClockVerdictKind: String, Sendable, Equatable {
    case consistent
    case backJump          // the wall clock moved BACKWARD
    case forwardJump       // the wall clock moved FORWARD
    case chainBroken       // reboot: no comparison possible
}

public struct WallClockVerdict: Sendable, Equatable {
    public let kind: WallClockVerdictKind
    /// The signed deviation in seconds (wall - expected).
    public let deviationSeconds: Double?
    public let evidence: String
    public let limitationNote: String

    /// The shared honesty note (B's red line, in the type).
    public static let honestyNote =
        "This detects CHANGE, not intent: a legitimate NTP "
        + "correction and a deliberate tamper produce the same "
        + "signature. A consistent verdict is NOT evidence the "
        + "clock was untouched."
}

/// The default jump threshold: 30s. System NTP micro-stepping
/// stays well under it; any human-scale edit (minutes, hours)
/// lands far over it.
public let wallClockJumpThresholdSeconds = 30.0

/// Check one capture sample against the anchored baseline.
public func checkWallClock(
        baseline: WallClockBaseline,
        sample: ClockSample,
        thresholdSeconds: Double = wallClockJumpThresholdSeconds)
        -> WallClockVerdict {
    // a reboot severs the comparison basis - the monotonic chain
    // is gone, so NO wall judgment is honest here (TM59's
    // UNKNOWN branch owns the estimate; this guard stays silent
    // rather than guessing)
    if sample.bootID != baseline.bootID {
        return WallClockVerdict(
            kind: .chainBroken, deviationSeconds: nil,
            evidence: "boot_id changed: \(baseline.bootID) -> "
                + "\(sample.bootID) - the monotonic chain broke; "
                + "the wall-vs-monotonic comparison has no basis",
            limitationNote: WallClockVerdict.honestyNote)
    }
    let deltaMono = sample.monotonicSeconds
        - baseline.anchorMonotonicSeconds
    guard deltaMono.isFinite, deltaMono >= 0 else {
        return WallClockVerdict(
            kind: .chainBroken, deviationSeconds: nil,
            evidence: "monotonic elapsed is non-finite/negative "
                + "(\(deltaMono)) - no comparison basis",
            limitationNote: WallClockVerdict.honestyNote)
    }
    let expectedWall = baseline.anchorWall
        .addingTimeInterval(deltaMono)
    let deviation = sample.wall.timeIntervalSince(expectedWall)
    if abs(deviation) <= thresholdSeconds {
        return WallClockVerdict(
            kind: .consistent, deviationSeconds: deviation,
            evidence: String(format:
                "wall clock agrees with the monotonic-anchored "
                + "expectation within %.3fs (deviation %.3fs, "
                + "threshold %.0fs)", thresholdSeconds,
                deviation, thresholdSeconds),
            limitationNote: WallClockVerdict.honestyNote)
    }
    let kind: WallClockVerdictKind =
        deviation < 0 ? .backJump : .forwardJump
    return WallClockVerdict(
        kind: kind, deviationSeconds: deviation,
        evidence: String(format:
            "WALL CLOCK %@ by %.0fs relative to the monotonic "
            + "chain (deviation %.1fs exceeds the %.0fs "
            + "threshold): the system time CHANGED between the "
            + "anchor and the capture",
            kind == .backJump ? "moved BACK" : "moved FORWARD",
            abs(deviation), abs(deviation), thresholdSeconds),
        limitationNote: WallClockVerdict.honestyNote)
}
