// DAY-MARATHON-01 D01-D07: sync fault-injection tests - the
// full lifecycle of operations through every failure mode the
// sheet names. All against the REAL OutboxEngine + REAL store
// (memory or SQLite-backed); transport failures are scripted
// doubles (the network is not needed to test the STATE
// MACHINE).
//
// Coverage map (per the sheet):
//   D02: pending->sending->acknowledged/failed/conflict lifecycle
//   D03: duplicate upload idempotency (receipt='duplicate' -> acknowledged)
//   D04: transport failure -> back to pending with backoff
//   D05: server succeeded but connection dropped mid-drain -> next
//        drain recovers via the duplicate receipt
//   D06: process restart -> recoverAfterRestart puts sending ops
//        back to pending (the server ledger tolerates the replay)
//   D07: dependency edges - op B waits for op A's ack

import XCTest
@testable import WorkCamSync

// MARK: - scripted transports for the fault matrix

/// Fails on the first N sendBatch calls, then succeeds.
final class FailsFirstN: SyncTransport, @unchecked Sendable {
    private var failed = 0
    let n: Int
    var receipts: [String: SyncReceipt] = [:]

    init(failFirst n: Int) { self.n = n }

    func sendBatch(_ operations: [OutboxOperation]) async throws
            -> [SyncReceipt] {
        if failed < n {
            failed += 1
            throw NSError(domain: "test", code: -1)
        }
        return operations.map {
            SyncReceipt(operationID: $0.operationID,
                       status: receipts[$0.operationID]?.status
                           ?? "applied")
        }
    }
}

/// Returns receipts claiming a mid-drain DROP: the server applied
/// but the response never arrived (the next drain replays and
/// gets 'duplicate').
final class DropsFirstResponse: SyncTransport, @unchecked Sendable {
    private var dropped = false

    func sendBatch(_ operations: [OutboxOperation]) async throws
            -> [SyncReceipt] {
        if !dropped {
            dropped = true
            throw NSError(domain: "test", code: -2)
        }
        return operations.map {
            SyncReceipt(operationID: $0.operationID,
                       status: "duplicate")
        }
    }
}

/// Always-applied transport (the happy path baseline).
final class AllApplied: SyncTransport {
    func sendBatch(_ operations: [OutboxOperation]) async throws
            -> [SyncReceipt] {
        operations.map {
            SyncReceipt(operationID: $0.operationID,
                       status: "applied")
        }
    }
}

// MARK: - the fault matrix

final class SyncFaultInjectionTests: XCTestCase {

    private func makeEngine(
        store: OutboxStore = InMemoryOutboxStore()) -> OutboxEngine {
        OutboxEngine(
            store: store,
            backoff: ExponentialBackoff(baseSeconds: 1,
                                        maxSeconds: 4,
                                        jitterRatio: 0),
            clock: MutableClock())
    }

    private func op(_ id: String, deps: [String] = []) -> OutboxOperation {
        OutboxOperation(operationID: id, op: "project_update",
                       payloadJSON: "{}", dependsOn: deps)
    }

