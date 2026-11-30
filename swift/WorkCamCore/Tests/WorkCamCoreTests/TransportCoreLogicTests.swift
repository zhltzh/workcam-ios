// WORKCAM PRODUCT SOURCE - F02 tests: the cross-platform
// transport core's PURE LOGIC (the retry advisor + wire
// encoding) - REAL Windows Swift execution. The network calls
// need a server (they are the DEVICE/HTTP integration leg).

import XCTest
import WorkCamSync
import WorkCamEvidence
@testable import WorkCamSync

final class TransportCoreLogicTests: XCTestCase {

    // MARK: RetryAdvisor (the C18 policy, pure math)

    func test_network_failures_retry_exponentially() {
        for attempts in 0...5 {
            let (retry, wait) = RetryAdvisor.shouldRetry(
                failure: .network("timeout"), attempts: attempts)
            XCTAssertTrue(retry)
            let expected = min(300.0, pow(2.0, Double(attempts)))
            XCTAssertEqual(wait ?? 0, expected, accuracy: 0.01)
        }
    }

    func test_server_failures_retry_within_bounds() {
        // inside the retry budget (guard attempts < 6): the
        // exponential wait is 2^5 = 32s - the HIGHEST wait the
        // advisor can ever advise on the exponential path
        let (r, wait) = RetryAdvisor.shouldRetry(
            failure: .server(status: 503), attempts: 5)
        XCTAssertTrue(r)
        XCTAssertEqual(wait ?? 0, 32, accuracy: 0.01)
        // the 6th attempt dead-letters: bounded retry, never an
        // infinite loop (the 300s cap below is defensive; on the
        // exponential path the budget caps the wait at 32s first)
        let (r2, w2) = RetryAdvisor.shouldRetry(
            failure: .server(status: 503), attempts: 6)
        XCTAssertFalse(r2)
        XCTAssertNil(w2)
    }

    func test_retry_after_honored_and_clamped() {
        let (r, wait) = RetryAdvisor.shouldRetry(
            failure: .rateLimited(retryAfterSeconds: 20),
            attempts: 1)
        XCTAssertTrue(r)
        XCTAssertEqual(wait ?? 0, 20, accuracy: 0.01)
        // a hostile huge Retry-After clamps to 300
        let (r2, w2) = RetryAdvisor.shouldRetry(
            failure: .rateLimited(retryAfterSeconds: 99999),
            attempts: 1)
        XCTAssertTrue(r2)
        XCTAssertEqual(w2 ?? 0, 300, accuracy: 0.01)
    }

    func test_401_never_retries() {
        let (r, _) = RetryAdvisor.shouldRetry(
            failure: .unauthorized, attempts: 0)
        XCTAssertFalse(r, "401 is re-registration, not retry")
    }

    func test_403_never_retries() {
        let (r, _) = RetryAdvisor.shouldRetry(
            failure: .forbidden, attempts: 0)
        XCTAssertFalse(r)
    }

    func test_409_routes_to_resolution_not_retry() {
        let (r, _) = RetryAdvisor.shouldRetry(
            failure: .conflict, attempts: 0)
        XCTAssertFalse(r,
            "conflicts go to the B02 decision table, not retry")
    }

    func test_protocol_errors_never_retry() {
        let (r1, _) = RetryAdvisor.shouldRetry(
            failure: .unexpected(status: 418), attempts: 0)
        XCTAssertFalse(r1)
        let (r2, _) = RetryAdvisor.shouldRetry(
            failure: .badResponse("garbage"), attempts: 0)
        XCTAssertFalse(r2)
    }

    func test_dead_letter_at_max_attempts() {
        for f in [TransportFailure.network("x"),
                  TransportFailure.server(status: 500),
                  TransportFailure.noHTTP] {
            let (r, w) = RetryAdvisor.shouldRetry(
                failure: f, attempts: 6)
            XCTAssertFalse(r, "\(f) must dead-letter at max")
            XCTAssertNil(w)
        }
    }

    // MARK: wire encoding (the backend's real contract)

    func test_wire_batch_encodes_the_real_shape() throws {
        let wire = SyncBatchWire(operations: [
            OperationWire(operationID: "op-1",
                         op: "photo_register",
                         payload: .object(["local_id":
                                            .string("ph-1")]))
        ])
        let data = try JSONEncoder().encode(wire)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"operation_id\":\"op-1\""))
        XCTAssertTrue(json.contains("\"op\":\"photo_register\""))
        XCTAssertTrue(json.contains("\"operations\":["))
    }

    func test_receipt_wire_decodes_the_real_shape() throws {
        let json = """
        {"receipts":[
            {"operation_id":"op-1","status":"applied"},
            {"operation_id":"op-2","status":"rejected",
             "error":{"code":"revision_conflict",
                      "message":"stale base revision"}}
        ]}
        """
        let decoded = try JSONDecoder().decode(
            ReceiptListWire.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.receipts.count, 2)
        XCTAssertEqual(decoded.receipts[0].status, "applied")
        XCTAssertEqual(decoded.receipts[1].error?.code,
                       "revision_conflict")
    }

    func test_transport_failure_equality() {
        XCTAssertEqual(TransportFailure.unauthorized,
                       TransportFailure.unauthorized)
        XCTAssertEqual(
            TransportFailure.rateLimited(retryAfterSeconds: 30),
            TransportFailure.rateLimited(retryAfterSeconds: 30))
        XCTAssertNotEqual(TransportFailure.conflict,
                          TransportFailure.forbidden)
    }
}
