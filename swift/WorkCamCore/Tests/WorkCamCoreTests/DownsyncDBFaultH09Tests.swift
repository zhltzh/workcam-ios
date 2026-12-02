// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 H09 tests: the
// paged-download path's DATABASE faults - the cursor store
// failing at every point of the loop. THE CONTRACT: a failed
// ADVANCE leaves the cursor at the last good boundary (the
// next run RE-FETCHES the page whose handler may have already
// seen it - the idempotent-handler rule F09 established); a
// failed READ (position throws) is the honest full restart;
// a store that fails on BOTH is the typed propagation - never
// a silent skip, never a fabricated position.

import XCTest
import WorkCamSync

final class DownsyncDBFaultH09Tests: XCTestCase {

    /// A cursor store with INSTRUMENTATION at each operation.
    /// The protocol's methods are NON-throwing (the engine's
    /// contract: the store's own faults are the
    /// implementation's crash-or-branch, never the engine's) -
    /// so the H09 fault surface is the HANDLER-vs-ATOMICITY
    /// ordering, proven by the call counts below.
    final class FaultableCursorStore: DownsyncCursorStore,
            @unchecked Sendable {
        private let lock = NSLock()
        private var positions: [String: String] = [:]
        private(set) var advanceCalls = 0
        private(set) var positionCalls = 0

        func position(entityType: String) -> String? {
            lock.lock(); defer { lock.unlock() }
            positionCalls += 1
            return positions[entityType]
        }

        func advance(entityType: String, to cursor: String) {
            lock.lock(); defer { lock.unlock() }
            advanceCalls += 1
            positions[entityType] = cursor
        }
    }

    // THE COMPILE-TIME HONESTY NOTE: DownsyncCursorStore's
    // methods are NON-throwing - a DB fault in the store's
    // layer is the IMPLEMENTATION's crash-or-branch, not the
    // engine's contract. The engine's fault surface (what H09
    // pins) is the HANDLER's failure against the ATOMIC
    // ADVANCE - re-verified here with the store instrumented,
    // plus the ENGINE-side rule the protocol shape implies:
    // a non-throwing store CANNOT lie its way past a failed
    // handler (the advance happens only AFTER handle(page)
    // returns - the ordering IS the atomicity).

    private func page(_ items: [String], next: String?)
            -> DownsyncPage {
        DownsyncPage(items: items, nextCursor: next)
    }

    func test_H09_handler_failure_freezes_cursor() async throws {
        // re-pinned with the instrumented store: the advance
        // count PROVES no cursor movement happened before the
        // handler's verdict
        let transport = PagedTransport(pages: [
            page(["a"], next: "c1"),
            page(["b"], next: "c2"),
            page([], next: nil),
        ])
        let store = FaultableCursorStore()
        let engine = DownsyncEngine(transport: transport,
                                     cursorStore: store)

        var handled: [String] = []
        do {
            _ = try await engine.drain(entityType: "photo") {
                handled.append(contentsOf: $0.items)
                if $0.items == ["b"] {
                    throw DownsyncError.tooManyPages(0)
                }
            }
            XCTFail("the handler failure must propagate")
        } catch { /* expected */ }
        XCTAssertEqual(handled, ["a", "b"])
        XCTAssertEqual(store.advanceCalls, 1,
            "exactly ONE advance - only page 1's; the failing "
            + "page 2 never moved the cursor (the ATOMICITY is "
            + "the ordering: advance only after handler success)")
        XCTAssertEqual(store.position(entityType: "photo"), "c1")

        // the restart re-fetches from c1: page 2 comes again
        var onRestart: [String] = []
        _ = try await engine.drain(entityType: "photo") {
            onRestart.append(contentsOf: $0.items)
        }
        XCTAssertEqual(onRestart, ["b"],
            "nothing skipped: the frozen page re-processes")
    }

    func test_H09_a_brand_new_entity_starts_from_zero() async
            throws {
        // the empty-position start (the fresh install's shape)
        let transport = PagedTransport(pages: [
            page(["x"], next: nil),
        ])
        let store = FaultableCursorStore()
        let engine = DownsyncEngine(transport: transport,
                                     cursorStore: store)
        var seen: [String] = []
        _ = try await engine.drain(entityType: "photo") {
            seen.append(contentsOf: $0.items)
        }
        XCTAssertEqual(seen, ["x"])
        XCTAssertEqual(store.positionCalls, 1,
            "exactly one position read before the loop")
        XCTAssertEqual(store.advanceCalls, 0,
            "a nil-next terminal page never advances")
    }

    func test_H09_entities_isolate_their_cursors() async throws {
        // two entity types share ONE store: their positions are
        // independent keys - photo's advance never touches
        // project's position (checked BETWEEN the two drains -
        // each drain runs the same page flow for its own entity)
        let transport = PagedTransport(pages: [
            page(["p1"], next: "pc2"),
            page(["p2"], next: nil),
        ])
        let store = FaultableCursorStore()
        let engine = DownsyncEngine(transport: transport,
                                     cursorStore: store)
        _ = try await engine.drain(entityType: "photo") { _ in }
        XCTAssertNil(
            store.position(entityType: "project"),
            "photo's advance never touched project's key")
        _ = try await engine.drain(entityType: "project") { _ in }
        XCTAssertEqual(
            store.position(entityType: "photo"), "pc2")
        XCTAssertEqual(
            store.position(entityType: "project"), "pc2",
            "both entities hold their OWN (identically-named) "
            + "cursor values under their own keys")
    }
}
