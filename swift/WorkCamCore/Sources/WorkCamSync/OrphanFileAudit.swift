// UO-01 E06 (the named honest residue): the orphan-file audit
// and the SAFE QUARANTINE. The digest-addressed store
// (Originals/<shard>/<digest>.jpg) can accumulate files no
// database row references - a capture that crashed after the
// byte write but before the commit, a deleted project's rows
// with files kept, a manual copy. THE RED LINE from the task
// sheet rides every function here: an unrecognized original is
// QUARANTINED, NEVER DELETED ("不得自动删除无法识别的原始
// 证据") - the quarantine is a MOVE into a dated folder plus a
// manifest, reversible by hand.
//
// The CLASSIFIER is pure set math (Windows-verified); the MOVE
// takes an injected file-manager base so the tests run REAL
// file operations on real temporary directories.

import Foundation

public struct OrphanFileAudit: Sendable, Equatable {

    public struct Verdict: Sendable, Equatable {
        /// On disk but NO photo row references the digest -
        /// quarantine candidates (never deletions).
        public let orphanDigests: [String]
        /// Photo rows claiming on-disk bytes whose digest is
        /// ABSENT from the store - the dangling-reference report
        /// (E07's direction; surfaced here in one pass).
        public let danglingReferences: [String]
        /// Files that cannot be a digest address at all (wrong
        /// name shape) - reported, never touched by the move.
        public let malformedNames: [String]
        public let referencedCount: Int
    }

    /// The classifier: `onDisk` is the set of digest-named files
    /// found under the store; `referenced` is the set of
    /// original_sha256 values from the photos table; `claimingOnDisk`
    /// is the subset of rows with has_original_on_disk = 1.
    public static func classify(
            onDisk: Set<String>,
            referenced: Set<String>,
            claimingOnDisk: Set<String>) -> Verdict {
        // a digest name is 64 hex chars; anything else in the
        // tree is reported as malformed, never classified further
        let wellFormed = onDisk.filter { isDigestName($0) }
        let malformed = onDisk.subtracting(wellFormed).sorted()
        return Verdict(
            orphanDigests: wellFormed
                .subtracting(referenced).sorted(),
            danglingReferences: claimingOnDisk
                .subtracting(onDisk).sorted(),
            malformedNames: malformed,
            referencedCount: wellFormed
                .intersection(referenced).count)
    }

    /// 64 lowercase hex characters - the SHA-256 name contract.
    public static func isDigestName(_ name: String) -> Bool {
        name.count == 64
            && name.allSatisfy {
                ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }
    }

    /// The quarantine MOVE: each orphan travels to
    /// <base>/Quarantine/<ISO-date>/<digest>.jpg, and a
    /// manifest.json records WHAT moved and WHY (the hand-undo
    /// record). Idempotent: an already-quarantined digest is
    /// skipped; a missing source is reported, never fatal.
    /// Returns the manifest rows (also written to the folder).
    public static func quarantine(
            orphanDigests: [String],
            originalsRoot: URL,
            base: URL,
            fileManager: FileManager = .default) throws
            -> [(digest: String, movedTo: String, moved: Bool)] {
        let iso = ISO8601DateFormatter()
        let stamp = iso.string(from: Date())
            .prefix(10)      // the date, not the instant
        let folder = base.appendingPathComponent("Quarantine")
            .appendingPathComponent(String(stamp),
                                    isDirectory: true)
        try fileManager.createDirectory(
            at: folder, withIntermediateDirectories: true)
        var rows: [(digest: String, movedTo: String, moved: Bool)] = []
        for digest in orphanDigests {
            guard isDigestName(digest) else { continue }
            let shard = String(digest.prefix(2))
            let src = originalsRoot.appendingPathComponent(shard)
                .appendingPathComponent("\(digest).jpg")
            let dst = folder.appendingPathComponent(
                "\(digest).jpg")
            guard fileManager.fileExists(atPath: src.path) else {
                rows.append((digest, dst.path, false))
                continue
            }
            if fileManager.fileExists(atPath: dst.path) {
                // already quarantined (a prior run): idempotent skip
                rows.append((digest, dst.path, false))
                continue
            }
            try fileManager.moveItem(at: src, to: dst)
            rows.append((digest, dst.path, true))
        }
        // the manifest: the hand-undo record (JSON, one row per
        // digest - a small file even at scale)
        let manifest = rows.map {
            ["digest": $0.digest, "movedTo": $0.movedTo,
             "moved": $0.moved ? "true" : "false"] as [String: String]
        }
        if let data = try? JSONSerialization.data(
                withJSONObject: manifest),
           let text = String(data: data, encoding: .utf8) {
            try? text.write(
                to: folder.appendingPathComponent("manifest.json"),
                atomically: true, encoding: .utf8)
        }
        return rows
    }
}
