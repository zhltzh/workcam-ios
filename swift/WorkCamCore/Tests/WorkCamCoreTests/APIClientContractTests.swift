// TM-04 C08 (continuation): cancellation + error-model coverage
// for the type-safe API client. The client existed; these pin its
// transport contract. REAL Windows execution.

import XCTest
import WorkCamSync
import WorkCamEvidence      // JSONValue lives here

// MARK: - scripted transports

final class CancellationRecordingTransport: HTTPTransport,
                                            @unchecked Sendable {
    private let lock = NSLock()
    private var _calls = 0
    private var _sawCancellation = false

    var calls: Int {
        lock.lock(); defer { lock.unlock() }
        return _calls
    }
    var sawCancellation: Bool {
        lock.lock(); defer { lock.unlock() }
        return _sawCancellation
    }

    func request(_ method: String, _ path: String,
                 headers: [String: String],
                 body: Data?) async throws
            -> (status: Int, data: Data) {
        lock.lock()
        _calls += 1
        lock.unlock()
        // any exit past this point IS the cancellation being
        // observed by the transport: either the isCancelled
        // checkpoint fires, or Task.sleep (a cancellation-
        // responsive suspension) throws CancellationError from
        // inside the loop. defer records both paths.
        defer {
            lock.lock()
            _sawCancellation = true
            lock.unlock()
        }
        while !Task.isCancelled {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw CancellationError()
    }
}

final class StatusTransport: HTTPTransport {
    let status: Int
    let data: Data
    init(status: Int, data: Data) {
        self.status = status
        self.data = data
    }

    func request(_ method: String, _ path: String,
                 headers: [String: String],
                 body: Data?) async throws
            -> (status: Int, data: Data) {
        (status, data)
    }
}

final class BoomTransport: HTTPTransport {
    struct Boom: Error {}
    func request(_ method: String, _ path: String,
                 headers: [String: String],
                 body: Data?) async throws
            -> (status: Int, data: Data) {
        throw Boom()
    }
}

private struct FakeToken: TokenProvider {
    func currentToken() async -> String? { "token-1" }
}

private func client(_ transport: HTTPTransport) -> WorkCamAPIClient {
    WorkCamAPIClient(baseURL: "https://unit.test",
                     transport: transport, tokenProvider: FakeToken())
}

final class APIClientContractTests: XCTestCase {

    // MARK: cancellation

    func test_task_cancellation_propagates_to_the_transport()
            async {
        let transport = CancellationRecordingTransport()
        let api = client(transport)
        let task = Task {
            try await api.projects()
        }
        // wait for the FUNCTIONAL event (the call entered the
        // transport), never a fixed sleep: under suite load a fixed
        // 50ms can fire before the task even started, and cancel
        // would then land before the transport call - flaky.
        let deadline = Date().addingTimeInterval(10)
        while transport.calls == 0 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(transport.calls, 1,
                       "the call must reach the transport first")
        task.cancel()
        let result = await task.result
        switch result {
        case .success:
            XCTFail("a cancelled call must not report success")
        case .failure(let error):
            XCTAssertTrue(error is CancellationError,
                          "expected CancellationError, got \(error)")
        }
        XCTAssertTrue(transport.sawCancellation,
                      "cancellation must reach the transport")
    }

    // MARK: error model

    func test_http_error_maps_status_and_body() async {
        let body = #"{"detail":{"code":"revision_conflict","message":"stale","details":{"current_revision":2}}}"#
        let api = client(StatusTransport(
            status: 409, data: Data(body.utf8)))
        do {
            _ = try await api.projects()
            XCTFail("expected http error")
        } catch let APIError.http(status, body) {
            XCTAssertEqual(status, 409)
            XCTAssertEqual(body.code, "revision_conflict")
            XCTAssertEqual(body.message, "stale")
            XCTAssertEqual(body.details.currentRevision, 2)
        } catch {
            XCTFail("wrong error shape: \(error)")
        }
    }

    func test_transport_failure_is_wrapped_never_raw() async {
        let api = client(BoomTransport())
        do {
            _ = try await api.projects()
            XCTFail("expected transport error")
        } catch let error as APIError {
            guard case .transport = error else {
                return XCTFail("expected .transport, got \(error)")
            }
            // wrapped, and the description names the underlying
            XCTAssertTrue(
                String(describing: error).contains("transport"),
                "message must identify the transport failure")
        } catch {
            XCTFail("raw transport error leaked: \(error)")
        }
    }

    func test_decoding_failure_is_typed_not_fatal() async {
        let api = client(StatusTransport(
            status: 200, data: Data("not json".utf8)))
        do {
            _ = try await api.projects()
            XCTFail("expected decoding error")
        } catch let error as APIError {
            guard case .decoding = error else {
                return XCTFail("expected .decoding, got \(error)")
            }
        } catch {
            XCTFail("decoding leaked a raw error: \(error)")
        }
    }

    // MARK: receipt semantics (the sync contract's client half)

    private func receipt(_ status: String,
                         embedded: String? = nil)
            throws -> SyncBatchResponse.Receipt {
        let inner = embedded == nil
            ? "null"
            : #"{"status":"\#(embedded!)"}"#
        let json = """
        {"operation_id":"op-1","status":"\(status)",
         "result":\(inner),"error":null}
        """
        return try JSONDecoder().decode(
            SyncBatchResponse.Receipt.self,
            from: Data(json.utf8))
    }

    func test_receipt_applied_is_success() throws {
        if case .success = WorkCamAPIClient.receiptSucceeded(
            try receipt("applied")) {} else {
            XCTFail("applied must be success")
        }
    }

    func test_receipt_duplicate_is_success() throws {
        // replay IS success (idempotent convergence)
        if case .success = WorkCamAPIClient.receiptSucceeded(
            try receipt("duplicate")) {} else {
            XCTFail("duplicate must be success")
        }
    }

    func test_receipt_rejected_is_typed_failure() throws {
        if case .failure(let e) = WorkCamAPIClient.receiptSucceeded(
            try receipt("rejected")) {
            guard case .http(let status, _) = e else {
                return XCTFail("expected .http, got \(e)")
            }
            XCTAssertEqual(status, 409)
        } else {
            XCTFail("rejected must be failure")
        }
    }

    func test_duplicate_with_embedded_rejection_is_failure_not_swallowed() throws {
        // the server preserved a PRIOR rejection under the same op
        // id; surfacing that as success would silently swallow the
        // conflict (the exact contract this client pins)
        if case .failure(let e) = WorkCamAPIClient.receiptSucceeded(
            try receipt("duplicate", embedded: "rejected")) {
            guard case .http(_, let body) = e,
                  body.code == "sync_rejected" else {
                return XCTFail("expected sync_rejected, got \(e)")
            }
        } else {
            XCTFail("duplicate-with-embedded-rejection must fail")
        }
    }
}
