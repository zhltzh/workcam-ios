// TM67/TM70 rule tests - the same honesty contracts as the Python
// suites (TM33/TM32): restart recovery, dependency ordering, typed
// conflicts never silently retried, violations never patched.
// STATUS: CROSS_PLATFORM_PENDING (authored on Windows, Mac compiles).

import XCTest
@testable import WorkCamSync

final class OutboxRuleTests: XCTestCase {

    func makeEngine() -> OutboxEngine {
        OutboxEngine(store: InMemoryOutboxStore(),
                     backoff: ExponentialBackoff(baseSeconds: 1,
                                                 maxSeconds: 2,
                                                 jitterRatio: 0),
                     clock: FixedClock())
    }

    /// Scripted transport: returns preset receipts per call.
    final class ScriptedTransport: SyncTransport {
        var batches: [[OutboxOperation]] = []
        var scriptedResults: [[SyncReceipt]]
        init(scriptedResults: [[SyncReceipt]]) {
            self.scriptedResults = scriptedResults
        }
        func sendBatch(_ operations: [OutboxOperation]) async throws
                -> [SyncReceipt] {
            batches.append(operations)
            if scriptedResults.isEmpty {
                return operations.map {
                    SyncReceipt(operationID: $0.operationID,
                                status: "applied")
                }
            }
            return scriptedResults.removeFirst()
        }
    }

    func test_duplicate_operation_id_refused() throws {
        let engine = makeEngine()
        try engine.enqueue(OutboxOperation(operationID: "op-1",
                                           op: "project_create",
                                           payloadJSON: "{}"))
        XCTAssertThrowsError(try engine.enqueue(
            OutboxOperation(operationID: "op-1", op: "project_create",
                            payloadJSON: "{}"))) { err in
            guard case OutboxError.duplicateOperationID = err else {
                return XCTFail("expected duplicateOperationID")
            }
        }
    }

    func test_missing_dependency_refused() throws {
        let engine = makeEngine()
        XCTAssertThrowsError(try engine.enqueue(
            OutboxOperation(operationID: "op-2", op: "annotation_create",
                            payloadJSON: "{}",
                            dependsOn: ["op-ghost"]))) { err in
            guard case OutboxError.dependencyMissing = err else {
                return XCTFail("expected dependencyMissing")
            }
        }
    }

    func test_dependency_not_sent_before_ack() async throws {
        let engine = makeEngine()
        try engine.enqueue(OutboxOperation(
            operationID: "a", op: "photo_register",
            payloadJSON: "{}"))
        try engine.enqueue(OutboxOperation(
            operationID: "b", op: "annotation_create",
            payloadJSON: "{}", dependsOn: ["a"]))
        let transport = ScriptedTransport(
            scriptedResults: [[SyncReceipt(
                operationID: "a", status: "rejected",
                errorCode: "invalid_payload",
                errorMessage: "bad")]])
        // batch 1: 'b' is NOT in it (depends on unacked 'a')
        _ = try await engine.drain(transport: transport)
        XCTAssertEqual(transport.batches[0].count, 1)
        XCTAssertEqual(transport.batches[0][0].operationID, "a")
    }

    func test_conflict_is_surfaced_never_retried() async throws {
        let engine = makeEngine()
        try engine.enqueue(OutboxOperation(
            operationID: "c", op: "project_update",
            payloadJSON: "{}"))
        let transport = ScriptedTransport(
            scriptedResults: [[SyncReceipt(
                operationID: "c", status: "rejected",
                errorCode: "revision_conflict",
                errorMessage: "current 3")]])
        _ = try await engine.drain(transport: transport)
        let op = engine.store.loadAll().first!
        XCTAssertEqual(op.state, .conflict)
        XCTAssertEqual(op.lastErrorCode, "revision_conflict")
        // drain again: the conflicted op is NOT re-sent
        _ = try await engine.drain(transport: transport)
        XCTAssertEqual(transport.batches.count, 1)
        // manual resolution re-arms it under the same id
        try engine.resolveConflict(operationID: "c",
                                   newPayloadJSON: "{\"rev\":3}")
        let reArmed = engine.store.loadAll().first!
        XCTAssertEqual(reArmed.state, .pending)
        XCTAssertEqual(reArmed.attempts, 0)
    }

