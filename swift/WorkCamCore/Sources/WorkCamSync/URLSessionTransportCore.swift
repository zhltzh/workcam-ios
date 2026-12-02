// WORKCAM PRODUCT SOURCE - F02: the cross-platform pure-Swift
// HTTP transport core. Windows-owned product file.
//
// THE F02 MANDATE: "prioritize cross-platform execution using
// FoundationNetworking" - URLSession + FoundationNetworking
// exist on BOTH Windows (FoundationNetworking via swift-corelibs)
// and Apple. This file is the PURE-SWIFT HTTP core: the engine
// + the wire encoding + the error table + the retry policy,
// all Foundation-only. The Windows toolchain can COMPILE this
// (SwiftPM on Windows has FoundationNetworking); the real
// network behavior on Apple stays XCODE_PENDING/DEVICE_PENDING.
//
// This is the same URLSessionSyncTransport contract, refactored
// for cross-platform compilation (the existing app-side adapter
// remains the Apple wiring; this core is the testable seam).

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WorkCamModels
import WorkCamEvidence

// MARK: - the transport core (pure Foundation + FoundationNetworking)

/// A URLSession-backed SyncTransport that compiles on BOTH
/// Windows (swift-corelibs-foundation + FoundationNetworking)
/// and Apple. The C17 recovery table + C18 Retry-After/bounded
/// backoff live here (they are pure logic).
public final class URLSessionTransportCore: SyncTransport {

    private var baseURL: URL
    private let session: URLSession
    private let tokenLoader: @Sendable () async -> String?

    public init(baseURL: URL,
         session: URLSession? = nil,
         tokenLoader: @escaping () async -> String?) {
        self.baseURL = baseURL
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 120
            self.session = URLSession(configuration: config)
        }
        self.tokenLoader = tokenLoader
    }

    /// D10: the two-client suite enrolls first (the token arrives
    /// before the batch URL is meaningful to it) - the transport
    /// accepts the live endpoint after construction.
    public func setBaseURL(_ url: URL) {
        self.baseURL = url
    }

    public func sendBatch(
        _ operations: [OutboxOperation]) async throws
            -> [SyncReceipt] {
        let token = await tokenLoader()

        // encode the wire batch (the backend's real contract)
        let wire = SyncBatchWire(operations:
            operations.map { op in
                OperationWire(
                    operationID: op.operationID,
                    op: op.op,
                    payload: Self.decodeFlexible(op.payloadJSON))
            })
        let body = try JSONEncoder().encode(wire)

        var request = URLRequest(url: baseURL
            .appendingPathComponent("api/v1/sync/batch"))
        request.httpMethod = "POST"
        request.setValue("application/json",
                         forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue(token,
                             forHTTPHeaderField: "X-Device-Token")
        }
        request.httpBody = body

        let (data, response) = try await session.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw TransportFailure.noHTTP
        }

        // C17: the differentiated recovery table
        switch http.statusCode {
        case 200:
            break    // the receipts decide - NOT blanket 200==OK
        case 401:
            throw TransportFailure.unauthorized
        case 403:
            throw TransportFailure.forbidden
        case 409:
            throw TransportFailure.conflict
        case 429:
            if let ra = http.value(
                forHTTPHeaderField: "Retry-After"),
               let seconds = Double(ra) {
                throw TransportFailure.rateLimited(
                    retryAfterSeconds: min(seconds, 300))
            }
            throw TransportFailure.rateLimited(
                retryAfterSeconds: nil)
        case 500...599:
            throw TransportFailure.server(status: http.statusCode)
        default:
            throw TransportFailure.unexpected(
                status: http.statusCode)
        }

        // decode the receipts (applied/duplicate/rejected)
        do {
            let decoded = try JSONDecoder().decode(
                ReceiptListWire.self, from: data)
            return decoded.receipts.map { r in
                SyncReceipt(
                    operationID: r.operationID,
                    status: r.status,
                    errorCode: r.error?.code,
                    errorMessage: r.error?.message,
                    result: (r.result ?? [:])
                        .compactMapValues { $0.flattened },
                    errorDetails: (r.error?.details ?? [:])
                        .compactMapValues { $0.flattened })
            }
        } catch {
            throw TransportFailure.badResponse(
                String(describing: error))
        }
    }

    static func decodeFlexible(_ json: String) -> JSONValue? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }
}

