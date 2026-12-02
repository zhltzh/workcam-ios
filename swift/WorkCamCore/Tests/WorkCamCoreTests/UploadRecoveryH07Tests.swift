// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 H07 tests: the
// session-expiry policy + the expired resume's propagation.

import XCTest
import WorkCamSync

final class UploadRecoveryH07Tests: XCTestCase {

    // every pinned signature decides EXPIRED (the accessor keeps
    // a private-copy typo from silently narrowing the policy)
    func test_H07_every_expired_signature_decides_expired() {
        for sig in UploadRecovery.expiredSignatures {
            XCTAssertTrue(UploadRecovery.sessionExpired(sig),
                "signature '\(sig)' must read as expired")
            // case-insensitive: the wire's casing varies
            XCTAssertTrue(UploadRecovery.sessionExpired(
                sig.uppercased()))
        }
    }

    // the realistic wrapped shapes (the transport's "HTTP n"
    // prefix + the backend's own message families)
    func test_H07_realistic_error_shapes() {
        XCTAssertTrue(UploadRecovery.sessionExpired(
            "HTTP 404: {\"detail\":\"session not found\"}"))
        XCTAssertTrue(UploadRecovery.sessionExpired(
            "HTTP 410: session expired"))
        XCTAssertTrue(UploadRecovery.sessionExpired(
            "status: no such session on this device"))
        XCTAssertFalse(UploadRecovery.sessionExpired(
            "HTTP 503: maintenance"),
            "a 5xx is NOT an expiry - the session may be alive")
        XCTAssertFalse(UploadRecovery.sessionExpired(
            "network timeout"),
            "a network failure is NOT an expiry")
        XCTAssertFalse(UploadRecovery.sessionExpired(
            "disk full while reading chunk"),
            "a local IO failure is NOT an expiry")
    }

    // the echo mismatch keeps its distinct, NON-expiry semantics
    // (clear and refuse - never an automatic restart)
    func test_H07_echo_mismatch_is_not_an_expiry() {
        let msg = "session open response echoes a different "
            + "chunk size"
        XCTAssertTrue(UploadRecovery.echoMismatch(msg))
        XCTAssertFalse(UploadRecovery.sessionExpired(msg),
            "the mismatch is a middlebox signature, not an "
            + "expiry - the policies must stay distinct")
    }

    // the ChunkedUploadClient's resume PROPAGATES the transport's
    // typed expiry (the caller's policy consumes exactly this)
    func test_H07_resume_propagates_the_expired_session_error()
            async throws {
        final class ExpiredSessionTransport: UploadTransport,
                @unchecked Sendable {
            func openSession(photoID: String,
                             claimedSha256: String,
                             chunkSize: Int, totalChunks: Int,
                             totalBytes: Int) async throws
                    -> (uploadID: String, receivedChunks: [Int],
                        echoedChunkSize: Int,
                        echoedTotalChunks: Int) {
                ("deadbeef", [], chunkSize, totalChunks)
            }
            func putChunk(photoID: String, uploadID: String,
                          index: Int, chunkSHA256: String,
                          data: Data) async throws -> Bool { true }
            func sessionStatus(photoID: String, uploadID: String)
                    async throws -> (receivedChunks: [Int],
                                     totalChunks: Int) {
                throw UploadError.named(
                    "HTTP 404: upload session not found")
            }
            func sessionIntegrity(photoID: String) async throws
                    -> [String: Any] { [:] }
            func complete(photoID: String, uploadID: String)
                    async throws -> (bound: Bool, status: String) {
                (false, "never reached")
            }
            func cancel(photoID: String, uploadID: String)
                    async throws -> Void {}
        }
        let client = ChunkedUploadClient(
            source: ArrayChunkSource(data: Data("x".utf8)),
            hasher: SHA256Stub(),
            transport: ExpiredSessionTransport(),
            claimedSha256: "dead")
        do {
            try await client.resume(photoID: "ph-1",
                                    uploadID: "expired-id")
            XCTFail("the expired session must surface")
        } catch let e as UploadError {
            guard case .named(let why) = e else {
                return XCTFail("wrong error: \(e)")
            }
            XCTAssertTrue(
                UploadRecovery.sessionExpired(why),
                "the propagated error reads as EXPIRED to the "
                + "policy: \(why)")
        }
    }
}
