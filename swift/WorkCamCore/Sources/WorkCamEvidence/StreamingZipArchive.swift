// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 G03/G04/G01/G02: the
// STREAMING zip archive - the export memory-budget fix, now
// with the FULL >4GB format paths.
//
// THE REAL DEFECT THIS CLOSES (found by the I08 work itself):
// the in-memory writers (ZipWriter/Zip64Writer) accumulate the
// WHOLE archive in a Data buffer - a 34k-record export held
// every byte of every photo resident. The streaming archive
// writes each entry to the file handle AS IT COMES: the peak
// memory is ONE CHUNK (the caller's block size), never the
// entry, never the archive.
//
// THE >4GB PATHS (G01/G02 - all three triggers):
//   1. an ENTRY over 0xFFFFFFFF bytes: the local header's size
//      fields carry the 0xFFFFFFFF placeholders + the ZIP64
//      extended-information extra (0x0001: usize 8 + csize 8);
//      the CD entry carries the same extra
//   2. an OFFSET over 0xFFFFFFFF (an entry starting past 4GB of
//      archive): the CD entry's local-header-offset field
//      carries the placeholder + the ZIP64 extra (sizes + the
//      64-bit offset)
//   3. the COUNT boundary (entries > 0xFFFF) and the
//      cd-size/cd-offset overflow: the EOCD64 record + locator
//      + the placeholder EOCD (the layouts Zip64Writer verified
//      at the count boundary; G01/G02 extend them to the byte
//      and offset boundaries)
//
// The data arrives in CHUNKS through a provider (never a whole
// entry in memory); the CRC is incremental over the stream.
// The ZIP mechanics mirror the verified writers (STORED, the
// CRC32 table, the UTF-8 name flag).

import Foundation

public enum StreamingZipError: Error, Equatable {
    case duplicateName(String)
    case nameTooLong(String)
    case emptyArchive
    case ioFailure(String)
    case shortStream(expected: UInt64, got: UInt64)
}

/// Incremental CRC-32/IEEE (the zlib algorithm - the same
/// table ZipWriter.crc32 pins with golden vectors; the streaming
/// form keeps the PRE-final-xor state across chunks).
public struct StreamingCRC32: Sendable {
    private var crc: UInt32 = 0xFFFFFFFF
    // the table is computed once (256 entries - build cost is
    // trivial but pointless to repeat per entry)
    private static let table: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0
                    ? (0xEDB88320 ^ (c >> 1))
                    : (c >> 1)
            }
            return c
        }
    }()

    public init() {}

    public mutating func update(_ data: Data) {
        // the pointer loop keeps the 4GB-scale legs tractable
        // (a Data-iterator loop over 4G bytes is minutes-slow;
        // this form is the same table walk at memory speed)
        let table = Self.table
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var local = crc
            var i = raw.startIndex
            let end = raw.endIndex
            while i < end {
                local = table[Int(
                    (local ^ UInt32(raw[i])) & 0xFF)]
                    ^ (local >> 8)
                i += 1
            }
            crc = local
        }
    }

    public var final: UInt32 {
        crc ^ 0xFFFFFFFF
    }
}

/// A zip archive written DIRECTLY to a file handle, chunk by
/// chunk. The classic EOCD below every boundary; the full ZIP64
/// machinery over any of them (count / entry size / offset).
public final class StreamingZipArchive: @unchecked Sendable {

    private let handle: FileHandle
    private var offset: UInt64 = 0
    private var entries: [Entry] = []
    private var names: Set<String> = []
    private var finalized = false

    private struct Entry {
        let name: String
        let crc: UInt32
        let size: UInt64
        let offset: UInt64
    }

    public init(fileURL: URL) throws {
        FileManager.default.createFile(
            atPath: fileURL.path, contents: nil)
        guard let h = FileHandle(
                forWritingAtPath: fileURL.path) else {
            throw StreamingZipError.ioFailure(
                "cannot open \(fileURL.path) for writing")
        }
        self.handle = h
    }

    deinit {
        try? handle.close()
    }

    /// Add one STORED entry from an in-memory block (the small
    /// convenience path - a manifest, a small photo). Internally
    /// the SAME streaming path as the big entries (one chunk).
    public func addEntry(name: String, data: Data) throws {
        var delivered: UInt64 = 0
        let frozen = data
        try addEntryStream(name: name, byteCount: UInt64(data.count)) {
            _ in
            guard delivered == 0 else { return nil }
            delivered += UInt64(frozen.count)
            return frozen
        }
    }