    func test_transport_failure_backs_off_and_retries() async throws {
        final class FailingOnce: SyncTransport {
            var calls = 0
            func sendBatch(_ operations: [OutboxOperation]) async
                    throws -> [SyncReceipt] {
                calls += 1
                if calls == 1 { throw NSError(domain: "net", code: 1) }
                return operations.map {
                    SyncReceipt(operationID: $0.operationID,
                                status: "applied")
                }
            }
        }
        let clock = MutableClock()
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(baseSeconds: 1, maxSeconds: 2,
                                        jitterRatio: 0),
            clock: clock)
        try engine.enqueue(OutboxOperation(
            operationID: "d", op: "project_create",
            payloadJSON: "{}"))
        let transport = FailingOnce()
        _ = try await engine.drain(transport: transport)
        var op = engine.store.loadAll().first!
        XCTAssertEqual(op.state, .pending)     // back in the queue
        XCTAssertEqual(op.attempts, 1)
        XCTAssertNotNil(op.nextAttemptAt)
        // advance past the backoff interval so the retry is DUE
        // (FixedClock never advances - see MutableClock's doc note)
        clock.advance(by: 2)
        _ = try await engine.drain(transport: transport)
        op = engine.store.loadAll().first!
        XCTAssertEqual(op.state, .acknowledged)
        XCTAssertEqual(transport.calls, 2)
    }

    func test_restart_recovers_sending_to_pending() async throws {
        let store = InMemoryOutboxStore()
        var mid = OutboxOperation(operationID: "e", op: "issue_create",
                                  payloadJSON: "{}")
        mid.state = .sending          // crash remnant
        try store.save(mid)
        let engine = OutboxEngine(store: store,
                                  backoff: ExponentialBackoff(),
                                  clock: FixedClock())
        XCTAssertEqual(try engine.recoverAfterRestart(), 1)
        XCTAssertEqual(engine.store.loadAll().first!.state, .pending)
    }

    func test_applied_and_duplicate_both_acknowledge() async throws {
        let engine = makeEngine()
        try engine.enqueue(OutboxOperation(
            operationID: "f1", op: "project_create",
            payloadJSON: "{}"))
        try engine.enqueue(OutboxOperation(
            operationID: "f2", op: "project_create",
            payloadJSON: "{}"))
        let transport = ScriptedTransport(
            scriptedResults: [[
                SyncReceipt(operationID: "f1", status: "applied"),
                SyncReceipt(operationID: "f2", status: "duplicate"),
            ]])
        let acked = try await engine.drain(transport: transport)
        XCTAssertEqual(acked, 2)
        XCTAssertEqual(
            engine.store.loadAll().filter { $0.state == .acknowledged }
                .count, 2)
    }

    // MARK: - F10: the id bridge (applied CREATE receipts write it)

    private final class RecordingIDMapSink: ReceiptIDMapSink,
            @unchecked Sendable {
        private let lock = NSLock()
        private(set) var entries:
            [(local: String, server: String, entity: String)] = []
        func map(localID: String, serverID: String,
                 entityType: String) {
            lock.lock(); defer { lock.unlock() }
            entries.append((localID, serverID, entityType))
        }
    }

    private final class IDMapReceiptTransport: SyncTransport {
        let receipts: [SyncReceipt]
        init(receipts: [SyncReceipt]) { self.receipts = receipts }
        func sendBatch(_ operations: [OutboxOperation])
                async throws -> [SyncReceipt] { receipts }
    }

    func test_F10_applied_create_receipt_writes_the_id_bridge()
            async throws {
        let sink = RecordingIDMapSink()
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(),
            clock: FixedClock(),
            idMapSink: sink)
        let create = OutboxOperation(
            operationID: "op-1", op: "project_create",
            payloadJSON: #"{"local_id":"proj-9"}"#)
        try engine.enqueue(create)
        let n = try await engine.drain(transport:
            IDMapReceiptTransport(receipts: [
                SyncReceipt(operationID: "op-1", status: "applied",
                            errorMessage: nil,
                            result: ["server_project_id": "S-77",
                                     "revision": "1"])
            ]))
        XCTAssertEqual(n, 1)
        XCTAssertEqual(sink.entries.count, 1,
            "an applied project_create must bridge the ids")
        XCTAssertEqual(sink.entries.first?.local, "proj-9")
        XCTAssertEqual(sink.entries.first?.server, "S-77")
        XCTAssertEqual(sink.entries.first?.entity, "project")
    }

    func test_F10_non_create_ops_and_missing_results_never_write()
            async throws {
        let sink = RecordingIDMapSink()
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(),
            clock: FixedClock(),
            idMapSink: sink)
        // a state op: no minted id in the result (nothing to bridge)
        try engine.enqueue(OutboxOperation(
            operationID: "op-a", op: "project_update",
            payloadJSON: #"{"local_id":"proj-9"}"#))
        // a create whose receipt forgot the server id (honest nil)
        try engine.enqueue(OutboxOperation(
            operationID: "op-b", op: "photo_register",
            payloadJSON: #"{"local_id":"ph-1"}"#))
        _ = try await engine.drain(transport:
            IDMapReceiptTransport(receipts: [
                SyncReceipt(operationID: "op-a", status: "applied",
                            errorMessage: nil,
                            result: ["revision": "4"]),
                SyncReceipt(operationID: "op-b", status: "applied",
                            errorMessage: nil, result: [:])
            ]))
        XCTAssertTrue(sink.entries.isEmpty,
            "no server id in the results - no bridge written")
    }
}

final class RecoverySMRuleTests: XCTestCase {

    func test_night04_shape_is_violation_never_patched() {
        // reference-before-evidence: a binding/link claim without the
        // bytes under it
        let f = PipelineFacts(metadataRow: true,
                              originalBytesOnDisk: false,
                              bindingRow: true)
        let plan = planRecovery(f)
        XCTAssertEqual(plan.state, .violation)
        XCTAssertEqual(plan.action, .reportViolation)
    }

    func test_verified_without_link_is_violation() {
        let f = PipelineFacts(metadataRow: true,
                              originalBytesOnDisk: true,
                              bindingRow: true,
                              evidenceLinkRow: false,
                              linkVerified: true)
        XCTAssertEqual(deriveState(f), .violation)
    }

    func test_ladder_states() {
        XCTAssertEqual(deriveState(PipelineFacts()), .empty)
        XCTAssertEqual(deriveState(
            PipelineFacts(metadataRow: true)), .registered)
        XCTAssertEqual(deriveState(
            PipelineFacts(originalBytesOnDisk: true)), .orphanBytes)
        XCTAssertEqual(deriveState(
            PipelineFacts(metadataRow: true,
                          originalBytesOnDisk: true)),
            .storedUnbound)
        XCTAssertEqual(deriveState(
            PipelineFacts(metadataRow: true,
                          originalBytesOnDisk: true,
                          bindingRow: true)), .bound)
        XCTAssertEqual(deriveState(
            PipelineFacts(metadataRow: true,
                          originalBytesOnDisk: true,
                          bindingRow: true,
                          evidenceLinkRow: true)),
            .evidencePending)
        XCTAssertEqual(deriveState(
            PipelineFacts(metadataRow: true,
                          originalBytesOnDisk: true,
                          bindingRow: true,
                          evidenceLinkRow: true,
                          linkFailed: true)), .evidenceFailed)
        XCTAssertEqual(deriveState(
            PipelineFacts(metadataRow: true,
                          originalBytesOnDisk: true,
                          bindingRow: true,
                          evidenceLinkRow: true,
                          linkVerified: true)), .trustedSigned)
    }

    func test_no_plan_is_destructive() {
        for f in [PipelineFacts(), PipelineFacts(metadataRow: true),
                  PipelineFacts(originalBytesOnDisk: true),
                  PipelineFacts(linkVerified: true)] {
            XCTAssertFalse(planRecovery(f).isDestructive)
        }
    }

    func test_capture_marker_completeness() {
        XCTAssertTrue(CaptureTransaction.isComplete(
            markerExists: true, originalHashesMatch: true,
            manifestParses: true))
        XCTAssertFalse(CaptureTransaction.isComplete(
            markerExists: false, originalHashesMatch: true,
            manifestParses: true))     // markerless = never evidence
    }
}

// MARK: - H05: the large offline backlog with dependencies
// (its own suite - the rules live with the engine)

final class OfflineBacklogH05Tests: XCTestCase {

    /// A transport that ACKs everything EXCEPT a poisoned id -
    /// the one failure must isolate.
    final class PoisonOnceTransport: SyncTransport,
            @unchecked Sendable {
        let poison: String
        init(poison: String) { self.poison = poison }
        func sendBatch(_ operations: [OutboxOperation])
                async throws -> [SyncReceipt] {
            operations.map { op in
                op.operationID == poison
                    ? SyncReceipt(operationID: op.operationID,
                                  status: "rejected",
                                  errorCode: "unknown_op",
                                  errorMessage: "poisoned")
                    : SyncReceipt(operationID: op.operationID,
                                  status: "applied")
            }
        }
    }

    func test_H05_500_op_backlog_one_failure_isolates() async
            throws {
        let engine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(),
            clock: FixedClock(date: Date(timeIntervalSince1970: 0)))
        // 500 ops: 250 independent + 250 chained (each depends on
        // its predecessor) - a realistic day's offline backlog
        for i in 0..<250 {
            try engine.enqueue(OutboxOperation(
                operationID: "ind-\(i)", op: "project_create",
                payloadJSON: "{}", dependsOn: []))
        }
        for i in 0..<250 {
            try engine.enqueue(OutboxOperation(
                operationID: String(format: "chain-%03d", i),
                op: "project_create",
                payloadJSON: "{}",
                dependsOn: i == 0 ? []
                    : [String(format: "chain-%03d", i - 1)]))
        }
        // drain is ONE BATCH per call (the caller loops) - pump
        // until the queue no longer offers pending work
        let transport = PoisonOnceTransport(poison: "ind-125")
        var total = 0
        // the chain advances one link per drain (the dependency
        // snapshot is per-call - the engine's real, conservative
        // semantics), so a 250-link chain takes 250+ rounds; the
        // independent lane drains in parallel batches of 50
        for round in 0..<260 {
            let n = try await engine.drain(transport: transport)
            total += n
            if round % 50 == 0 {
                print("H05 drain round \(round): cumulative \(total)")
            }
            if n == 0 { break }
        }
        XCTAssertEqual(total, 499,
            "499 of 500 acknowledged - the poisoned op isolates "
            + "(its failure touches nothing else)")
        let all = engine.store.loadAll()
        XCTAssertTrue(all.filter {
            $0.state == .failed && $0.operationID == "ind-125"
        }.count == 1, "exactly the poisoned op failed")
        XCTAssertTrue(all.filter {
            $0.state == .acknowledged
                && $0.operationID.hasPrefix("chain-")
        }.count == 250, "the whole chain lane landed")
        XCTAssertTrue(all.filter {
            $0.state == .acknowledged
                && $0.operationID.hasPrefix("ind-")
        }.count == 249, "249 of 250 independents landed")
    }

    func test_H05_backlog_survives_engine_restart() async throws {
        // queue, "restart" (a NEW engine over the SAME store),
        // drain - the backlog is the STORE's truth
        let store = InMemoryOutboxStore()
        let first = OutboxEngine(
            store: store, backoff: ExponentialBackoff(),
            clock: FixedClock(date: Date(timeIntervalSince1970: 0)))
        for i in 0..<100 {
            try first.enqueue(OutboxOperation(
                operationID: "r-\(i)", op: "project_create",
                payloadJSON: "{}", dependsOn: []))
        }
        let second = OutboxEngine(
            store: store, backoff: ExponentialBackoff(),
            clock: FixedClock(date: Date(timeIntervalSince1970: 0)))
        var total = 0
        for _ in 0..<10 {
            let n = try await second.drain(
                transport: PoisonOnceTransport(poison: "none"))
            total += n
            if n == 0 { break }
        }
        XCTAssertEqual(total, 100,
            "the new engine drains the old queue in full")
    }
}
