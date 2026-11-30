// TM-05 F06: network flapping (online/offline alternation) at the
// outbox layer. REAL Windows execution.
//
// Two distinct realities pinned:
//  1. transport-level flap (offline): the whole in-flight batch
//     fails -> backoff -> the SAME ops re-send. With a dependency
//     chain the batches are naturally one-op-per-round, so the
//     flap schedule exercises the retry path op by op and still
//     converges everything.
//  2. receipt-level rejection (server said NO to one op): the
//     other ops in the batch are unaffected (single conflict never
//     blocks independent tasks - the F-queue acceptance rule).

import XCTest
@testable import WorkCamSync

enum OfflineFlapFailure: Error { case offline }

/// Batch-indexed flap: batch 1 OK, batch 2 offline, batch 3 OK...
final class FlappingTransport: SyncTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var batches = 0
    private(set) var offlineHits = 0

    func sendBatch(_ operations: [OutboxOperation]) async throws
            -> [SyncReceipt] {
        lock.lock(); defer { lock.unlock() }
        batches += 1
        if batches % 2 == 0 {
            offlineHits += 1
            throw OfflineFlapFailure.offline
        }
        return operations.map {
            SyncReceipt(operationID: $0.operationID,
                        status: "applied") }
    }
}

final class FlappingConvergenceTests: XCTestCase {

    private func enqueue(_ engine: OutboxEngine, _ id: String,
                         deps: [String] = []) throws {
        try engine.enqueue(OutboxOperation(
            operationID: id, op: "project_update",
            payloadJSON: "{}", dependsOn: deps))
    }

    func test_transport_flap_converges_a_dependency_chain() async
            throws {
        let clock = MutableClock()
        let transport = FlappingTransport()
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(baseSeconds: 1,
                                        maxSeconds: 2,
                                        jitterRatio: 0),
            clock: clock)

        // chain: op-0 -> op-1 -> ... -> op-5. Each drain round
        // carries exactly ONE op (dependency-closed subset), so
        // the flap schedule hits the retry path repeatedly.
        try enqueue(engine, "op-0")
        for i in 1..<6 {
            try enqueue(engine, "op-\(i)", deps: ["op-\(i-1)"])
        }

        var rounds = 0
        while engine.store.loadAll().contains(where: {
            $0.state != .acknowledged }) && rounds < 40 {
            _ = try await engine.drain(transport: transport)
            clock.advance(by: 2)      // retry-due (clock-injected)
            rounds += 1
        }

        let final = engine.store.loadAll()
        XCTAssertEqual(
            final.filter { $0.state == .acknowledged }.count, 6,
            "every chained op must converge through the flap")
        XCTAssertGreaterThan(transport.offlineHits, 0,
            "the flap schedule must actually exercise offline hits")
        XCTAssertGreaterThan(rounds, 6,
            "convergence must have taken retry rounds, not one pass")
    }

    func test_single_rejected_op_never_blocks_independent_ops()
            async throws {
        // receipt-level: the server REJECTS the poison op (typed
        // conflict class), every other op in the SAME batch
        // applies. One bad op never poisons its batchmates.
        final class OneRejectTransport: SyncTransport {
            func sendBatch(_ operations: [OutboxOperation])
                    async throws -> [SyncReceipt] {
                operations.map {
                    $0.operationID == "poison"
                        ? SyncReceipt(operationID: $0.operationID,
                                      status: "rejected",
                                      errorCode: "revision_conflict",
                                      errorMessage: "typed conflict")
                        : SyncReceipt(operationID: $0.operationID,
                                      status: "applied") }
            }
        }
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(baseSeconds: 1,
                                        maxSeconds: 2,
                                        jitterRatio: 0),
            clock: FixedClock())
        try enqueue(engine, "poison")
        for i in 0..<3 {
            try enqueue(engine, "independent-\(i)")
        }

        _ = try await engine.drain(
            transport: OneRejectTransport())

        let states = Dictionary(
            engine.store.loadAll().map {
                ($0.operationID, $0.state) },
            uniquingKeysWith: { a, _ in a })
        // the poison op routes to the conflict state (typed, user-
        // surfaced, NEVER auto-retried)
        XCTAssertEqual(states["poison"], OutboxState.conflict)
        // its batchmates all applied
        for i in 0..<3 {
            XCTAssertEqual(states["independent-\(i)"],
                          OutboxState.acknowledged,
                          "independent ops must not be blocked")
        }
    }

    func test_midflight_drop_then_resend_converges_once() async
            throws {
        // flap AFTER the ledger would have seen the batch: the
        // client never saw the ACK, re-sends, and the RECEIPT says
        // duplicate (the server decided already - F05's client side)
        final class MidflightDropTransport: SyncTransport,
                                        @unchecked Sendable {
            private let lock = NSLock()
            private(set) var applied: [String: Int] = [:]

            func sendBatch(_ operations: [OutboxOperation])
                    async throws -> [SyncReceipt] {
                lock.lock(); defer { lock.unlock() }
                for op in operations {
                    applied[op.operationID, default: 0] += 1
                }
                if applied[operations[0].operationID] == 1 {
                    throw OfflineFlapFailure.offline   // ACK lost
                }
                // resend: the ledger answers duplicate
                return operations.map {
                    SyncReceipt(operationID: $0.operationID,
                                status: "duplicate") }
            }
        }
        let clock = MutableClock()
        let transport = MidflightDropTransport()
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(baseSeconds: 1,
                                        maxSeconds: 2,
                                        jitterRatio: 0),
            clock: clock)
        try enqueue(engine, "op-x")

        for _ in 0..<6 {
            _ = try await engine.drain(transport: transport)
            clock.advance(by: 2)
        }
        XCTAssertEqual(engine.store.loadAll().first?.state,
                       OutboxState.acknowledged)
        XCTAssertEqual(transport.applied["op-x"], 2,
            "exactly one resend after the drop, then converged")
    }
}