    // D02: the full lifecycle
    func test_lifecycle_pending_sending_acknowledged() async throws {
        let engine = makeEngine()
        try engine.enqueue(op("d1"))

        let drain1 = try await engine.drain(transport: AllApplied())
        XCTAssertEqual(drain1, 1)
        let stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .acknowledged)
    }

    // D02: the conflict vocabulary routes to .conflict, not .failed
    func test_revision_conflict_routes_to_conflict_not_failed() async throws {
        let engine = makeEngine()
        try engine.enqueue(op("c1"))
        final class ConflictTransport: SyncTransport {
            func sendBatch(_ ops: [OutboxOperation]) async throws
                    -> [SyncReceipt] {
                ops.map {
                    SyncReceipt(operationID: $0.operationID,
                              status: "rejected",
                              errorCode: "revision_conflict")
                }
            }
        }
        _ = try await engine.drain(transport: ConflictTransport())
        let stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .conflict)
        XCTAssertEqual(stored.lastErrorCode, "revision_conflict")
    }

    // D03: duplicate receipts are acknowledged (idempotent replay)
    func test_duplicate_receipt_is_acknowledged() async throws {
        let engine = makeEngine()
        try engine.enqueue(op("dup1"))
        final class DuplicateTransport: SyncTransport {
            func sendBatch(_ ops: [OutboxOperation]) async throws
                    -> [SyncReceipt] {
                ops.map {
                    SyncReceipt(operationID: $0.operationID,
                              status: "duplicate")
                }
            }
        }
        _ = try await engine.drain(transport: DuplicateTransport())
        let stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .acknowledged)
    }

    // D04: transport failure -> pending + backoff + retry succeeds
    func test_transport_failure_backs_off_then_retries() async throws {
        let clock = MutableClock()
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(baseSeconds: 1,
                                        maxSeconds: 4,
                                        jitterRatio: 0),
            clock: clock)
        try engine.enqueue(op("f1"))
        let transport = FailsFirstN(failFirst: 1)

        let d1 = try await engine.drain(transport: transport)
        XCTAssertEqual(d1, 0)                       // no acks
        var stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .pending)
        XCTAssertEqual(stored.attempts, 1)
        XCTAssertNotNil(stored.nextAttemptAt)

        // not due yet (clock hasn't moved; backoff = 1*2^1 = 2s)
        let d2 = try await engine.drain(transport: transport)
        XCTAssertEqual(d2, 0, "not due yet")

        // advance past the backoff (2s + margin) -> due
        clock.advance(by: 3)
        let d3 = try await engine.drain(transport: transport)
        XCTAssertEqual(d3, 1)
        stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .acknowledged)
    }

    // D05: the mid-drain drop - first drain throws, second drain
    // (after backoff) gets 'duplicate' receipts -> acknowledged
    func test_mid_drain_drop_recovers_via_duplicate_receipts()
            async throws {
        let clock = MutableClock()
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(baseSeconds: 1,
                                        maxSeconds: 4,
                                        jitterRatio: 0),
            clock: clock)
        try engine.enqueue(op("m1"))
        let drops = DropsFirstResponse()

        _ = try await engine.drain(transport: drops)
        var stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .pending)
        XCTAssertEqual(stored.lastErrorCode, "transport_error")
        XCTAssertEqual(stored.attempts, 1)

        // not due yet (backoff = 1*2^1 = 2s hasn't elapsed)
        let d2 = try await engine.drain(transport: drops)
        XCTAssertEqual(d2, 0, "op not due yet - backoff holds")

        // advance past the backoff -> due
        clock.advance(by: 3)
        _ = try await engine.drain(transport: drops)
        stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .acknowledged)
        XCTAssertEqual(stored.lastErrorCode, nil)
    }

    // D06: process restart recovery - 'sending' ops return to
    // pending (the server ledger tolerates the replay)
    func test_restart_recovers_sending_to_pending() async throws {
        let engine = makeEngine()
        try engine.enqueue(op("r1"))

        // simulate the crash: hand-write a 'sending' state
        var sending = engine.store.loadAll().first!
        sending.state = .sending
        try engine.store.save(sending)

        try engine.recoverAfterRestart()
        let stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .pending)
    }

    // D07: dependency edges - op B waits for op A's ack (they do
    // NOT resolve intra-batch: deps only unlock on ALREADY-acked
    // operations - the safety design)
    func test_dependent_waits_for_producer_ack() async throws {
        let engine = makeEngine()
        try engine.enqueue(op("A"))
        try engine.enqueue(op("B", deps: ["A"]))

        // first drain: A is dependency-free; B's dep not yet acked
        // (A is in the SAME batch but not yet acknowledged) -> B
        // stays pending
        _ = try await engine.drain(transport: AllApplied())
        var states = Dictionary(engine.store.loadAll().map {
            ($0.operationID, $0.state)
        }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(states["A"], .acknowledged)
        XCTAssertEqual(states["B"], .pending,
            "B must wait: deps only unlock on PRIOR acks")

        // second drain: A is acked now, B is free
        _ = try await engine.drain(transport: AllApplied())
        states = Dictionary(engine.store.loadAll().map {
            ($0.operationID, $0.state)
        }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(states["B"], .acknowledged)
    }

    // D07: a dependency on a CONFLICT op does not block others
    func test_conflicted_producer_does_not_block_independent_ops()
            async throws {
        let engine = makeEngine()
        try engine.enqueue(op("X"))     // will conflict
        try engine.enqueue(op("Y"))     // independent, succeeds
        final class MixedTransport: SyncTransport {
            func sendBatch(_ ops: [OutboxOperation]) async throws
                    -> [SyncReceipt] {
                ops.map {
                    $0.operationID == "X"
                        ? SyncReceipt(operationID: "X",
                                     status: "rejected",
                                     errorCode: "revision_conflict")
                        : SyncReceipt(operationID: "Y",
                                     status: "applied")
                }
            }
        }
        _ = try await engine.drain(transport: MixedTransport())
        let states = Dictionary(engine.store.loadAll().map {
            ($0.operationID, $0.state)
        }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(states["X"], .conflict)
        XCTAssertEqual(states["Y"], .acknowledged)
    }

    // D09: the conflict resolution path - the user's keep-local
    // decision resubmits via resolveConflict with a new payload
    func test_resolve_conflict_keep_local_requeues() async throws {
        let engine = makeEngine()
        try engine.enqueue(op("k1"))
        final class ConflictTransport: SyncTransport {
            func sendBatch(_ ops: [OutboxOperation]) async throws
                    -> [SyncReceipt] {
                ops.map {
                    SyncReceipt(operationID: $0.operationID,
                              status: "rejected",
                              errorCode: "revision_conflict")
                }
            }
        }
        _ = try await engine.drain(transport: ConflictTransport())
        var stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .conflict)

        // keep-local = resubmit the LOCAL payload (the engine's
        // resolveConflict path: rebase + requeue)
        try engine.resolveConflict(
            operationID: "k1", newPayloadJSON: "{}")
        stored = engine.store.loadAll().first!
        XCTAssertEqual(stored.state, .pending)
        XCTAssertEqual(stored.attempts, 0)
    }
}
