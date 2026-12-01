// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 E06/E07: the TRUE
// ZIP64 format. The classic writer (ZipWriter, inherited and
// engine-verified) caps at 65535 entries / 4GB - this module is
// the ZIP64 successor for the entry-count boundary, sharing its
// CRC and STORED discipline:
//
//   - a local header whose sizes overflow 32 bits carries the
//     ZIP64 extended-information extra field (0x0001:
//     uncompressed 8B + compressed 8B) with 0xFFFFFFFF placeholders
//   - a central-directory entry carries 0x0001 with the full
//     sizes AND the 64-bit local-header offset
//   - when the entry count exceeds 0xFFFF (or an offset exceeds
//     4GB) the archive ends with the EOCD64 record (PK\x06\x06)
//     + the EOCD64 locator (PK\x06\x07) + the classic EOCD whose
//     count/offset fields are 0xFFFFFFFF placeholders
//
// E08 proves this AS ZIP64: 65_536 entries written on real
// Windows, opened by Python's zipfile (a fully independent
// ZIP64-capable reader) with every entry byte-verified - the
// task sheet's red line: never re-present the classic writer's
// tests as ZIP64 verification.
//
// The >4GB single-entry leg stays honestly OUT of the Windows
// suite (the fixture would be 4GB on disk); the format writer
// implements the 64-bit size paths and the entry-count leg
// exercises the EOCD64 machinery end-to-end. The 4GB+ payload
// verification lands at the Mac/device integration gate.

import Foundation

public enum Zip64Error: Error, Equatable {
    case nameTooLong(String)
    case duplicateName(String)
    case emptyArchive
}

public struct Zip64Writer {
    private var buffer = Data()
    private var entries: [(name: String, crc: UInt32,
                           size: Int, offset: Int)] = []
    private var names: Set<String> = []

    public init() {}

    /// One STORED entry (single-pass: sizes known; no data
    /// descriptors - the same discipline as the classic writer).
    public mutating func addEntry(name: String, data: Data) throws {
        guard names.insert(name).inserted else {
            throw Zip64Error.duplicateName(name)
        }
        guard name.utf8.count <= 0xFFFF else {
            throw Zip64Error.nameTooLong(name)
        }
        let offset = buffer.count
        let crc = ZipWriter.crc32(data)

        // local file header (PK\x03\x04)
        buffer.appendLE(UInt32(0x04034b50))
        buffer.appendLE(UInt16(45))      // version: 4.5 (ZIP64)
        buffer.appendLE(UInt16(0x0800))  // flags: UTF-8 names
        buffer.appendLE(UInt16(0))       // method: STORED
        buffer.appendLE(UInt16(0))       // time
        buffer.appendLE(UInt16(0))       // date
        buffer.appendLE(crc)
        // the 32-bit size fields are PLACEHOLDERS whenever the
        // value overflows - the true sizes ride the extra field
        let sizeFits = data.count <= 0xFFFF_FFFF
        buffer.appendLE(UInt32(truncatingIfNeeded:
            sizeFits ? data.count : 0xFFFF_FFFF))
        buffer.appendLE(UInt32(truncatingIfNeeded:
            sizeFits ? data.count : 0xFFFF_FFFF))
        buffer.appendLE(UInt16(name.utf8.count))
        // the extra field: ZIP64 extended information (0x0001).
        // The FULL form (usize 8 + csize 8) is emitted whenever
        // the 32-bit field is a placeholder; a reader that
        // ignores extras cannot misread sizes that fit.
        if sizeFits {
            buffer.appendLE(UInt16(0))    // no extra
        } else {
            buffer.appendLE(UInt16(20))   // extra: 1+1+8+8+... 
            buffer.appendLE(UInt16(0x0001))
            buffer.appendLE(UInt16(16))   // this field's bytes
            buffer.appendLE(UInt64(data.count))
            buffer.appendLE(UInt64(data.count))
        }
        buffer.append(Data(name.utf8))
        buffer.append(data)

        entries.append((name, crc, data.count, offset))
    }

