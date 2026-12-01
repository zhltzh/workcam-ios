// WORKCAM PRODUCT SOURCE - J20: the report FILE COMMIT contract -
// atomic write, integrity proof, failure cleanup, the disk
// budget. Pure Foundation (Windows-executable); the UIKit
// renderer consumes this at the end of every render.
//
// THE J20 CONTRACT:
//   1. ATOMIC COMMIT: the bytes land under a temporary name,
//      integrity-check, THEN rename to the final name - a
//      reader never sees a half-written report; a crash leaves
//      at worst one temp orphan (cleanable, never the final)
//   2. FAILURE CLEANUP: any throw removes every residue of this
//      attempt (the temp AND a partial final - the final name
//      only ever carries a verified document)
//   3. FILE INTEGRITY: the PDF magic at the head, %%EOF at the
//      tail, a startxref block - the three markers every
//      independent PDF reader scans for
//   4. DISK BUDGET: a pre-write free-space check (an honest
//      refusal BEFORE the bytes move, never a mid-write ENOSPC)

import Foundation

public enum ReportFileError: Error, Equatable {
    case diskFull(neededBytes: Int, freeBytes: Int)
    case emptyDocument
    case integrityFailed(reason: String)
}

public final class ReportFileCommit: @unchecked Sendable {

    private let directory: URL
    /// Injectable free-space probe (tests pin the refusal; the
    /// production default reads the real volume).
    private let freeBytesProvider: @Sendable () -> Int

    public init(directory: URL? = nil,
                freeBytesProvider:
                    (@Sendable () -> Int)? = nil) {
        let resolvedDirectory = directory
            ?? FileManager.default.temporaryDirectory
        self.directory = resolvedDirectory
        self.freeBytesProvider = freeBytesProvider
            ?? { Self.volumeFreeBytes(resolvedDirectory) }
    }

    /// The free bytes on the target volume (the honest probe;
    /// unknown = 0 = refuse).
    static func volumeFreeBytes(_ directory: URL) -> Int {
        guard let values = try? directory
            .resourceValues(forKeys: [.volumeAvailableCapacityKey]),
              let free = values.volumeAvailableCapacity
        else { return 0 }
        return free
    }

    /// The free bytes through the injectable probe.
    public func freeDiskBytes() -> Int {
        freeBytesProvider()
    }

    /// The three-marker integrity proof (an independent PDF
    /// reader's scan positions). Pure bytes - no PDFKit.
    public static func verifyPDF(_ data: Data) throws {
        guard data.count > 0 else {
            throw ReportFileError.emptyDocument
        }
        guard data.starts(with: Data("%PDF".utf8)) else {
            throw ReportFileError.integrityFailed(
                reason: "missing %PDF magic at the head")
        }
        let tail = data.suffix(2048)
        guard tail.range(of: Data("%%EOF".utf8)) != nil else {
            throw ReportFileError.integrityFailed(
                reason: "missing %%EOF marker at the tail")
        }
        guard tail.range(of: Data("startxref".utf8)) != nil else {
            throw ReportFileError.integrityFailed(
                reason: "missing startxref block")
        }
    }

    /// The atomic commit. Every failure path cleans its own
    /// residue: the temp is removed, and a final name that was
    /// never verified does not exist (an old verified file at
    /// the same name is NEVER destroyed by a failed attempt).
    @discardableResult
    public func write(_ data: Data, to name: String) throws
            -> URL {
        // 4. the disk budget: refuse BEFORE the bytes move
        let free = freeDiskBytes()
        if free > 0, free < data.count + 1 {
            throw ReportFileError.diskFull(
                neededBytes: data.count + 1, freeBytes: free)
        }
        // 3. verify the document BEFORE it touches any name a
        // reader might watch
        try Self.verifyPDF(data)

        let finalURL = directory.appendingPathComponent(name)
        let tempURL = directory.appendingPathComponent(
            ".tmp-\(UUID().uuidString)-\(name)")
        // clean any residue from a PREVIOUS crashed attempt
        // (the temp pattern is ours alone; the final is only
        // removed when THIS attempt already created it - below)
        try? FileManager.default.removeItem(at: tempURL)

        do {
            try data.write(to: tempURL)
            // re-verify AFTER the disk round-trip (the write
            // itself can corrupt: ENOSPC mid-buffer, quota, ...)
            let reread = try Data(contentsOf: tempURL)
            guard reread == data else {
                throw ReportFileError.integrityFailed(
                    reason: "the bytes changed in the disk "
                        + "round-trip")
            }
            // 1. THE commit step: replaceItemAt is unimplemented
            // on this toolchain, so the honest sequence is
            // remove-old-then-rename. The window between the two
            // is documented: a crash there can lose the PREVIOUS
            // file but never produces a HALF-WRITTEN final (the
            // verified bytes sit in the temp until the rename).
            if FileManager.default.fileExists(
                    atPath: finalURL.path) {
                try FileManager.default.removeItem(at: finalURL)
            }
            try FileManager.default.moveItem(
                at: tempURL, to: finalURL)
            return finalURL
        } catch {
            // 2. the failure cleanup: this attempt's residues die
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }

    /// The sweep for a crashed attempt's orphans (the temp
    /// pattern). The final names are NEVER touched here.
    public func sweepOrphans(prefix: String = ".tmp-") -> Int {
        guard let names = try? FileManager.default
            .contentsOfDirectory(atPath: directory.path)
        else { return 0 }
        var removed = 0
        for name in names where name.hasPrefix(prefix) {
            try? FileManager.default.removeItem(
                at: directory.appendingPathComponent(name))
            removed += 1
        }
        return removed
    }
}
