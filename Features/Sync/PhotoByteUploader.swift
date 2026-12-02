// WORKCAM PRODUCT SOURCE - F07/F08: the photo BYTES upload - the
// URLSession transport over the real chunk endpoints + the file
// chunk source + the resume bookkeeping. Windows-owned product file.
//
// THE F07 GAP THIS CLOSES: the outbox registers photo METADATA
// (photo_register) but the BYTES never left the device - the sync
// engine had no byte path at all. The package client
// (ChunkedUploadClient, TM69) now gets its real transport:
//
//   POST /photos/{id}/original-session        (open/resume)
//   PUT  /photos/{id}/original-session/{uid}/chunk/{i}  (X-Chunk-SHA256)
//   GET  /photos/{id}/original-session/{uid}  (status - what's held)
//   GET  /photos/{id}/original/integrity      (pre/post proof)
//   POST .../complete                          (re-assemble + bind)
//   DELETE ...                                  (cancel)
//
// F08 (resume): the upload id persists per photo (UserDefaults,
// small + honest) so an interrupted upload CONTINUES from what the
// server already holds after a crash or an app restart - the
// status endpoint is the source of truth, never a local guess.
//
// XCODE_PENDING: URLSession + CryptoKit execute on device; the
// contract, the endpoint shapes and the chunk discipline are the
// tested package surface (the 9-suite fault matrix).

import Foundation
import CryptoKit
import WorkCamModels
import WorkCamSync

// MARK: - the streaming file source (never whole-file in memory)

/// Reads the ORIGINAL bytes chunk-by-chunk from the digest store
/// (Documents/Originals/<p2>/<digest>.jpg) - the L05 memory budget
/// holds: one chunk (1 MiB) in flight, never the whole photo.
final class FileChunkSource: ChunkSource, @unchecked Sendable {
    private let url: URL
    private let cachedTotalBytes: Int
    private let lock = NSLock()
    private var handle: FileHandle?

    init?(digest: String) {
        let fm = FileManager.default
        guard let docs = try? fm.url(
                for: .documentDirectory, in: .userDomainMask,
                appropriateFor: nil, create: false) else {
            return nil
        }
        let fileURL = docs
            .appendingPathComponent("Originals")
            .appendingPathComponent(String(digest.prefix(2)))
            .appendingPathComponent("\(digest).jpg")
        guard fm.fileExists(atPath: fileURL.path) else {
            return nil              // the bytes are gone locally -
                                 // the honest nil, never a fake chunk
        }
        self.url = fileURL
        self.cachedTotalBytes =
            (try? fm.attributesOfItem(
                atPath: fileURL.path)[.size] as? Int) ?? 0
    }

    var totalBytes: Int { cachedTotalBytes }

    func chunk(at index: Int, size: Int) -> Data? {
        lock.lock(); defer { lock.unlock() }
        guard index >= 0, size > 0,
              index * size < cachedTotalBytes else { return nil }
        do {
            if handle == nil {
                handle = try FileHandle(forReadingFrom: url)
            }
            try handle?.seek(
                toOffset: UInt64(index) * UInt64(size))
            return try handle?.read(upToCount: size)
        } catch {
            return nil
        }
    }

    deinit { try? handle?.close() }
}

// MARK: - the hasher (CryptoKit; the digest is the photo identity)

struct SHA256ChunkHasher: ChunkHasher {
    func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map {
            String(format: "%02x", $0)
        }.joined()
    }
}

// MARK: - the URLSession transport (the real endpoints)

final class URLSessionUploadTransport: UploadTransport, @unchecked Sendable {
    private let baseURL: URL
    private let session: URLSession
    private let tokenLoader: @Sendable () -> String?

