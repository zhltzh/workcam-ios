// TM-06 B07: timezone / DST change isolation for time claims.
//
// The rule being enforced: a timezone or DST transition changes
// the LOCAL WALL LABEL ONLY - it can never be allowed to look
// like time moved. All comparison math happens on absolute time
// (UTC instants); the local label is metadata for display.
// The honest-copy rules follow the SettingsReference discipline.
//
// REAL Windows compile + tests. Mac injects real TimeZone data.

import Foundation

public enum TimezoneIsolationError: Error, Equatable {
    case nonFiniteInstant
    case ambiguousLocalLabel(label: String)
}

public struct TimeClaim: Sendable, Equatable {
    /// The ABSOLUTE instant - the only thing any comparison uses.
    public let instant: Date
    /// The offset that was in effect AT CAPTURE, in seconds east
    /// of UTC. Signed data: it explains the label the user saw.
    public let captureOffsetSeconds: Int
    /// The zone identifier at capture (e.g. "Europe/Madrid").
    public let captureZoneID: String

    public init(instant: Date, offsetSeconds: Int,
                zoneID: String) {
        self.instant = instant
        self.captureOffsetSeconds = offsetSeconds
        self.captureZoneID = zoneID
    }

    /// The local label the user saw - DISPLAY ONLY. Two captures
    /// an hour apart may share a label across a DST fall-back;
    /// the instant is the fact, the label is the story.
    public var localLabelHint: String {
        let sign = captureOffsetSeconds < 0 ? "-" : "+"
        let absOff = abs(captureOffsetSeconds)
        return String(
            format: "UTC%@%02d:%02d (%@)", sign,
            absOff / 3600, (absOff % 3600) / 60, captureZoneID)
    }
}

public enum TimezoneIsolation {

    /// Ordering/comparison uses INSTANTS ONLY. The offset data
    /// rides along untouched - a TZ change can never reorder
    /// history.
    public static func orderedByInstant(
        _ claims: [TimeClaim]) -> [TimeClaim] {
        claims.sorted { $0.instant < $1.instant }
    }

    /// Elapsed time between two claims is INSTANT distance -
    /// completely independent of any offset/DST change between
    /// them. (A fall-back hour does NOT make it look like the
    /// photos were taken an hour apart when the camera fired
    /// twice a minute.)
    public static func elapsedSeconds(
        from: TimeClaim, to: TimeClaim) throws -> Double {
        let a = from.instant.timeIntervalSince1970
        let b = to.instant.timeIntervalSince1970
        guard a.isFinite, b.isFinite else {
            throw TimezoneIsolationError.nonFiniteInstant
        }
        return b - a
    }

    /// Did the ZONE/offset CHANGE between the two claims? This is
    /// an annotation fact (the UI may show 'captured before/after
    /// a timezone change') - it NEVER affects any math above.
    public static func offsetChanged(
        from: TimeClaim, to: TimeClaim) -> Bool {
        from.captureOffsetSeconds != to.captureOffsetSeconds
            || from.captureZoneID != to.captureZoneID
    }

    /// Honest copy for a TZ-change annotation. Says what changed
    /// and what it does NOT mean.
    public static func changeAnnotation(
        from: TimeClaim, to: TimeClaim) -> String? {
        guard offsetChanged(from: from, to: to) else {
            return nil
        }
        return "Time zone changed between these photos " +
               "(\(from.localLabelHint) -> " +
               "\(to.localLabelHint)). " +
               "Ordering and elapsed time use absolute " +
               "time and are unaffected."
    }

    /// DST spring-forward/fall-back detection over a series: the
    /// offset delta between consecutive claims, reported as data.
    public static func dstTransitions(
        _ claims: [TimeClaim]) -> [(index: Int, deltaSeconds: Int)] {
        let ordered = orderedByInstant(claims)
        var out: [(Int, Int)] = []
        for i in 1..<ordered.count {
            let delta = ordered[i].captureOffsetSeconds
                - ordered[i - 1].captureOffsetSeconds
            if delta != 0 {
                out.append((i, delta))
            }
        }
        return out
    }
}
