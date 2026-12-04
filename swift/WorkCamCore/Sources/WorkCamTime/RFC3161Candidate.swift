// OVERNIGHT-OFFENSIVE-02 C17: the RFC3161 timestamp-token
// PARSER candidate - a minimal DER walker that extracts the
// TSTInfo fields (genTime / serialNumber / messageImprint /
// nonce) from a TimeStampToken's content, WITHOUT any network,
// any trust decision, or any verification claim.
//
// EXPERIMENT-ISOLATED (the C-queue rule): this component is a
// CANDIDATE for the external-checkpoint anchor (the offline-
// time-trust lineage). It makes NO claim that:
//   - a token is authentic (the CMS signature verification is
//     the review-gated candidate - the trust root is a
//     configuration the product has not chosen)
//   - the genTime is trusted (an unverified token's time is
//     data, not evidence)
// What it DOES: parse the bytes an RFC3161 server would emit,
// so the review has a working extraction leg to evaluate.
//
// The DER scope is deliberately narrow: the TLV walk + the
// TSTInfo content lookup by the well-known OID. Malformed input
// refuses by name - never a crash, never a silent success.

import Foundation

public enum RFC3161Candidate {

    public struct TSTInfo: Sendable, Equatable {
        public let version: Int
        public let genTime: Date
        public let serialNumber: Data
        public let messageImprintSHA256: Data?
        public let nonce: Data?
    }

    // MARK: DT-03 A02 - the resource limits (the DoS-shaped
    // inputs refuse BY NAME, never a stack overflow or a spin)
    /// The whole-token ceiling: a timestamp token is a few KB
    /// in practice; 16 MiB is a generous bound - anything past
    /// it is not a token, it is a bomb.
    public static let maxTokenBytes = 16 * 1024 * 1024
    /// The constructed-nesting ceiling: DER sequences nest;
    /// 64 levels is far beyond any real token and stops the
    /// recursion bomb cold.
    public static let maxNestingDepth = 64
    /// The per-encoding length ceiling: one TLV content longer
    /// than the whole allowed token is a lying length field.
    public static let maxElementBytes = maxTokenBytes
    /// The element-count ceiling per level: a stream of 1-byte
    /// tags is legal DER but no token carries 100k of them.
    public static let maxElementsPerLevel = 10_000

    public enum ParseError: Error, Equatable {
        case truncated(offset: Int)
        case badLength(at: Int)
        case tstInfoNotFound
        case malformedTSTInfo(field: String)
        case tooLarge(what: String, limit: Int)
        case tooDeep(depth: Int)
    }

    // id-ct-TSTInfo: 1.2.840.113549.1.9.16.1.4
    static let tstInfoOID = Data([
        0x06, 0x0B, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D,
        0x01, 0x09, 0x10, 0x01, 0x04])

    /// Extract the TSTInfo from a TimeStampToken blob (the CMS
    /// ContentInfo around the SignedData around the TSTInfo -
    /// the walker finds the OCTET STRING content whose
    /// contentType carries the TSTInfo OID, then parses the
    /// fields positionally: version, then (policy, messageImprint
    /// skipped by structure), serialNumber, genTime ... The
    /// honest scope: the four fields the anchor candidate needs.
    public static func parseTSTInfo(_ token: Data) throws
            -> TSTInfo {
        // A02: the size gate BEFORE any walk
        guard token.count <= maxTokenBytes else {
            throw ParseError.tooLarge(what: "token",
                                      limit: maxTokenBytes)
        }
        let der = try DER(data: token)
        // the walk: find the contentType == TSTInfo OID, then
        // the [0] EXPLICIT content -> the OCTET STRING -> the
        // TSTInfo SEQUENCE
        guard let tst = try findTSTInfo(der) else {
            throw ParseError.tstInfoNotFound
        }
        // the TSTInfo SEQUENCE:
        //   version INTEGER,
        //   policy OID,            (skipped)
        //   messageImprint SEQ,    (hashedMessage OCTET STRING)
        //   serialNumber INTEGER,
        //   genTime UTCTime | GeneralizedTime
        //   [.. ordering, tsa, nonce ..]
        guard tst.identifier == .sequence else {
            throw ParseError.malformedTSTInfo(field: "root")
        }
        var children = tst.children
        guard children.count >= 5,
              let versionNode = children.first,
              case let .integer(versionData) = versionNode.kind
        else {
            throw ParseError.malformedTSTInfo(field: "version")
        }
        let version = try derInteger(versionData)
        // children[1] = policy (skipped)
        // children[2] = messageImprint: SEQ(OID, OCTET STRING)
        guard children[2].identifier == .sequence,
              children[2].children.count >= 2 else {
            throw ParseError.malformedTSTInfo(
                field: "messageImprint")
        }
        let hashed = children[2].children[1]
        guard hashed.identifier == .octetString else {
            throw ParseError.malformedTSTInfo(
                field: "hashedMessage")
        }
        // children[3] = serialNumber INTEGER
        guard case let .integer(serialData) =
                children[3].kind else {
            throw ParseError.malformedTSTInfo(
                field: "serialNumber")
        }
        let serial = serialData
        // children[4] = genTime UTCTime(23) or GeneralizedTime(24)
        let timeNode = children[4]
        let genTime = try parseTime(timeNode)
        // the nonce: an OPTIONAL field deeper in the sequence -
        // scan the remaining children for an INTEGER after the
        // ordering/ TSA stretch (the honest best-effort: the
        // nonce is optional in RFC3161; absent = nil)
        var nonce: Data?
        for node in children.dropFirst(5) {
            if case let .integer(d) = node.kind {
                nonce = d
                break
            }
        }
        _ = children
        return TSTInfo(
            version: version,
            genTime: genTime,
            serialNumber: serial,
            messageImprintSHA256: hashed.content,
            nonce: nonce)
    }

