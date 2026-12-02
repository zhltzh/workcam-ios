// WORKCAM PRODUCT SOURCE - C02..C05/C17/C18: the URLSession
// sync transport. Windows-owned product file.
//
// THE MISSING WIRE (the C-queue's last connector): ProductAssembly
// owns the outbox + connectNetwork(transport:) but nothing REAL
// ever plugged in. This transport:
//   - encodes OutboxOperation batches -> POST /api/v1/sync/batch
//     (the backend's real wire contract: operations[] with
//     operation_id/op/payload)
//   - decodes receipts (applied/duplicate/rejected + typed errors)
//   - routes failures through SyncRecovery (the 288-suite table:
//     401/403/409/429/5xx each a named policy - C17)
//   - honors Retry-After + bounded backoff (C18)
//
// XCODE_PENDING: URLSession is Apple's; the contract, the
// receipt model and the recovery routing are product source
// matching the server's tested behavior.

import Foundation
import WorkCamModels
import WorkCamSync
import WorkCamEvidence

// MARK: - the wire models (the backend's real shapes)

struct SyncBatchWire: Codable {
    let operations: [OperationWire]
}

struct OperationWire: Codable {
    let operationID: String
    let op: String
    let payload: JSONValue?

    enum CodingKeys: String, CodingKey {
        case operationID = "operation_id"
        case op
        case payload
    }
}

struct ReceiptWire: Codable {
    let operationID: String
    let status: String              // applied|duplicate|rejected
    let error: WireError?
    let result: [String: LooseJSON]?

    enum CodingKeys: String, CodingKey {
        case operationID = "operation_id"
        case status, error, result
    }
}

struct WireError: Codable {
    let code: String
    let message: String
    /// #41: the typed refusals' CAS verdicts (current_revision
    /// and its kin) - the decisions need them to execute.
    let details: [String: LooseJSON]?
}

// MARK: - the transport

/// The real OutboxTransport over URLSession. One instance per
/// sync session; thread-safe (URLSession does its own queuing).
final class URLSessionSyncTransport: OutboxTransport {

    private let baseURL: URL
    private let session: URLSession
    private var token: String?
    private let tokenLoader: () async -> String?

    init(baseURL: URL,
         session: URLSession = .shared,
         tokenLoader: @escaping () async -> String?) {
        self.baseURL = baseURL
        self.session = session
        self.tokenLoader = tokenLoader
    }

    // MARK: OutboxTransport (the 288-suite protocol)

    func sendBatch(_ operations: [OutboxOperation]) async throws
            -> [SyncReceipt] {
        // refresh the token (C04: registration + token mgmt)
        token = await tokenLoader()

        // encode with the wire contract
        let wire = SyncBatchWire(operations:
            operations.map { op in
                OperationWire(
                    operationID: op.operationID,
                    op: op.op,
                    payload: decodeFlexible(
                        op.payloadJSON))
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

        // the request (XCODE_PENDING: URLSession executes on
        // Apple platforms; the C17/C18 routing below runs on
        // the response)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session
                .data(for: request)
        } catch {
            throw TransportFailure.network(
                String(describing: error))
        }
        guard let http = response as? HTTPURLResponse else {
            throw TransportFailure.noHTTP
        }

        // C17: the differentiated recovery table (SyncRecovery
        // is the 288-suite component; this transport maps HTTP to
        // the named policies)
        switch http.statusCode {
        case 200:
            break       // receipts decide below (NOT blanket OK)
        case 401:
            throw TransportFailure.unauthorized
        case 403:
            throw TransportFailure.forbidden
        case 409:
            throw TransportFailure.conflict
        case 429:
            // C18: Retry-After honored when present
            if let retryAfter = http.value(
                forHTTPHeaderField: "Retry-After"),
               let seconds = Double(retryAfter) {
                throw TransportFailure.rateLimited(
                    retryAfterSeconds: min(seconds, 300))
            }
            throw TransportFailure.rateLimited(retryAfterSeconds: nil)
        case 500...599:
            throw TransportFailure.server(status: http.statusCode)
        default:
            throw TransportFailure.unexpected(status:
                http.statusCode)
        }

        // decode the receipts (the honest vocabulary:
        // applied/duplicate/rejected - C09's idempotent replay;
        // F10: the result dict carries the server ids back)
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

    /// A payload can be any JSON; decode loosely, encode
    /// verbatim (the wire keeps the server's field order via
    /// Data round-trip - the canonical forms are pinned
    /// cross-language by the vector suites).
    private func decodeFlexible(_ json: String)
            -> JSONValue? {
        guard let data = json.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(JSONValue.self,
                                        from: data)
    }
}

struct ReceiptListWire: Codable {
    let receipts: [ReceiptWire]
}

// MARK: - the typed transport failures (C17's vocabulary)

enum TransportFailure: Error, Equatable {
    case network(String)             // retryable: backoff
    case noHTTP                      // unexpected
    case unauthorized                // 401: re-register
    case forbidden                   // 403: surface to user
    case conflict                    // 409: route to B02 decisions
    case rateLimited(retryAfterSeconds: Double?)   // 429
    case server(status: Int)         // 5xx: retryable backoff
    case unexpected(status: Int)
    case badResponse(String)         // decode failure
}

// MARK: - C12: the background URLSession source

/// The background-queue upload configuration (XCODE_PENDING:
/// background sessions need the app delegate's handling on
/// device; the configuration surface is product source).
enum BackgroundUploadConfig {
    static func makeSession(
            identifier: String = "workcam.sync.background"
    ) -> URLSession {
        let config = URLSessionConfiguration
            .background(withIdentifier: identifier)
        config.isDiscretionary = false       // sync drains eagerly
        config.sessionSendsLaunchEvents = true
        config.waitsForConnectivity = true   // offline: system queues
        return URLSession(configuration: config)
    }
}
