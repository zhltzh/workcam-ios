// WORKCAM PRODUCT SOURCE - B11/B14: the photo filter engine.
// Windows-owned product file, moved INTO the package (pure
// logic: PhotoRecord + Calendar math) so the REAL Windows test
// suite executes the dayline/queue/archive rules - the app file
// (PhotoManagement.swift) keeps only the SwiftUI surfaces.

import Foundation

// MARK: - the filter model (date + trust state)

/// The filter vocabulary - honest states only (no fabricated
/// categories). A filter that matches nothing shows the empty
/// state, never a fabricated row.
public enum PhotoFilter: Hashable {
    case all
    case untagged
    case queuedForSync        // a REAL unconfirmed outbox op
    case today               // capturedAt is today (device time)
    case withLocation
    case archived            // B14: the archived view (restore)

    public var label: String {
        switch self {
        case .all: return "All"
        case .untagged: return "Untagged"
        case .queuedForSync: return "Queued"
        case .today: return "Today"
        case .withLocation: return "With Location"
        case .archived: return "Archived"
        }
    }
}

public enum PhotoFilterEngine {
    /// - Parameter pendingSyncIDs: the photo IDs with a REAL
    ///   unconfirmed outbox operation (B11: the Queued filter
    ///   reads the sync queue, never a fabricated flag).
    /// The archived population only appears under .archived;
    /// every other chip works on the active photos.
    public static func apply(_ filter: PhotoFilter,
                             to photos: [PhotoRecord],
                             pendingSyncIDs: Set<String> = [],
                             now: Date = Date()) -> [PhotoRecord] {
        switch filter {
        case .archived:
            return photos.filter { $0.state == "archived" }
        default:
            let active = photos.filter {
                $0.state != "archived" }
            switch filter {
            case .all:
                return active
            case .untagged:
                return active.filter {
                    $0.tags.isEmpty && $0.note.isEmpty }
            case .queuedForSync:
                return active.filter {
                    pendingSyncIDs.contains($0.photoID) }
            case .today:
                let cal = Calendar.current
                return active.filter { p in
                    guard let t = p.capturedAt else {
                        return false }
                    return cal.isDate(t, inSameDayAs: now)
                }
            case .withLocation:
                return active.filter { $0.capturedAt != nil }
            case .archived:
                return []     // unreachable (handled above)
            }
        }
    }
}
