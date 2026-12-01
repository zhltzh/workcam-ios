// WORKCAM PRODUCT SOURCE - F09 tests: the paged download engine
// - the cursor's atomic advance, the failure freeze, the bounded
// loop. REAL Windows execution.

import XCTest
import WorkCamSync

// MARK: - the doubles

final class PagedTransport: DownsyncTransport, @unchecked Sendable {
    let pages: [DownsyncPage]
    private let lock = NSLock()
    private(set) var fetches: [(entity: String, cursor: String?)] = []

    init(pages: [DownsyncPage]) { self.pages = pages }

    func fetchPage(entityType: String,
                   cursor: String?) async throws -> DownsyncPage {
        lock.lock(); defer { lock.unlock() }
        fetches.append((entityType, cursor))
        // resolve the page by cursor position: nil = page 0, else
        // find the page that CARRIES this cursor as its next.
        // A cursor that maps onto the LAST page means the server
        // loops (the hostile-forever double) - serve that page
        // again, exactly like the infinite-stream server would.
        guard let cursor else { return pages[0] }
        guard let index = pages.firstIndex(where: {
            $0.nextCursor == cursor
        }) else {
            return DownsyncPage(items: [], nextCursor: nil)
        }
        return pages[index < pages.count - 1 ? index + 1 : index]
    }
}

final class MemoryCursorStore: DownsyncCursorStore,
        @unchecked Sendable {
    private let lock = NSLock()
    private var byEntity: [String: String] = [:]
    private(set) var advances: [String: String] = [:]

    func position(entityType: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return byEntity[entityType]
    }

    func advance(entityType: String, to cursor: String) throws {
        lock.lock(); defer { lock.unlock() }
        byEntity[entityType] = cursor
        advances[entityType] = cursor
    }
}

// MARK: - the tests

final class DownsyncTests: XCTestCase {

    private func page(_ n: Int, items: [String],
                      next: String?) -> DownsyncPage {
        DownsyncPage(items: items, nextCursor: next)
    }

    // 1. the full walk: every page in order, the cursor advances
    //    per page, the empty page terminates
    func test_walks_every_page_and_terminates() async throws {
        let transport = PagedTransport(pages: [
            page(0, items: ["a", "b"], next: "c1"),
            page(1, items: ["c"], next: "c2"),
            page(2, items: [], next: nil),
        ])
        let store = MemoryCursorStore()
        let engine = DownsyncEngine(transport: transport,
                                    cursorStore: store)
        var seen: [String] = []
        let n = try await engine.drain(entityType: "photo") {
            seen.append(contentsOf: $0.items)
        }
        XCTAssertEqual(seen, ["a", "b", "c"])
        XCTAssertEqual(n, 3)
        // the last advance left the cursor at c2 (the empty page
        // carries no next - the stored position is the LAST good
        // page boundary, the restart re-checks from there)
        XCTAssertEqual(store.position(entityType: "photo"), "c2")
    }

    // 2. F09's ATOMICITY: a handler failure on page 2 keeps the
    //    cursor at the page-1 boundary - the restart re-fetches
    //    the SAME page; nothing is skipped
    func test_handler_failure_freezes_the_cursor() async throws {
        let transport = PagedTransport(pages: [
            page(0, items: ["a"], next: "c1"),
            page(1, items: ["b"], next: "c2"),
            page(2, items: ["c"], next: nil),
        ])
        let store = MemoryCursorStore()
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
        XCTAssertEqual(handled, ["a", "b"],
            "the failing page WAS fetched and handled")
        XCTAssertEqual(store.position(entityType: "photo"),
                       "c1",
            "the cursor stays at the last SUCCESS boundary")
        // the restart: re-drain from c1 - the same page 2 comes
        var onRestart: [String] = []
        _ = try await engine.drain(entityType: "photo") {
            onRestart.append(contentsOf: $0.items)
        }
        XCTAssertEqual(onRestart, ["b", "c"],
            "the restart re-processes the frozen page - "
            + "nothing skipped, nothing lost")
    }

    // 3. the bounded loop: a hostile forever-next server cannot
    //    spin the client
    func test_bounded_loop_refuses_the_infinite_stream()
            async throws {
        let forever = page(0, items: ["x"], next: "loop")
        let transport = PagedTransport(pages: [forever])
        // every fetch returns the same page (cursor loop-forever:
        // first fetch nil -> page 0 (next=loop); then the resolver
        // looks for a page whose nextCursor == loop - page 0
        // itself - infinite)
        let store = MemoryCursorStore()
        let engine = DownsyncEngine(transport: transport,
                                    cursorStore: store,
                                    maxPages: 5)
        do {
            _ = try await engine.drain(entityType: "photo") {
                _ in
            }
            XCTFail("the bound must refuse the infinite stream")
        } catch let e as DownsyncError {
            XCTAssertEqual(e, .tooManyPages(5))
        }
    }

    // 4. the server closing the stream (nil next on a NON-empty
    //    page) terminates cleanly after that page
    func test_nil_next_cursor_terminates() async throws {
        let transport = PagedTransport(pages: [
            page(0, items: ["a", "b"], next: nil),
        ])
        let store = MemoryCursorStore()
        let engine = DownsyncEngine(transport: transport,
                                    cursorStore: store)
        var seen: [String] = []
        let n = try await engine.drain(entityType: "project") {
            seen.append(contentsOf: $0.items)
        }
        XCTAssertEqual(seen, ["a", "b"])
        XCTAssertEqual(n, 1)
        XCTAssertNil(store.position(entityType: "project"),
            "no advance when the server closed the stream")
    }

    // 5. the empty first page = the clean no-op
    func test_empty_first_page_is_the_no_op() async throws {
        let transport = PagedTransport(pages: [
            page(0, items: [], next: nil),
        ])
        let store = MemoryCursorStore()
        let engine = DownsyncEngine(transport: transport,
                                    cursorStore: store)
        var seen: [String] = []
        let n = try await engine.drain(entityType: "photo") {
            seen.append(contentsOf: $0.items)
        }
        XCTAssertTrue(seen.isEmpty)
        XCTAssertEqual(n, 1)
        XCTAssertNil(store.position(entityType: "photo"))
    }
}