    /// Add one STORED entry as a CHUNK STREAM (G01's path: a
    /// >4GB entry arrives in caller-sized blocks - the peak
    /// memory is one chunk). `byteCount` is the caller's claim;
    /// the provider returns the next block or nil at the end; a
    /// short stream is the typed refusal (an entry's header
    /// must never lie about its size).
    public func addEntryStream(
            name: String,
            byteCount: UInt64,
            chunkSize: Int = 1 << 20,
            provider: (UInt64) throws -> Data?) throws {
        guard !finalized else {
            throw StreamingZipError.ioFailure(
                "the archive is finalized")
        }
        guard names.insert(name).inserted else {
            throw StreamingZipError.duplicateName(name)
        }
        guard name.utf8.count <= 0xFFFF else {
            throw StreamingZipError.nameTooLong(name)
        }
        // E19: the hostile-name gate - path traversal, absolute
        // paths, drive letters, control characters NEVER enter an
        // archive (Zip Slip).
        if let reason = ZipEntryNamePolicy.refusalReason(name) {
            names.remove(name)
            throw StreamingZipError.ioFailure(
                "\(reason): \(name)")
        }
        let entryOffset = offset
        let sizeOver32 = byteCount > 0xFFFF_FFFF

        // ---- local file header ----
        var head = Data()
        head.appendLE(UInt32(0x04034b50))
        head.appendLE(UInt16(45))          // version needed: 4.5
        head.appendLE(UInt16(0x0800))      // UTF-8 names
        head.appendLE(UInt16(0))           // STORED
        head.appendLE(UInt16(0))           // time
        head.appendLE(UInt16(0))           // date
        head.appendLE(UInt32(0))           // CRC placeholder -
                                             // KNOWN-size STORED
                                             // entries carry
                                             // the real CRC in
                                             // the header (no
                                             // data-descriptor
                                             // ambiguity); it is
                                             // patched after
                                             // the stream below
        head.appendLE(UInt32(truncatingIfNeeded:
            sizeOver32 ? 0xFFFF_FFFF : UInt32(byteCount)))
        head.appendLE(UInt32(truncatingIfNeeded:
            sizeOver32 ? 0xFFFF_FFFF : UInt32(byteCount)))
        head.appendLE(UInt16(name.utf8.count))
        // DEFECT #38's fix (found by the INDEPENDENT reader over
        // the real 4GB artifact): the layout order is
        // nameLen, extraLen, NAME, EXTRA - the extra follows the
        // name, never inside the fixed header.
        head.appendLE(UInt16(sizeOver32 ? 20 : 0))
        head.append(Data(name.utf8))
        if sizeOver32 {
            // the ZIP64 extended-information extra: the REAL
            // sizes in 64-bit form
            head.appendLE(UInt16(0x0001))
            head.appendLE(UInt16(16))       // this field's bytes
            head.appendLE(UInt64(byteCount))
            head.appendLE(UInt64(byteCount))
        }
        let crcFieldOffset = entryOffset + 14
        try write(head)

        // ---- the chunk stream (the incremental CRC) ----
        var crc = StreamingCRC32()
        var delivered: UInt64 = 0
        while true {
            guard let chunk = try provider(delivered) else {
                break
            }
            if chunk.isEmpty { continue }
            // DEFECT #46 (found by the G05 leg itself - a provider
            // that never ends wrote the disk for 566s): a header
            // that DECLARES byteCount must never accept MORE - an
            // overlong stream is the typed refusal (the mirror of
            // shortStream), never an unbounded write.
            let newTotal = delivered + UInt64(chunk.count)
            if newTotal > byteCount {
                throw StreamingZipError.shortStream(
                    expected: byteCount, got: newTotal)
            }
            try write(chunk)
            crc.update(chunk)
            delivered = newTotal
        }
        guard delivered == byteCount else {
            throw StreamingZipError.shortStream(
                expected: byteCount, got: delivered)
        }
        // patch the real CRC into the local header (a KNOWN-size
        // STORED entry's header is the truth - the independent
        // readers verify it against the bytes)
        let saved = offset
        _ = try handle.seek(toOffset: crcFieldOffset)
        var crcLE = Data()
        crcLE.appendLE(crc.final)
        try writeRaw(crcLE)
        _ = try handle.seek(toOffset: saved)

        entries.append(Entry(name: name, crc: crc.final,
                             size: byteCount, offset: entryOffset))
    }

