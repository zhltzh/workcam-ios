// WORKCAM PRODUCT SOURCE - F09: the paged DOWNLOAD engine - the
// client twin of the server's cursor protocol (photo_batch's
// keyset pagination; the projects/photos list endpoints). The
// engine owns the loop and the cursor's ATOMIC ADVANCE; the
// caller owns what a page means (idempotent by contract - the
// server's stable keyset ordering + the same cursor resume).
//
// THE F09 RED LINES:
//   - the cursor advances ONLY after the page's handler SUCCEEDS
//     (a failure keeps the cursor at the page boundary - the
//     restart re-fetches the SAME page; nothing is skipped)
//   - the loop is bounded (maxPages) - a hostile/buggy server
//     that never ends cannot spin the client forever
//   - an empty page or a nil next-cursor terminates cleanly

import Foundation

/// One page of server rows (opaque JSON strings - the caller's
/// decoders own the shapes; the engine never guesses them).
public struct DownsyncPage: Sendable, Equatable {
    public let items: [String]
    public let nextCursor: String?

    public init(items: [String], nextCursor: String?) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

public protocol DownsyncTransport: Sendable {
    /// Fetch ONE page AFTER the cursor (nil = from the start).
    /// The server's keyset ordering + the cursor token make the
    /// fetch deterministic and resumable.
    func fetchPage(entityType: String,
                   cursor: String?) async throws -> DownsyncPage
}

public protocol DownsyncCursorStore: Sendable {
    func position(entityType: String) -> String?
    func advance(entityType: String, to cursor: String) throws
}

public enum DownsyncError: Error, Equatable {
    case tooManyPages(Int)
}

public final class DownsyncEngine: @unchecked Sendable {

    public typealias PageHandler = (_ page: DownsyncPage)
        throws -> Void

    private let transport: DownsyncTransport
    private let cursorStore: DownsyncCursorStore
    private let maxPages: Int

    public init(transport: DownsyncTransport,
                cursorStore: DownsyncCursorStore,
                maxPages: Int = 200) {
        self.transport = transport
        self.cursorStore = cursorStore
        self.maxPages = maxPages
    }

    /// Pull every page after the stored cursor, handing each
    /// page to the handler. The cursor advances ONLY on handler
    /// success (atomicity: a crash mid-drain re-fetches the same
    /// page; the handler must therefore be idempotent - the
    /// server's stable ordering makes that natural).
    /// Returns the number of pages processed.
    @discardableResult
    public func drain(entityType: String,
                      handle: @escaping PageHandler) async throws
            -> Int {
        var cursor = cursorStore.position(entityType: entityType)
        var pages = 0
        while true {
            let page = try await transport.fetchPage(
                entityType: entityType, cursor: cursor)
            guard pages < maxPages else {
                throw DownsyncError.tooManyPages(maxPages)
            }
            // the handler decides: only on ITS success does the
            // cursor move (a failure = retry the same page)
            try handle(page)
            pages += 1
            if page.items.isEmpty {
                return pages       // the end: nothing new
            }
            guard let next = page.nextCursor else {
                return pages       // the server closed the stream
            }
            try cursorStore.advance(entityType: entityType,
                                    to: next)
            cursor = next
        }
    }
}