// MARK: - the wire models (pure Foundation Codable)

public struct SyncBatchWire: Codable {
    public let operations: [OperationWire]
}

public struct OperationWire: Codable {
    public let operationID: String
    public let op: String
    public let payload: JSONValue?

    enum CodingKeys: String, CodingKey {
        case operationID = "operation_id"
        case op, payload
    }
}

public struct ReceiptWire: Codable {
    public let operationID: String
    public let status: String
    public let error: WireError?
    /// F10: the applied result dict (server ids / revision).
    /// Values decode loosely - string keys, string-or-number
    /// values flattened to strings (the id vocabulary is the
    /// server's, never guessed).
    public let result: [String: LooseJSON]?

    enum CodingKeys: String, CodingKey {
        case operationID = "operation_id"
        case status, error, result
    }
}

/// A JSON value that flattens to a string (the id bridge only
/// needs scalars - numbers become their string form).
public enum LooseJSON: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        }
    }

    public var flattened: String? {
        switch self {
        case .string(let s): return s
        case .number(let n):
            return n == n.rounded()
                ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        case .null: return nil
        }
    }
}

public struct WireError: Codable {
    public let code: String
    public let message: String
    /// DEFECT #41's fix: the typed refusals carry their CAS
    /// verdicts in details (the revision_conflict's
    /// current_revision, the photo_role_conflict's current
    /// photo id) - without them the user decisions could never
    /// execute on a real server.
    public let details: [String: LooseJSON]?
}

public struct ReceiptListWire: Codable {
    public let receipts: [ReceiptWire]
}

// MARK: - the typed transport failures (pure logic)

public enum TransportFailure: Error, Equatable {
    case network(String)
    case noHTTP
    case unauthorized
    case forbidden
    case conflict
    case rateLimited(retryAfterSeconds: Double?)
    case server(status: Int)
    case unexpected(status: Int)
    case badResponse(String)
}

// MARK: - the retry policy (C18, pure logic)

/// The bounded retry advisor: maps a TransportFailure to a
/// retry decision + the wait seconds (the engine's MutableClock
/// advances in tests; never a wall-clock assertion).
public enum RetryAdvisor {
    public static let maxAttempts = 6

    public static func shouldRetry(
        failure: TransportFailure,
        attempts: Int,
        maxAttempts: Int = maxAttempts)
            -> (retry: Bool, waitSeconds: Double?) {
        guard attempts < maxAttempts else {
            return (false, nil)        // dead-letter territory
        }
        switch failure {
        case .network, .server, .noHTTP:
            // exponential with the base-2^n formula (the trap
            // the fault-injection tests pinned). The 300s min is
            // DEFENSIVE: with maxAttempts 6 the retry budget ends
            // at 2^5 = 32s; the hard cap only binds hostile
            // server-supplied Retry-After values (below).
            let wait = min(300.0, pow(2.0, Double(attempts)))
            return (true, wait)
        case .rateLimited(let hint):
            if let s = hint {
                return (true, min(s, 300))   // honor Retry-After
            }
            return (true, min(300.0, pow(2.0, Double(attempts))))
        case .unauthorized:
            return (false, nil)      // re-register, not retry
        case .forbidden:
            return (false, nil)      // surface to the user
        case .conflict:
            return (false, nil)      // route to B02 resolution
        case .unexpected, .badResponse:
            return (false, nil)      // protocol errors, escalate
        }
    }
}