    /// Walk to the TSTInfo. DT-03 A10 rewrote the finder after
    /// the REAL OpenSSL token exposed the OO-02 version's two
    /// blind spots: (a) the [0]-EXPLICIT check compared the
    /// mapped Identifier's tag (always 0) instead of rawTag,
    /// and (b) the CMS path assumed the token IS the bare
    /// ContentInfo - the real TimeStampResp wraps a PKIStatusInfo
    /// sibling around it. The new finder is a bounded depth
    /// walk that RECOGNIZES the TSTInfo by its structural
    /// signature (SEQ{INT version, OID policy, SEQ{OID, OCTET
    /// imprint}, INT serial, UTCTime|GeneralizedTime}) - robust
    /// to every envelope variant, claiming nothing about the
    /// layers it skips.
    static func findTSTInfo(_ der: DER) throws -> DER.Node? {
        guard let root = der.children.first else { return nil }
        // the bounded structural search
        if let found = searchStructure(root, depth: 0) {
            return found
        }
        // a flat token (the raw TSTInfo without any envelope):
        // the root itself matching the signature
        if looksLikeTSTInfo(root) { return root }
        return nil
    }

    /// The depth-bounded structural search: the first SEQUENCE
    /// anywhere (<= 12 levels) whose shape IS the TSTInfo. The
    /// OCTET-STRING penetration matters: the eContent carries
    /// the TSTInfo DER INSIDE a primitive OCTET STRING - the
    /// walk re-parses every OCTET STRING payload once (a failed
    /// re-parse is the normal non-token case - skipped, not an
    /// error).
    static func searchStructure(_ node: DER.Node,
                                depth: Int) -> DER.Node? {
        guard depth <= 12 else { return nil }
        if looksLikeTSTInfo(node) { return node }
        for child in node.children {
            if let hit = searchStructure(child, depth: depth + 1) {
                return hit
            }
        }
        // the eContent penetration: an OCTET STRING whose bytes
        // may themselves be DER (the TSTInfo's actual home)
        if node.rawTag == 0x04, !node.content.isEmpty,
           let sub = try? DER(data: node.content),
           let first = sub.children.first {
            if let hit = searchStructure(first, depth: depth + 1) {
                return hit
            }
        }
        return nil
    }

    /// The TSTInfo structural signature:
    ///   [0] SEQUENCE, >= 5 children
    ///   [1] INTEGER (the version - 1 in practice)
    ///   [2] OID (the policy)
    ///   [3] SEQUENCE{ AlgorithmIdentifier SEQUENCE{ OID, ... },
    ///         OCTET STRING (the imprint) } - >= 2 children
    ///       (the REAL RFC3161 shape: hashAlgorithm is a full
    ///       AlgorithmIdentifier SEQUENCE, never a bare OID - the
    ///       A10 cross run against OpenSSL proved it)
    ///   [4] INTEGER (the serial)
    ///   [5] whatever the fifth field is - a candidate that
    ///       matches the first four is RETURNED; a non-time
    ///       fifth field then dies in parseTime with the named
    ///       malformedTSTInfo(field: "genTime") - the refusal
    ///       stays field-specific (the A09 semantics)
    static func looksLikeTSTInfo(_ node: DER.Node) -> Bool {
        guard node.rawTag == 0x30,
              node.children.count >= 5
        else { return false }
        let c = node.children
        guard case .integer = c[0].kind,
              case .oid = c[1].kind,
              c[2].rawTag == 0x30, c[2].children.count >= 2,
              case .integer = c[3].kind,
              c[2].children[0].rawTag == 0x30,
              c[2].children[0].children.count >= 1,
              case .oid = c[2].children[0].children[0].kind,
              c[2].children[1].rawTag == 0x04
        else { return false }
        return true
    }

    static func isInteger(_ node: DER.Node?) -> Bool {
        guard case .integer = node?.kind else { return false }
        return true
    }