    init(baseURL: URL,
         session: URLSession? = nil,
         tokenLoader: @escaping @Sendable () -> String?) {
        self.baseURL = baseURL
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 60
            config.timeoutIntervalForResource = 600
            self.session = URLSession(configuration: config)
        }
        self.tokenLoader = tokenLoader
    }

    private func request(_ path: String, method: String,
                         body: Data? = nil,
                         contentType: String? = nil,
                         chunkSHA: String? = nil)
            async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: baseURL
            .appendingPathComponent(path))
        request.httpMethod = method
        if let token = tokenLoader() {
            request.setValue(token,
                             forHTTPHeaderField: "X-Device-Token")
        }
        if let contentType {
            request.setValue(contentType,
                             forHTTPHeaderField: "Content-Type")
        }
        if let chunkSHA {
            request.setValue(chunkSHA,
                             forHTTPHeaderField: "X-Chunk-SHA256")
        }
        request.httpBody = body
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UploadError.named("no HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UploadError.named(
                "HTTP \(http.statusCode): "
                + String(data: data.prefix(200), encoding: .utf8)
                    ?? "<no body>")
        }
        return (data, http)
    }

    func openSession(photoID: String, claimedSha256: String,
                     chunkSize: Int, totalChunks: Int,
                     totalBytes: Int) async throws
            -> (uploadID: String, receivedChunks: [Int],
                echoedChunkSize: Int, echoedTotalChunks: Int) {
        struct OpenBody: Encodable {
            let claimedSha256: String
            let chunkSize: Int
            let totalChunks: Int
            let totalBytes: Int
            enum CodingKeys: String, CodingKey {
                case claimedSha256 = "claimed_sha256"
                case chunkSize = "chunk_size"
                case totalChunks = "total_chunks"
                case totalBytes = "total_bytes"
            }
        }
        let body = try JSONEncoder().encode(OpenBody(
            claimedSha256: claimedSha256, chunkSize: chunkSize,
            totalChunks: totalChunks, totalBytes: totalBytes))
        let (data, _) = try await request(
            "api/v1/photos/\(photoID)/original-session",
            method: "POST", body: body,
            contentType: "application/json")
        struct OpenReply: Decodable {
            let uploadID: String
            let receivedChunks: [Int]
            let chunkSize: Int
            let totalChunks: Int
            enum CodingKeys: String, CodingKey {
                case uploadID = "upload_id"
                case receivedChunks = "received_chunks"
                case chunkSize = "chunk_size"
                case totalChunks = "total_chunks"
            }
        }
        guard let reply = try? JSONDecoder().decode(
                OpenReply.self, from: data) else {
            throw UploadError.named("open session: bad reply body")
        }
        return (reply.uploadID, reply.receivedChunks,
                reply.chunkSize, reply.totalChunks)
    }

    func putChunk(photoID: String, uploadID: String, index: Int,
                  chunkSHA256: String, data: Data) async throws
            -> Bool {
        let (_, http) = try await request(
            "api/v1/photos/\(photoID)/original-session"
            + "/\(uploadID)/chunk/\(index)",
            method: "PUT", body: data,
            contentType: "application/octet-stream",
            chunkSHA: chunkSHA256)
        return http.statusCode == 200
    }

    func sessionStatus(photoID: String, uploadID: String)
            async throws -> (receivedChunks: [Int],
                             totalChunks: Int) {
        let (data, _) = try await request(
            "api/v1/photos/\(photoID)/original-session/\(uploadID)",
            method: "GET")
        struct StatusReply: Decodable {
            let receivedChunks: [Int]
            let totalChunks: Int
            enum CodingKeys: String, CodingKey {
                case receivedChunks = "received_chunks"
                case totalChunks = "total_chunks"
            }
        }
        guard let reply = try? JSONDecoder().decode(
                StatusReply.self, from: data) else {
            throw UploadError.named("status: bad reply body")
        }
        return (reply.receivedChunks, reply.totalChunks)
    }

    func sessionIntegrity(photoID: String) async throws
            -> [String: Any] {
        let (data, _) = try await request(
            "api/v1/photos/\(photoID)/original/integrity",
            method: "GET")
        guard let obj = try? JSONSerialization.jsonObject(
                with: data) as? [String: Any] else {
            throw UploadError.named("integrity: bad reply body")
        }
        return obj
    }

    func complete(photoID: String, uploadID: String) async throws
            -> (bound: Bool, status: String) {
        let (data, _) = try await request(
            "api/v1/photos/\(photoID)/original-session"
            + "/\(uploadID)/complete",
            method: "POST")
        struct CompleteReply: Decodable {
            let bound: Bool
            let status: String
        }
        guard let reply = try? JSONDecoder().decode(
                CompleteReply.self, from: data) else {
            throw UploadError.named("complete: bad reply body")
        }
        return (reply.bound, reply.status)
    }

    func cancel(photoID: String, uploadID: String)
            async throws -> Void {
        _ = try await request(
            "api/v1/photos/\(photoID)/original-session/\(uploadID)",
            method: "DELETE")
    }
}

