// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 H06 tests: the
// receipt pathologies - duplicates, reordering, PARTIAL replies
// (the one that found defect #44), and unknown ids. The drain's
// verdict table must hold under every shape a real wire can
// produce.

import XCTest
@testable import WorkCamSync

final class ReceiptPathologyH06Tests: XCTestCase {

    /// A transport with a scripted, FULLY-CONTROLLED reply.
    final class ScriptedReplyTransport: SyncTransport,
            @unchecked Sendable {
        let reply: () -> [SyncReceipt]
        init(reply: @escaping () -> [SyncReceipt]) {
            self.reply = reply
        }
        func sendBatch(_ operations: [OutboxOperation])
                async throws -> [SyncReceipt] {
            reply()
        }
    }

    private func makeEngine() -> OutboxEngine {
        OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(),
            clock: FixedClock(date: Date(timeIntervalSince1970: 0)))
    }

    private func enqueue(_ engine: OutboxEngine,
                         _ ids: [String]) throws {
        for id in ids {
            try engine.enqueue(OutboxOperation(
                operationID: id, op: "project_create",
                payloadJSON: "{}", dependsOn: []))
        }
    }

    // H06-a: REORDERED receipts - the verdict table is keyed by
    // operation id, so the wire order must not matter
    func test_H06_reordered_receipts_acknowledge_everything()
            async throws {
        let engine = makeEngine()
        try enqueue(engine, ["a", "b", "c", "d"])
        let acked = try await engine.drain(
            transport: ScriptedReplyTransport {
                // reverse order, interleaved statuses
                [
                    SyncReceipt(operationID: "d", status: "applied"),
                    SyncReceipt(operationID: "b", status: "applied"),
                    SyncReceipt(operationID: "c", status: "applied"),
                    SyncReceipt(operationID: "a", status: "applied"),
                ]
            })
        XCTAssertEqual(acked, 4)
        XCTAssertTrue(engine.store.loadAll().allSatisfy {
            $0.state == .acknowledged })
    }

    // H06-b: DUPLICATE receipts for one op - the dictionary keeps
    // the LAST one; the verdict is deterministic (applied wins
    // when duplicated applied+applied; a duplicate PAIR with
    // conflicting statuses resolves to the last wire word)
    func test_H06_duplicate_receipts_resolve_deterministically()
            async throws {
        let engine = makeEngine()
        try enqueue(engine, ["dup"])
        let acked = try await engine.drain(
            transport: ScriptedReplyTransport {
                [
                    SyncReceipt(operationID: "dup", status: "applied"),
                    SyncReceipt(operationID: "dup", status: "applied"),
                ]
            })
        XCTAssertEqual(acked, 1,
            "a duplicated applied receipt acknowledges ONCE")
        XCTAssertEqual(
            engine.store.loadAll().first?.state, .acknowledged)
    }

    // H06-c: THE PARTIAL REPLY (defect #44's finder): 4 ops sent,
    // 2 receipts back - the 2 unreceipted ops must return to
    // PENDING (never wedged in .sending); the honest backoff
    // advances their next attempt (the anti-spin guard), and the
    // next drain after the interval completes them
    func test_H06_partial_reply_unwedges_the_unreceipted()
            async throws {
        let clock = MutableClock(
            date: Date(timeIntervalSince1970: 1_000_000))
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(),
            clock: clock)
        try enqueue(engine, ["p1", "p2", "p3", "p4"])

        // round 1: only p1/p2 get receipts
        let acked1 = try await engine.drain(
            transport: ScriptedReplyTransport {
                [
                    SyncReceipt(operationID: "p1", status: "applied"),
                    SyncReceipt(operationID: "p2", status: "applied"),
                ]
            })
        XCTAssertEqual(acked1, 2)
        let after1 = engine.store.loadAll()
        XCTAssertEqual(after1.filter {
            $0.state == .acknowledged }.count, 2)
        XCTAssertEqual(after1.filter {
            $0.state == .pending }.count, 2,
            "the unreceipted ops are PENDING again - never "
            + "wedged in .sending (defect #44)")
        XCTAssertTrue(after1.filter {
            $0.state == .pending }.allSatisfy {
            $0.lastErrorCode == "receipt_missing" },
            "the honest evidence: why it resubmits")

        // the backoff's interval passes (the anti-spin guard is
        // REAL: a hostile always-empty reply cannot spin the
        // client hot - the ops wait their turn)
        clock.advance(by: 10)

        // round 2: the full reply completes the pair
        let acked2 = try await engine.drain(
            transport: ScriptedReplyTransport {
                [
                    SyncReceipt(operationID: "p3", status: "applied"),
                    SyncReceipt(operationID: "p4", status: "applied"),
                ]
            })
        XCTAssertEqual(acked2, 2)
        XCTAssertEqual(engine.store.loadAll().filter {
            $0.state == .acknowledged }.count, 4)
    }

    // H06-d: UNKNOWN receipt ids (a late/stray reply for an op
    // not in this batch) - ignored without touching the batch's
    // own verdicts
    func test_H06_unknown_receipt_ids_are_ignored() async throws {
        let engine = makeEngine()
        try enqueue(engine, ["k1", "k2"])
        let acked = try await engine.drain(
            transport: ScriptedReplyTransport {
                [
                    SyncReceipt(operationID: "k1", status: "applied"),
                    SyncReceipt(operationID: "k2", status: "applied"),
                    // strays from some other device/batch
                    SyncReceipt(operationID: "ghost-a",
                                status: "applied"),
                    SyncReceipt(operationID: "ghost-b",
                                status: "rejected",
                                errorCode: "revision_conflict",
                                errorMessage: "stray"),
                ]
            })
        XCTAssertEqual(acked, 2)
        XCTAssertEqual(engine.store.loadAll().count, 2,
            "stray receipts create no rows")
        XCTAssertTrue(engine.store.loadAll().allSatisfy {
            $0.state == .acknowledged })
    }
}