    static func parseTime(_ node: DER.Node) throws -> Date {
        guard let text = String(
                data: node.content, encoding: .utf8),
              text.hasSuffix("Z") else {
            throw ParseError.malformedTSTInfo(field: "genTime")
        }
        let clean = String(text.dropLast())
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(identifier: "UTC")
        // the TIME TYPE rides the RAW tag (UTCTime=23,
        // GeneralizedTime=24); the Identifier enum maps both to
        // .primitive - rawTag is the only honest discriminator
        if node.rawTag == 23, clean.count == 12 {
            fmt.dateFormat = "yyMMddHHmmss"
        } else if node.rawTag == 24, clean.count >= 14 {
            fmt.dateFormat = "yyyyMMddHHmmss"
        } else {
            throw ParseError.malformedTSTInfo(field: "genTime")
        }
        guard let date = fmt.date(from: clean) else {
            throw ParseError.malformedTSTInfo(field: "genTime")
        }
        return date
    }

    static func derInteger(_ data: Data) throws -> Int {
        guard data.count <= 8 else {
            throw ParseError.badLength(at: 0)
        }
        var value = 0
        for byte in data {
            value = (value << 8) | Int(byte)
        }
        return value
    }
}

// MARK: - the minimal DER TLV walker

struct DER {
    enum Identifier: Equatable {
        case sequence          // 0x30
        case octetString       // 0x04
        case integer           // 0x02
        case primitive         // anything else (UTF8Time etc.)
        var tag: UInt8 {
            switch self {
            case .sequence: return 0x30
            case .octetString: return 0x04
            case .integer: return 0x02
            case .primitive: return 0x00
            }
        }
        static func of(_ b: UInt8) -> Identifier {
            switch b {
            case 0x30: return .sequence
            case 0x04: return .octetString
            case 0x02: return .integer
            default: return .primitive
            }
        }
    }

    struct Node {
        let identifier: Identifier
        let rawTag: UInt8
        let content: Data
        enum Kind {
            case constructed([Node])
            case integer(Data)
            case oid(Data)
            case primitive(UInt8, Data)
        }
        let kind: Kind
        let state: Kind   // alias for the time parser's access
        var children: [Node] {
            if case let .constructed(c) = kind { return c }
            return []
        }
    }

    let children: [Node]

    init(data: Data) throws {
        self.children = try DER.parseLevel(
            data, from: 0, upTo: data.count, depth: 0)
    }

    /// The bounded level walk: the depth + the per-level element
    /// count are the A02 gates - a 4-byte recursion bomb or a
    /// million-tag stream refuses with the named error instead
    /// of exhausting anything.
    static func parseLevel(
            _ data: Data, from start: Int, upTo end: Int,
            depth: Int) throws -> [Node] {
        guard depth <= RFC3161Candidate.maxNestingDepth else {
            throw RFC3161Candidate.ParseError.tooDeep(
                depth: depth)
        }
        var nodes: [Node] = []
        var offset = start
        while offset < end {
            if nodes.count
                    >= RFC3161Candidate.maxElementsPerLevel {
                throw RFC3161Candidate.ParseError.tooLarge(
                    what: "elements-per-level",
                    limit: RFC3161Candidate.maxElementsPerLevel)
            }
            let (node, next) = try DER.parseOne(
                data, from: offset, end: end, depth: depth)
            nodes.append(node)
            offset = next
        }
        return nodes
    }

    static func parseOne(_ data: Data, from start: Int,
                         end: Int, depth: Int)
            throws -> (Node, Int) {
        guard start + 2 <= end else {
            throw RFC3161Candidate.ParseError.truncated(
                offset: start)
        }
        let tag = data[start]
        let id = Identifier.of(tag)
        var lengthOffset = start + 1
        var length = Int(data[lengthOffset])
        lengthOffset += 1
        if length & 0x80 != 0 {
            let nBytes = length & 0x7F
            guard nBytes > 0, nBytes <= 4,
                  lengthOffset + nBytes <= end else {
                throw RFC3161Candidate.ParseError.badLength(
                    at: lengthOffset)
            }
            length = 0
            for i in 0..<nBytes {
                length = (length << 8)
                    | Int(data[lengthOffset + i])
            }
            lengthOffset += nBytes
        }
        // A02: the lying-length gate - one element may not claim
        // more than the whole allowed token
        guard length >= 0,
              length <= RFC3161Candidate.maxElementBytes,
              lengthOffset + length <= end else {
            throw RFC3161Candidate.ParseError.truncated(
                offset: lengthOffset)
        }
        let content = data.subdata(
            in: lengthOffset..<lengthOffset + length)
        let node: Node
        if tag & 0x20 != 0 {
            // constructed: recurse with the depth carried
            let sub = try DER.parseLevel(
                content, from: 0, upTo: content.count,
                depth: depth + 1)
            node = Node(identifier: id == .primitive && tag == 0x30
                            ? .sequence : id,
                        rawTag: tag, content: content,
                        kind: .constructed(sub),
                        state: .constructed(sub))
        } else if id == .integer {
            node = Node(identifier: id, rawTag: tag,
                        content: content,
                        kind: .integer(content),
                        state: .integer(content))
        } else if tag == 0x06 {
            node = Node(identifier: .primitive, rawTag: tag,
                        content: content,
                        kind: .oid(content),
                        state: .oid(content))
        } else {
            node = Node(identifier: id, rawTag: tag,
                        content: content,
                        kind: .primitive(tag, content),
                        state: .primitive(tag, content))
        }
        return (node, lengthOffset + length)
    }
}
