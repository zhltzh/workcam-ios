// UO-01 E06 rule tests: the orphan-file audit - the classifier
// is exact set math (orphans / dangling / malformed / the
// referenced count), the digest-name contract holds, and the
// QUARANTINE moves REAL files on a REAL temporary store:
// idempotent, manifest-writing, and NEVER deleting anything.

import XCTest
@testable import WorkCamSync

final class OrphanFileAuditTests: XCTestCase {

    private let hex64 = String(repeating: "ab", count: 32)
    private let hex64b = String(repeating: "cd", count: 32)

    func test_the_classifier_separates_all_four_kinds() {
        let onDisk: Set<String> = [
            hex64,          // referenced - stays
            hex64b,         // orphan - no row points here
            "notes.txt",    // malformed name - reported
        ]
        let referenced: Set<String> = [hex64,
            String(repeating: "ef", count: 32)]   // claimed, absent
        let claimingOnDisk: Set<String> = [hex64,
            String(repeating: "ef", count: 32)]
        let v = OrphanFileAudit.classify(
            onDisk: onDisk, referenced: referenced,
            claimingOnDisk: claimingOnDisk)
        XCTAssertEqual(v.orphanDigests, [hex64b])
        XCTAssertEqual(v.danglingReferences,
            [String(repeating: "ef", count: 32)])
        XCTAssertEqual(v.malformedNames, ["notes.txt"])
        XCTAssertEqual(v.referencedCount, 1)
    }

    func test_the_digest_name_contract() {
        XCTAssertTrue(OrphanFileAudit.isDigestName(hex64))
        XCTAssertFalse(OrphanFileAudit.isDigestName(
            String(repeating: "AB", count: 32)),
            "uppercase is not the store's name shape")
        XCTAssertFalse(OrphanFileAudit.isDigestName(
            String(repeating: "g", count: 64)))
        XCTAssertFalse(OrphanFileAudit.isDigestName(
            String(repeating: "a", count: 63)))
        XCTAssertFalse(OrphanFileAudit.isDigestName(""))
    }

    func test_quarantine_moves_real_files_never_deletes() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
            .appendingPathComponent("orphan-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        let originals = tmp.appendingPathComponent("Originals")
        let shard = originals.appendingPathComponent("ab")
        try? fm.createDirectory(at: shard,
                                withIntermediateDirectories: true)
        let src = shard.appendingPathComponent("\(hex64).jpg")
        try Data([1, 2, 3]).write(to: src)

        let rows = try OrphanFileAudit.quarantine(
            orphanDigests: [hex64],
            originalsRoot: originals, base: tmp)
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows[0].moved)
        // MOVED: the source is gone, the quarantine copy exists,
        // and NOTHING was deleted
        XCTAssertFalse(fm.fileExists(atPath: src.path))
        XCTAssertTrue(fm.fileExists(atPath: rows[0].movedTo))
        let data = try Data(contentsOf:
            URL(fileURLWithPath: rows[0].movedTo))
        XCTAssertEqual(data, Data([1, 2, 3]))
        // the manifest landed beside it
        let stamp = String(ISO8601DateFormatter()
            .string(from: Date()).prefix(10))
        let manifest = tmp.appendingPathComponent("Quarantine")
            .appendingPathComponent(stamp, isDirectory: true)
            .appendingPathComponent("manifest.json")
        XCTAssertTrue(fm.fileExists(atPath: manifest.path))
    }

    func test_quarantine_is_idempotent_and_reports_missing() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
            .appendingPathComponent("orphan-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        let originals = tmp.appendingPathComponent("Originals")
        try? fm.createDirectory(
            at: originals.appendingPathComponent("ab"),
            withIntermediateDirectories: true)
        let src = originals.appendingPathComponent("ab")
            .appendingPathComponent("\(hex64).jpg")
        try Data([9]).write(to: src)

        // run 1: the real move
        let first = try OrphanFileAudit.quarantine(
            orphanDigests: [hex64, hex64b],
            originalsRoot: originals, base: tmp)
        XCTAssertEqual(first.count, 2)
        XCTAssertTrue(first[0].moved)      // hex64 moved
        XCTAssertFalse(first[1].moved)     // hex64b never existed
        // run 2: hex64 is already gone - a missing source is
        // REPORTED (moved=false), never fatal, never re-moved
        let second = try OrphanFileAudit.quarantine(
            orphanDigests: [hex64],
            originalsRoot: originals, base: tmp)
        XCTAssertEqual(second.count, 1)
        XCTAssertFalse(second[0].moved)
        // and run 2 did NOT create a duplicate folder problem:
        // the quarantine file still exists exactly once
        XCTAssertTrue(fm.fileExists(atPath: second[0].movedTo))
    }

    func test_malformed_names_are_never_moved() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory
            .appendingPathComponent("orphan-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        let originals = tmp.appendingPathComponent("Originals")
        try? fm.createDirectory(
            at: originals.appendingPathComponent("xx"),
            withIntermediateDirectories: true)
        let odd = originals.appendingPathComponent("xx")
            .appendingPathComponent("not-a-digest.jpg")
        try Data([1]).write(to: odd)
        // a malformed digest is refused from the MOVE list
        let rows = try OrphanFileAudit.quarantine(
            orphanDigests: ["not-a-digest"],
            originalsRoot: originals, base: tmp)
        XCTAssertTrue(rows.isEmpty,
            "malformed names must never enter the quarantine")
        // the odd file itself is untouched
        XCTAssertTrue(fm.fileExists(atPath: odd.path))
    }
}