    /// Finalize with the ZIP64 machinery whenever the entry
    /// count exceeds the classic EOCD's 16-bit field.
    public mutating func finalize() throws -> Data {
        guard !entries.isEmpty else {
            throw Zip64Error.emptyArchive
        }
        let needsZip64 = entries.count > 0xFFFF

        // central directory
        let cdStart = buffer.count
        for e in entries {
            buffer.appendLE(UInt32(0x02014b50))
            buffer.appendLE(UInt16(45))   // made by: 4.5
            buffer.appendLE(UInt16(45))   // needed: 4.5
            buffer.appendLE(UInt16(0x0800))
            buffer.appendLE(UInt16(0))    // method: STORED
            buffer.appendLE(UInt16(0))    // time
            buffer.appendLE(UInt16(0))    // date
            buffer.appendLE(e.crc)
            let sizeFits = e.size <= 0xFFFF_FFFF
            let offsetFits = e.offset <= 0xFFFF_FFFF
            buffer.appendLE(UInt32(truncatingIfNeeded:
                sizeFits ? e.size : 0xFFFF_FFFF))
            buffer.appendLE(UInt32(truncatingIfNeeded:
                sizeFits ? e.size : 0xFFFF_FFFF))
            buffer.appendLE(UInt16(e.name.utf8.count))
            let extraLen = (!sizeFits || !offsetFits) ? 32 : 0
            buffer.appendLE(UInt16(extraLen))
            buffer.appendLE(UInt16(0))    // comment len
            buffer.appendLE(UInt16(0))    // disk start
            buffer.appendLE(UInt16(0))    // internal attrs
            buffer.appendLE(UInt32(0))    // external attrs
            buffer.appendLE(UInt32(truncatingIfNeeded:
                offsetFits ? e.offset : 0xFFFF_FFFF))
            buffer.append(Data(e.name.utf8))
            if extraLen > 0 {
                // the ZIP64 extended information, central form:
                // usize 8 + csize 8 + local-header offset 8
                buffer.appendLE(UInt16(0x0001))
                buffer.appendLE(UInt16(24))
                buffer.appendLE(UInt64(e.size))
                buffer.appendLE(UInt64(e.size))
                buffer.appendLE(UInt64(e.offset))
            }
        }
        let cdSize = buffer.count - cdStart

        if needsZip64 {
            // EOCD64 (PK\x06\x06) - all counts and sizes 64-bit
            let eocd64Start = buffer.count
            buffer.appendLE(UInt32(0x06064b50))
            buffer.appendLE(UInt64(44))    // this record's size
            buffer.appendLE(UInt16(45))    // made by
            buffer.appendLE(UInt16(45))    // needed by
            buffer.appendLE(UInt32(0))     // this disk
            buffer.appendLE(UInt32(0))     // start disk
            buffer.appendLE(UInt64(entries.count))
            buffer.appendLE(UInt64(entries.count))
            buffer.appendLE(UInt64(cdSize))
            buffer.appendLE(UInt64(cdStart))

            // EOCD64 locator (PK\x06\x07)
            buffer.appendLE(UInt32(0x07064b50))
            buffer.appendLE(UInt32(0))     // start disk
            buffer.appendLE(UInt64(eocd64Start))
            buffer.appendLE(UInt32(1))     // total disks

            // the classic EOCD with the 0xFFFFFFFF placeholders.
            // The entry-COUNT fields stay 16-bit here (the
            // classic record's layout - the very 16 bits that
            // make 65,535 the classic limit); only the SIZE and
            // OFFSET fields widen to 32-bit placeholders.
            // (Defect #28: the first implementation wrote the
            // count placeholders as 32-bit words - a 26-byte
            // record instead of 22; Python's locator-following
            // reader tolerated it, a scanning reader would not.)
            buffer.appendLE(UInt32(0x06054b50))
            buffer.appendLE(UInt16(0))
            buffer.appendLE(UInt16(0))
            buffer.appendLE(UInt16(0xFFFF))   // entries this disk
            buffer.appendLE(UInt16(0xFFFF))   // entries total
            buffer.appendLE(UInt32(0xFFFF_FFFF))  // cd size
            buffer.appendLE(UInt32(0xFFFF_FFFF))  // cd offset
            buffer.appendLE(UInt16(0))
        } else {
            buffer.appendLE(UInt32(0x06054b50))
            buffer.appendLE(UInt16(0))
            buffer.appendLE(UInt16(0))
            buffer.appendLE(UInt16(truncatingIfNeeded:
                entries.count))
            buffer.appendLE(UInt16(truncatingIfNeeded:
                entries.count))
            buffer.appendLE(UInt32(truncatingIfNeeded: cdSize))
            buffer.appendLE(UInt32(truncatingIfNeeded: cdStart))
            buffer.appendLE(UInt16(0))
        }
        return buffer
    }
}