    /// Write the central directory + the terminator. The
    /// classic EOCD when EVERY boundary holds (count 16-bit,
    /// every size/offset 32-bit); the EOCD64 + locator +
    /// placeholder EOCD the moment ANY crosses (count / entry
    /// size / entry offset / cd size / cd offset).
    public func finalize() throws {
        guard !finalized else {
            throw StreamingZipError.ioFailure(
                "the archive is finalized")
        }
        guard !entries.isEmpty else {
            throw StreamingZipError.emptyArchive
        }
        let cdStart = offset
        for e in entries {
            let sizeOver32 = e.size > 0xFFFF_FFFF
            let offsetOver32 = e.offset > 0xFFFF_FFFF
            let cdNeedsZip64 = sizeOver32 || offsetOver32

            var cd = Data()
            cd.appendLE(UInt32(0x02014b50))
            cd.appendLE(UInt16(45))
            cd.appendLE(UInt16(45))
            cd.appendLE(UInt16(0x0800))
            cd.appendLE(UInt16(0))         // STORED
            cd.appendLE(UInt16(0))
            cd.appendLE(UInt16(0))
            cd.appendLE(e.crc)
            cd.appendLE(UInt32(truncatingIfNeeded:
                sizeOver32 ? 0xFFFF_FFFF : UInt32(e.size)))
            cd.appendLE(UInt32(truncatingIfNeeded:
                sizeOver32 ? 0xFFFF_FFFF : UInt32(e.size)))
            cd.appendLE(UInt16(e.name.utf8.count))
            // DEFECT #39 (found by the independent reader): the
            // ZIP64 extra is a POSITIONAL consume sequence -
            // the reader consumes 8 bytes per field ONLY when
            // the corresponding 32-bit field is the placeholder.
            // Writing the full triple while the size fields carry
            // real values made the reader consume the SIZE as
            // the OFFSET. The extra now carries EXACTLY the
            // fields that overflowed (a prefix of usize/csize/
            // offset per the ZIP64 spec's order).
            let needsSize64 = sizeOver32
            cd.appendLE(UInt16(cdNeedsZip64
                ? (needsSize64 ? 28 : 12) : 0))
            cd.appendLE(UInt16(0))         // comment
            cd.appendLE(UInt16(0))         // disk start
            cd.appendLE(UInt16(0))         // internal attrs
            cd.appendLE(UInt32(0))         // external attrs
            cd.appendLE(UInt32(truncatingIfNeeded:
                offsetOver32 ? 0xFFFF_FFFF : UInt32(e.offset)))
            // the fixed 46-byte header ends at the offset field;
            // the NAME follows, then the extra
            cd.append(Data(e.name.utf8))
            if cdNeedsZip64 {
                if needsSize64 {
                    // the full triple: both sizes + the offset
                    // (the size fields above are placeholders)
                    cd.appendLE(UInt16(0x0001))
                    cd.appendLE(UInt16(24))
                    cd.appendLE(UInt64(e.size))
                    cd.appendLE(UInt64(e.size))
                    cd.appendLE(UInt64(e.offset))
                } else {
                    // offset-only: the sizes stay in their real
                    // 32-bit fields; the extra carries JUST the
                    // 64-bit offset
                    cd.appendLE(UInt16(0x0001))
                    cd.appendLE(UInt16(8))
                    cd.appendLE(UInt64(e.offset))
                }
            }
            try write(cd)
        }
        let cdSize = offset - cdStart

        let countOver16 = entries.count > 0xFFFF
        let cdOver32 = cdSize > 0xFFFF_FFFF || cdStart > 0xFFFF_FFFF
        let needsZip64 = countOver16 || cdOver32
            || entries.contains {
                $0.size > 0xFFFF_FFFF || $0.offset > 0xFFFF_FFFF }

        if needsZip64 {
            let eocd64Start = offset
            var rec = Data()
            rec.appendLE(UInt32(0x06064b50))
            rec.appendLE(UInt64(44))
            rec.appendLE(UInt16(45))
            rec.appendLE(UInt16(45))
            rec.appendLE(UInt32(0))
            rec.appendLE(UInt32(0))
            rec.appendLE(UInt64(entries.count))
            rec.appendLE(UInt64(entries.count))
            rec.appendLE(UInt64(cdSize))
            rec.appendLE(UInt64(cdStart))
            try write(rec)

            var loc = Data()
            loc.appendLE(UInt32(0x07064b50))
            loc.appendLE(UInt32(0))
            loc.appendLE(UInt64(eocd64Start))
            loc.appendLE(UInt32(1))
            try write(loc)

            var eocd = Data()
            eocd.appendLE(UInt32(0x06054b50))
            eocd.appendLE(UInt16(0))
            eocd.appendLE(UInt16(0))
            eocd.appendLE(UInt16(0xFFFF))
            eocd.appendLE(UInt16(0xFFFF))
            eocd.appendLE(UInt32(0xFFFF_FFFF))
            eocd.appendLE(UInt32(0xFFFF_FFFF))
            eocd.appendLE(UInt16(0))
            try write(eocd)
        } else {
            var eocd = Data()
            eocd.appendLE(UInt32(0x06054b50))
            eocd.appendLE(UInt16(0))
            eocd.appendLE(UInt16(0))
            eocd.appendLE(UInt16(truncatingIfNeeded: entries.count))
            eocd.appendLE(UInt16(truncatingIfNeeded: entries.count))
            eocd.appendLE(UInt32(truncatingIfNeeded: cdSize))
            eocd.appendLE(UInt32(truncatingIfNeeded: cdStart))
            eocd.appendLE(UInt16(0))
            try write(eocd)
        }
        try handle.close()
        finalized = true
    }

    private func write(_ data: Data) throws {
        do {
            try handle.write(contentsOf: data)
            offset += UInt64(data.count)
        } catch {
            throw StreamingZipError.ioFailure(
                String(describing: error))
        }
    }

    /// A raw positioned write (the CRC patch) - does NOT move
    /// the logical offset (the caller restores the position).
    private func writeRaw(_ data: Data) throws {
        do {
            try handle.write(contentsOf: data)
        } catch {
            throw StreamingZipError.ioFailure(
                String(describing: error))
        }
    }
}