// MARK: - F08: the resume bookkeeping (per-photo upload ids)

enum UploadSessionBookkeeping {
    private static let prefix = "workcam.upload."

    static func savedUploadID(for photoID: String) -> String? {
        UserDefaults.standard.string(forKey: prefix + photoID)
    }

    static func save(uploadID: String, for photoID: String) {
        UserDefaults.standard.set(uploadID,
                                  forKey: prefix + photoID)
    }

    static func clear(photoID: String) {
        UserDefaults.standard.removeObject(
            forKey: prefix + photoID)
    }
}

// MARK: - the uploader (the product's byte path)

enum PhotoByteUploader {

    struct Outcome: Equatable {
        let photoID: String
        let uploaded: Bool
        let detail: String
    }

    /// Upload ONE photo's original bytes. The claimed digest is the
    /// photo's OWN SHA-256 (the identity the register op already
    /// told the server). A saved upload id means RESUME (F08) - the
    /// server's status endpoint is the truth about what's held.
    static func upload(photo: PhotoRecord,
                       endpoint: URL) async -> Outcome {
        guard let digest = photo.originalSHA256, !digest.isEmpty
        else {
            return Outcome(photoID: photo.photoID, uploaded: false,
                           detail: "no digest on the record - the "
                               + "bytes were never hashed locally")
        }
        guard let source = FileChunkSource(digest: digest) else {
            return Outcome(photoID: photo.photoID, uploaded: false,
                           detail: "original bytes not found on "
                               + "this device")
        }
        let transport = URLSessionUploadTransport(
            baseURL: endpoint,
            tokenLoader: { KeychainTokenStore.load() })
        let client = ChunkedUploadClient(
            source: source,
            hasher: SHA256ChunkHasher(),
            transport: transport,
            claimedSha256: digest)
        do {
            if let prior = UploadSessionBookkeeping
                    .savedUploadID(for: photo.photoID) {
                // F08: resume from what the server already holds -
                // a restart/crash never re-sends the whole file
                do {
                    try await client.resume(photoID: photo.photoID,
                                            uploadID: prior)
                } catch let resumeError as UploadError {
                    guard case .named(let why) = resumeError else {
                        throw resumeError
                    }
                    // H07 (defect #47): an EXPIRED session (the
                    // server GC'd it - the 404/410/not-found
                    // family) is not a failure to carry: the stale
                    // id clears and a FRESH session starts on THIS
                    // attempt (the old code left the corpse in the
                    // bookkeeping forever - every retry hit the
                    // dead id again). The echo mismatch keeps the
                    // clear-and-refuse semantics (a hostile proxy
                    // is not an expiry - restarting against it
                    // blindly would be wrong).
                    if UploadRecovery.sessionExpired(why) {
                        UploadSessionBookkeeping.clear(
                            photoID: photo.photoID)
                        try await client.start(
                            photoID: photo.photoID)
                        if let id = client.uploadID {
                            UploadSessionBookkeeping.save(
                                uploadID: id,
                                for: photo.photoID)
                        }
                    } else if UploadRecovery.echoMismatch(why) {
                        UploadSessionBookkeeping.clear(
                            photoID: photo.photoID)
                        throw resumeError
                    } else {
                        throw resumeError
                    }
                }
            } else {
                try await client.start(photoID: photo.photoID)
                if let id = client.uploadID {
                    UploadSessionBookkeeping.save(
                        uploadID: id, for: photo.photoID)
                }
            }
            UploadSessionBookkeeping.clear(photoID: photo.photoID)
            return Outcome(photoID: photo.photoID, uploaded: true,
                           detail: "server confirmed the digest "
                               + "- the bytes are bound")
        } catch let e as UploadError {
            if case .named(let why) = e,
               UploadRecovery.echoMismatch(why) {
                // a stale/mismatched session is unsafe to keep
                UploadSessionBookkeeping.clear(
                    photoID: photo.photoID)
            }
            return Outcome(photoID: photo.photoID,
                           uploaded: false, detail: why)
        } catch {
            return Outcome(photoID: photo.photoID, uploaded: false,
                           detail: String(describing: error))
        }
    }
}
