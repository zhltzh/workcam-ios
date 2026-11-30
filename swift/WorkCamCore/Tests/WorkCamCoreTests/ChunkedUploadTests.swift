// WORKCAM PRODUCT SOURCE - F07/F08 tests: the chunked-upload
// client's REAL state machine - the 253-line actor had ZERO
// tests (CROSS_PLATFORM_PENDING, authored but never executed);
// the Windows toolchain runs it now. The in-memory transport
// mirrors the TM35 server rules (echo verification, idempotent
// chunks, status truth, complete+bind, integrity verdicts).

import XCTest
import WorkCamSync

// MARK: - the in-memory TM35 server (the rule mirror)

final class MemoryUploadServer: UploadTransport, @unchecked Sendable {
    private let lock = NSLock()
    var held = Set<Int>()
    var openedSessions = 0
    var putCalls = 0
    var chunkBytes = Set<String>()
    var completed = false

    // configurable verdicts (the fault injection points)
    var echoWrongChunkSize = false
    var completeBinds = true
    var integrityConfirms = true
    var alreadyBound = false
    var badUploadID = false

    func openSession(photoID: String, claimedSha256: String,
                     chunkSize: Int, totalChunks: Int,
                     totalBytes: Int) async throws
            -> (uploadID: String, receivedChunks: [Int],
                echoedChunkSize: Int, echoedTotalChunks: Int) {
        lock.lock(); defer { lock.unlock() }
        openedSessions += 1
        return ("a1b2c3d4e5f60718293a4b5c6d7e8f90",
                Array(held).sorted(),
                echoWrongChunkSize ? chunkSize + 1 : chunkSize,
                totalChunks)
    }

    func putChunk(photoID: String, uploadID: String, index: Int,
                  chunkSHA256: String, data: Data) async throws
            -> Bool {
        lock.lock(); defer { lock.unlock() }
        putCalls += 1
        held.insert(index)        // idempotent: re-sends count
        chunkBytes.insert(chunkSHA256)
        return true
    }

    func sessionStatus(photoID: String, uploadID: String)
            async throws -> (receivedChunks: [Int],
                             totalChunks: Int) {
        lock.lock(); defer { lock.unlock() }
        return (Array(held).sorted(), 3)
    }

    func sessionIntegrity(photoID: String) async throws
            -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        // the honest server phases: BEFORE any complete the photo
        // is NOT bound (the pre-check must open a session); AFTER
        // a binding complete the integrity confirms (unless the
        // integrityConfirms fault flag intervenes)
        if alreadyBound {
            return ["original": ["sha256": "claimed-digest"],
                    "bound_to_photo": true,
                    "claims": ["file_integrity_verified": true]]
        }
        guard completed, completeBinds else {
            return ["original": [:],
                    "bound_to_photo": false,
                    "claims": [:]]
        }
        return integrityConfirms
            ? ["original": ["sha256": "claimed-digest"],
               "bound_to_photo": true,
               "claims": ["file_integrity_verified": true]]
            : ["original": ["sha256": "claimed-digest"],
               "bound_to_photo": false,
               "claims": [:]]
    }

    func complete(photoID: String, uploadID: String) async throws
            -> (bound: Bool, status: String) {
        lock.lock(); defer { lock.unlock() }
        completed = true
        return completeBinds
            ? (true, "completed")
            : (false, "rejected")
    }

    func cancel(photoID: String, uploadID: String)
            async throws -> Void {
        lock.lock(); defer { lock.unlock() }
        held.removeAll()
    }
}

// MARK: - the tests

final class ChunkedUploadTests: XCTestCase {

    private let payload = Data((0..<5).map { _ in
        UInt8.random(in: 0...255) })     // 2 chunks at size 3

    private func makeClient(_ server: MemoryUploadServer,
                            chunkSize: Int = 3)
            -> ChunkedUploadClient {
        ChunkedUploadClient(
            source: ArrayChunkSource(data: payload),
            hasher: SHA256Stub(),
            transport: server,
            claimedSha256: "claimed-digest",
            chunkSize: chunkSize,
            maxInFlight: 2)
    }

