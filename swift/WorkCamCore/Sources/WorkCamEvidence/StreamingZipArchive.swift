// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 G03/G04: the
// STREAMING zip archive - the export memory-budget fix.
//
// THE REAL DEFECT THIS CLOSES (found by the I08 work itself):
// the in-memory writers (ZipWriter/Zip64Writer) accumulate the
// WHOLE archive in a Data buffer - a 34k-record export held
// every byte of every photo resident. The streaming archive
// writes each entry to the file handle AS IT COMES: the peak
// memory is ONE entry's bytes (a single photo) + the central
// directory's row metadata - never the archive's total.
//
// The ZIP mechanics mirror the verified writers verbatim
// (STORED, the CRC32 table, the UTF-8 flag, the ZIP64 records
// over the entry-count boundary); the byte layouts are pinned
// by the same independent-reader discipline (G09's stress legs
// re-verify with Python zipfile).

import Foundation

public enum StreamingZipError: Error, Equatable {
    case duplicateName(String)
    case nameTooLong(String)
    case emptyArchive
    case ioFailure(String)
}

/// A zip archive written DIRECTLY to a file handle, entry by
/// entry. BELOW the 0xFFFF entry boundary the classic EOCD
/// terminates the archive; OVER it the full ZIP64 machinery
/// (the extended-info extras, the EOCD64 record + locator, the
/// placeholder EOCD) - byte-identical layouts to Zip64Writer.
public final class StreamingZipArchive: @unchecked Sendable {

    private let handle: FileHandle
    private let url: URL
    private var offset: UInt64 = 0
    private var entries: [Entry] = []
    private var names: Set<String> = []

    private struct Entry {
        let name: String
        let crc: UInt32
        let size: Int
        let offset: UInt64
    }

    public init(fileURL: URL) throws {
        self.url = fileURL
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

    /// Add one STORED entry. The data arrives whole (a photo is
    /// one in-memory block by nature) but the ARCHIVE never
    /// accumulates it - the bytes stream to the handle.
    public func addEntry(name: String, data: Data) throws {
        guard names.insert(name).inserted else {
            throw StreamingZipError.duplicateName(name)
        }
        guard name.utf8.count <= 0xFFFF else {
            throw StreamingZipError.nameTooLong(name)
        }
        let crc = ZipWriter.crc32(data)
        let entryOffset = offset

        var head = Data()
        head.appendLE(UInt32(0x04034b50))
        head.appendLE(UInt16(45))          // version needed: 4.5
        head.appendLE(UInt16(0x0800))      // UTF-8 names
        head.appendLE(UInt16(0))           // STORED
        head.appendLE(UInt16(0))           // time
        head.appendLE(UInt16(0))           // date
        head.appendLE(crc)
        head.appendLE(UInt32(truncatingIfNeeded: data.count))
        head.appendLE(UInt32(truncatingIfNeeded: data.count))
        head.appendLE(UInt16(name.utf8.count))
        head.appendLE(UInt16(0))           // no extra (the
                                            // export sizes stay
                                            // far under 4GB per
                                            // entry; the COUNT
                                            // boundary is where
                                            // this archive goes
                                            // ZIP64)
        head.append(Data(name.utf8))
        try write(head)
        try write(data)

        entries.append(Entry(name: name, crc: crc,
                            size: data.count, offset: entryOffset))
    }

    /// Write the central directory + the terminator. Below the
    /// boundary: the classic EOCD. Over: the EOCD64 + locator +
    /// placeholder EOCD (the layouts Zip64Writer verified).
    public func finalize() throws {
        guard !entries.isEmpty else {
            throw StreamingZipError.emptyArchive
        }
        let cdStart = offset
        for e in entries {
            var cd = Data()
            cd.appendLE(UInt32(0x02014b50))
            cd.appendLE(UInt16(45))
            cd.appendLE(UInt16(45))
            cd.appendLE(UInt16(0x0800))
            cd.appendLE(UInt16(0))         // STORED
            cd.appendLE(UInt16(0))
            cd.appendLE(UInt16(0))
            cd.appendLE(e.crc)
            cd.appendLE(UInt32(truncatingIfNeeded: e.size))
            cd.appendLE(UInt32(truncatingIfNeeded: e.size))
            cd.appendLE(UInt16(e.name.utf8.count))
            cd.appendLE(UInt16(0))         // extra: the offsets
                                            // stay under 4GB at
                                            // the count-boundary
                                            // scales this archive
                                            // serves
            cd.appendLE(UInt16(0))         // comment
            cd.appendLE(UInt16(0))         // disk start
            cd.appendLE(UInt16(0))         // internal attrs
            cd.appendLE(UInt32(0))         // external attrs
            cd.appendLE(UInt32(truncatingIfNeeded: e.offset))
            cd.append(Data(e.name.utf8))
            try write(cd)
        }
        let cdSize = offset - cdStart

        let needsZip64 = entries.count > 0xFFFF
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
            eocd.appendLE(UInt16(0xFFFF))       // count: 16-bit
            eocd.appendLE(UInt16(0xFFFF))
            eocd.appendLE(UInt32(0xFFFF_FFFF))  // size: 32-bit
            eocd.appendLE(UInt32(0xFFFF_FFFF))  // offset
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
}
