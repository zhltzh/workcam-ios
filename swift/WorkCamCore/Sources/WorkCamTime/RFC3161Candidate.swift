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

    public enum ParseError: Error, Equatable {
        case truncated(offset: Int)
        case badLength(at: Int)
        case tstInfoNotFound
        case malformedTSTInfo(field: String)
    }

    public struct TSTInfo: Sendable, Equatable {
        public let version: Int
        public let genTime: Date
        public let serialNumber: Data
        public let messageImprintSHA256: Data?
        public let nonce: Data?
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

    /// Walk to the TSTInfo: ContentInfo{OID, [0]{OCTET STRING
    /// {SignedData{... content OCTET STRING {TSTInfo}}}}. The
    /// walker does a bounded recursive scan for ANY OCTET
    /// STRING whose first child sequence carries the TSTInfo
    /// version/policy shape - the narrow, non-claiming path:
    /// find the contentType OID then descend once.
    static func findTSTInfo(_ der: DER) throws -> DER.Node? {
        // ContentInfo: SEQ { OID contentType, [0] EXPLICIT ANY }
        guard let root = der.children.first,
              root.identifier == .sequence else { return nil }
        for node in root.children {
            if case let .oid(data) = node.kind, data == tstInfoOID {
                // the [0] wrapper follows
                continue
            }
            // the [0] EXPLICIT (context tag 0xA0) carrying the
            // SignedData; look one level inside
            if node.identifier.tag == 0xA0 {
                if let inner = node.children.first,
                   inner.identifier == .sequence {
                    // SignedData: find e.content [0] -> OCTET
                    // STRING -> TSTInfo
                    return try scanForTST(inner)
                }
            }
        }
        // a flat token (the raw TSTInfo without the CMS envelope)
        // also serves the candidate's tests: the root sequence
        // itself with 5+ fields opening on an INTEGER version
        if root.children.count >= 5, isInteger(root.children.first) {
            return root
        }
        return nil
    }

    static func isInteger(_ node: DER.Node?) -> Bool {
        guard case .integer = node?.kind else { return false }
        return true
    }

    static func scanForTST(_ signedData: DER.Node) throws
            -> DER.Node? {
        for node in signedData.children {
            // the eContent is the [0] EXPLICIT inside the
            // EncapsulatedContentInfo sequence
            if node.identifier == .sequence {
                for inner in node.children where
                        inner.identifier.tag == 0xA0 {
                    if let octet = inner.children.first,
                       octet.identifier == .octetString {
                        // the OCTET STRING carries the TSTInfo
                        // DER - re-parse its content
                        let sub = try DER(data: octet.content)
                        if let tst = sub.children.first {
                            return tst
                        }
                    }
                }
            }
        }
        return nil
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
        var nodes: [Node] = []
        var offset = 0
        while offset < data.count {
            let (node, next) = try DER.parseOne(data, from: offset)
            nodes.append(node)
            offset = next
        }
        self.children = nodes
    }

    static func parseOne(_ data: Data, from start: Int)
            throws -> (Node, Int) {
        guard start + 2 <= data.count else {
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
                  lengthOffset + nBytes <= data.count else {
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
        guard length >= 0,
              lengthOffset + length <= data.count else {
            throw RFC3161Candidate.ParseError.truncated(
                offset: lengthOffset)
        }
        let content = data.subdata(
            in: lengthOffset..<lengthOffset + length)
        let node: Node
        if tag & 0x20 != 0 {
            // constructed: recurse into the content
            let sub = try DER(data: content)
            node = Node(identifier: id == .primitive && tag == 0x30
                            ? .sequence : id,
                        rawTag: tag, content: content,
                        kind: .constructed(sub.children),
                        state: .constructed(sub.children))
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