    // 1. the happy path: open -> 2 chunks -> complete -> integrity
    func test_full_upload_sends_every_chunk_and_binds() async
            throws {
        let server = MemoryUploadServer()
        let client = makeClient(server)
        try await client.start(photoID: "ph-1")
        let total = await client.totalChunks
        let received = await client.receivedCount
        XCTAssertEqual(total, 2)
        XCTAssertEqual(received, 2)
        XCTAssertEqual(server.putCalls, 2)
        XCTAssertEqual(server.openedSessions, 1)
    }

    // 2. F07's honest refusal: a mismatched echo (stale/proxied
    //    open response) never starts the transfer
    func test_mismatched_session_echo_is_refused() async throws {
        let server = MemoryUploadServer()
        server.echoWrongChunkSize = true
        let client = makeClient(server)
        do {
            try await client.start(photoID: "ph-1")
            XCTFail("the echo mismatch must refuse")
        } catch let e as UploadError {
            guard case .named(let why) = e,
                  why.contains("mismatched") else {
                return XCTFail("wrong error: \(e)")
            }
        }
        XCTAssertEqual(server.putCalls, 0,
            "no byte may move after a bad echo")
    }

    // 3. F08 resume: the server's status is the truth - only the
    //    MISSING chunk is sent, the held ones never re-transfer
    func test_resume_sends_only_the_missing_chunk() async throws {
        let server = MemoryUploadServer()
        server.held = [0, 2]      // a 3-chunk session, chunk 1 lost
        let client = ChunkedUploadClient(
            source: ArrayChunkSource(data: payload),
            hasher: SHA256Stub(),
            transport: server,
            claimedSha256: "claimed-digest",
            chunkSize: 2, maxInFlight: 2)
        try await client.resume(photoID: "ph-1",
                                uploadID: "existing")
        XCTAssertEqual(server.putCalls, 1,
            "only chunk 1 was missing (0 and 2 were held)")
        let received = await client.receivedCount
        XCTAssertEqual(received, 3)
    }

    // 4. complete without bind is the typed refusal
    func test_complete_without_bind_is_refused() async throws {
        let server = MemoryUploadServer()
        server.completeBinds = false
        let client = makeClient(server)
        do {
            try await client.start(photoID: "ph-1")
            XCTFail("unbound complete must refuse")
        } catch let e as UploadError {
            guard case .named(let why) = e,
                  why.contains("complete did not bind") else {
                return XCTFail("wrong error: \(e)")
            }
        }
    }

    // 5. the post-complete integrity proof is the verdict
    func test_post_complete_integrity_failure_is_refused()
            async throws {
        let server = MemoryUploadServer()
        server.integrityConfirms = false
        let client = makeClient(server)
        do {
            try await client.start(photoID: "ph-1")
            XCTFail("an unconfirmed integrity must refuse")
        } catch let e as UploadError {
            guard case .named(let why) = e,
                  why.contains("integrity") else {
                return XCTFail("wrong error: \(e)")
            }
        }
    }

    // 6. an empty source never opens a session
    func test_empty_payload_is_refused_before_any_session()
            async throws {
        let server = MemoryUploadServer()
        let client = ChunkedUploadClient(
            source: ArrayChunkSource(data: Data()),
            hasher: SHA256Stub(),
            transport: server,
            claimedSha256: "x")
        do {
            try await client.start(photoID: "ph-1")
            XCTFail("empty upload must refuse")
        } catch let e as UploadError {
            guard case .named(let why) = e,
                  why == "empty upload" else {
                return XCTFail("wrong error: \(e)")
            }
        }
        XCTAssertEqual(server.openedSessions, 0)
    }

    // 7. already bound (the crash-then-restart path): the pre-
    //    integrity check skips the session entirely
    func test_already_bound_photo_skips_the_session() async
            throws {
        let server = MemoryUploadServer()
        server.alreadyBound = true
        let client = makeClient(server)
        try await client.start(photoID: "ph-1")
        XCTAssertEqual(server.openedSessions, 0,
            "the integrity-first probe must skip the session")
        XCTAssertEqual(server.putCalls, 0)
    }
}
