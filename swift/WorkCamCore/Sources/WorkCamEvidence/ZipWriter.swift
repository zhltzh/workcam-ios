// NIGHT-FINAL-01 G02..G09: the PURE-SWIFT ZIP core, moved into
// WorkCamCore so the Windows toolchain ACTUALLY COMPILES AND
// TESTS IT (the task sheet's explicit direction).
//
// FLAG SEMANTICS CORRECTED (G02 - the task sheet caught a real
// naming error in the prior narrative): general-purpose bit 11
// (0x0800) = UTF-8 FILENAME FLAG; the data-descriptor flag is
// bit 3 (0x0008). The previous fix already removed the
// descriptor path entirely (STORED entries with real sizes); the
// writer now sets 0x0800 for UTF-8 names ONLY, which is both
// correct and required for non-ASCII filenames (G06).
//
// This file is FOUNDATION-ONLY: it compiles on the Windows Swift
// 6.4.3 toolchain and is covered by the package's real test
// suite (ArchiveGoldenTests) - the same byte layout the Python
// twin verified against a real zipfile reader.

import Foundation

public enum ZipWriterError: Error, Equatable {
    case nameTooLong(String)
    case duplicateName(String)
    case emptyArchive
    case entryTooLarge(name: String, size: Int)
    /// E19: the hostile-name gate (path traversal / absolute /
    /// drive letters / control characters - Zip Slip).
    case hostileName(name: String, reason: String)
}

/// A minimal, deterministic STORED-entry ZIP writer (single-pass:
/// sizes known before headers; no data descriptors). Handles
/// archives up to the classic 4GB boundary and entry counts up
/// to 65535 - larger archives need true ZIP64 EOCD64 records
/// (a separate, honestly-labeled capability - G08).
public struct ZipWriter {
    public static let maxClassicEntrySize = 0xFFFFFFFF
    public static let maxClassicEntryCount = 0xFFFF

    private var buffer = Data()
    private var entries: [(name: String, crc: UInt32,
                            size: Int, offset: Int)] = []
    private var names: Set<String> = []

    public init() {}

    /// Add one STORED entry. Duplicate names are refused (G07);
    /// hostile names are refused (E19 - Zip Slip).
    public mutating func addEntry(name: String, data: Data) throws {
        guard names.insert(name).inserted else {
            throw ZipWriterError.duplicateName(name)
        }
        if let reason = ZipEntryNamePolicy.refusalReason(name) {
            names.remove(name)
            throw ZipWriterError.hostileName(name: name,
                                             reason: reason)
        }
        guard name.utf8.count <= 0xFFFF else {
            throw ZipWriterError.nameTooLong(name)
        }
        guard data.count <= Self.maxClassicEntrySize else {
            throw ZipWriterError.entryTooLarge(
                name: name, size: data.count)
        }
        let offset = buffer.count
        let crc = ZipWriter.crc32(data)

        // local file header (PK\x03\x04)
        buffer.appendLE(UInt32(0x04034b50))
        buffer.appendLE(UInt16(20))          // version needed
        buffer.appendLE(UInt16(0x0800))     // flags: UTF-8 names
        buffer.appendLE(UInt16(0))           // method: STORED
        buffer.appendLE(UInt16(0))           // time
        buffer.appendLE(UInt16(0))           // date
        buffer.appendLE(crc)
        buffer.appendLE(UInt32(truncatingIfNeeded:
                                data.count))
        buffer.appendLE(UInt32(truncatingIfNeeded:
                                data.count))
        buffer.appendLE(UInt16(name.utf8.count))
        buffer.appendLE(UInt16(0))           // extra length
        buffer.append(Data(name.utf8))
        buffer.append(data)

        entries.append((name, crc, data.count, offset))
    }

    /// Finalize: central directory + EOCD. Returns the archive.
    public mutating func finalize() throws -> Data {
        guard !entries.isEmpty else {
            throw ZipWriterError.emptyArchive
        }
        let cdStart = buffer.count
        for entry in entries {
            buffer.appendLE(UInt32(0x02014b50))
            buffer.appendLE(UInt16(20))      // version made by
            buffer.appendLE(UInt16(20))      // version needed
            buffer.appendLE(UInt16(0x0800))  // flags: UTF-8 names
            buffer.appendLE(UInt16(0))       // method: STORED
            buffer.appendLE(UInt16(0))       // time
            buffer.appendLE(UInt16(0))       // date
            buffer.appendLE(entry.crc)
            buffer.appendLE(UInt32(truncatingIfNeeded:
                                    entry.size))
            buffer.appendLE(UInt32(truncatingIfNeeded:
                                    entry.size))
            buffer.appendLE(UInt16(entry.name.utf8.count))
            buffer.appendLE(UInt16(0))       // extra
            buffer.appendLE(UInt16(0))       // comment
            buffer.appendLE(UInt16(0))       // disk start
            buffer.appendLE(UInt16(0))       // internal attrs
            buffer.appendLE(UInt32(0))       // external attrs
            buffer.appendLE(UInt32(truncatingIfNeeded:
                                    entry.offset))
            buffer.append(Data(entry.name.utf8))
        }
        let cdSize = buffer.count - cdStart
        // EOCD
        buffer.appendLE(UInt32(0x06054b50))
        buffer.appendLE(UInt16(0))
        buffer.appendLE(UInt16(0))
        buffer.appendLE(UInt16(truncatingIfNeeded:
                                entries.count))
        buffer.appendLE(UInt16(truncatingIfNeeded:
                                entries.count))
        buffer.appendLE(UInt32(truncatingIfNeeded: cdSize))
        buffer.appendLE(UInt32(truncatingIfNeeded: cdStart))
        buffer.appendLE(UInt16(0))           // comment length
        defer { entries.removeAll(); names.removeAll(); }
        return buffer
    }

    /// CRC-32/IEEE - the zlib algorithm, verified by golden
    /// vectors in the test suite (G05).
    public static func crc32(_ data: Data) -> UInt32 {
        var table: [UInt32] = (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0
                    ? (0xEDB88320 ^ (c >> 1))
                    : (c >> 1)
            }
            return c
        }
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)]
                ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

// MARK: - little-endian helpers

extension Data {
    mutating func appendLE(_ v: UInt16) {
        append(UInt8(v & 0xFF))
        append(UInt8((v >> 8) & 0xFF))
    }
    mutating func appendLE(_ v: UInt32) {
        append(UInt8(v & 0xFF))
        append(UInt8((v >> 8) & 0xFF))
        append(UInt8((v >> 16) & 0xFF))
        append(UInt8((v >> 24) & 0xFF))
    }
    /// BREAKTHROUGH-01 E06: the ZIP64 fields (sizes/offsets in
    /// the extended-information extra, the EOCD64 record) need
    /// the 64-bit little-endian form.
    mutating func appendLE(_ v: UInt64) {
        appendLE(UInt32(truncatingIfNeeded: v))
        appendLE(UInt32(truncatingIfNeeded: v >> 32))
    }
}
