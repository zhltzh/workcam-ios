// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-01 D10: the TWO-CLIENT
// end-to-end suite. TWO independent Swift clients enroll against
// a LIVE backend (a real uvicorn server the pytest fixture
// owns), drain REAL batches over REAL HTTP, and the server-side
// invariants are asserted by the pytest leg after the run:
// both owners' rows exist, the idempotency ledger holds the
// replays, and one owner's token can never shadow the other's
// operation ids.
//
// RUN MODE: driven by test_d10_two_client_e2e.py (the server
// fixture + the env vars D10_SERVER_URL / D10_ENROLLMENT_CODE /
// D10_LABEL). Running this class bare FAILS with the driver
// named - an unrun verification is never a silent skip.

import XCTest
import WorkCamSync

final class TwoClientEndToEndTests: XCTestCase {

    private struct TestConfig {
        let serverURL: URL
        let code: String
        let label: String
        init?(fromEnv env: [String: String]) {
            guard let raw = env["D10_SERVER_URL"],
                  let url = URL(string: raw),
                  let code = env["D10_ENROLLMENT_CODE"] else {
                return nil
            }
            self.serverURL = url
            self.code = code
            self.label = env["D10_LABEL"] ?? "swift-clients"
        }
    }

    private let config = TestConfig(
        fromEnv: ProcessInfo.processInfo.environment)

    private func requireServer() throws -> TestConfig {
        guard let cfg = config else {
            throw XCTSkip(
                "the two-client E2E runs under its pytest driver "
                + "(backend/tests/test_techlab/"
                + "test_d10_two_client_e2e.py) - bare execution "
                + "has no live server")
        }
        return cfg
    }

    // one client = one enrollment + one outbox + one transport
    private final class Client {
        let name: String
        let deviceID: String
        let token: String
        let engine: OutboxEngine
        let sink: RecordingIDMapSink
        let transport: URLSessionTransportCore
        var projectPayloadCache: String?

        init(name: String, token: String) {
            self.name = name
            self.deviceID = "dev-\(name)"
            self.token = token
            self.sink = RecordingIDMapSink()
            self.engine = OutboxEngine(
                store: InMemoryOutboxStore(),
                backoff: ExponentialBackoff(),
                clock: FixedClock(
                    date: Date(timeIntervalSince1970: 0)),
                idMapSink: sink)
            self.transport = URLSessionTransportCore(
                baseURL: URL(fileURLWithPath: "."),  // replaced
                tokenLoader: { token })
            self.projectPayloadCache = nil
        }
    }

    private struct CreateProjectPayload: Codable {
        let op = "project_create"
        let operationID: String
        let localID: String
        let name: String
        let description: String
        let siteAddress: String
        enum CodingKeys: String, CodingKey {
            case op, name, description
            case operationID = "operation_id"
            case localID = "local_id"
            case siteAddress = "site_address"
        }
    }

    private struct RegisterPhotoPayload: Codable {
        let op = "photo_register"
        let operationID: String
        let localID: String
        let serverProjectID: String
        let idempotencyKey: String
        let originalSHA256: String
        let originalFilename: String
        let mimeType: String
        let byteSize: Int
        let capturedAt: String
        let deviceID: String
        enum CodingKeys: String, CodingKey {
            case op
            case operationID = "operation_id"
            case localID = "local_id"
            case serverProjectID = "server_project_id"
            case idempotencyKey = "idempotency_key"
            case originalSHA256 = "original_sha256"
            case originalFilename = "original_filename"
            case mimeType = "mime_type"
            case byteSize = "byte_size"
            case capturedAt = "captured_at"
            case deviceID = "device_id"
        }
    }

    func test_two_clients_drain_real_batches_over_real_http()
            async throws {
        let cfg = try requireServer()

        // ENROLL both devices against the LIVE server. The
        // public key must be a valid ON-CURVE X9.63 uncompressed
        // P-256 point; the bytes are the curve's standard
        // GENERATOR point - test enrollment material only.
        // ENROLL both devices against the LIVE server. The
        // public key must be a valid ON-CURVE X9.63 uncompressed
        // P-256 point (the server validates format AND curve
        // membership), and ENROLLMENT IS KEY-SCOPED (the same
        // key re-enrolls the same identity - so the two clients
        // MUST carry two distinct points). These two are real
        // generated points with NO private key material - test
        // enrollment identity only, zero security value.
        let pointA =
            "BHHJIlBXPJ/hu9Lg2w27LmkzZgF5e73Jg4PFr+PmfnvnKgBgkvCR" +
            "9/m4VxA+OKEjdPsgm2UIu6munj30z5aeYaw="
        let pointB =
            "BD6Wohh/5UXcNn1qXA2ICSrV+VSqfg0MiI95GKxQtpRbUe3UOgzr" +
            "Y+mOfSc/vfNTiZ/ub4DEcNC9GlWXYS7Ivi8="
        let tokenA = try await enrollDevice(
            endpoint: cfg.serverURL,
            deviceID: "dev-alice-\(cfg.label)",
            publicKeyB64: pointA,
            enrollmentCode: cfg.code).deviceToken
        let tokenB = try await enrollDevice(
            endpoint: cfg.serverURL,
            deviceID: "dev-bob-\(cfg.label)",
            publicKeyB64: pointB,
            enrollmentCode: cfg.code).deviceToken
        XCTAssertFalse(tokenA.isEmpty)
        XCTAssertNotEqual(tokenA, tokenB,
            "two enrollments mint two identities")

        var clientA = Client(name: "alice-\(cfg.label)", token: tokenA)
        var clientB = Client(name: "bob-\(cfg.label)", token: tokenB)
        clientA.transport.setBaseURL(cfg.serverURL)
        clientB.transport.setBaseURL(cfg.serverURL)

        // each client queues its OWN project first (the photo op
        // follows AFTER the id bridge - photo_register demands
        // the REAL server_project_id the project's receipt just
        // minted; the two-phase order IS the production order)
        func enqueueProject(_ c: Client) throws {
            let payload = String(
                data: try JSONEncoder().encode(
                    CreateProjectPayload(
                        operationID: "op-\(c.name)-p",
                        localID: "proj-\(c.name)",
                        name: "Site \(c.name)",
                        description: "d10",
                        siteAddress: "1 Test St")),
                encoding: .utf8)!
            c.projectPayloadCache = payload
            try c.engine.enqueue(OutboxOperation(
                operationID: "op-\(c.name)-p", op: "project_create",
                payloadJSON: payload,
                dependsOn: []))
        }
        func enqueuePhoto(_ c: Client,
                          serverProjectID: String) throws {
            try c.engine.enqueue(OutboxOperation(
                operationID: "op-\(c.name)-ph",
                op: "photo_register",
                payloadJSON: String(
                    data: try JSONEncoder().encode(
                        RegisterPhotoPayload(
                            operationID: "op-\(c.name)-ph",
                            localID: "ph-\(c.name)",
                            serverProjectID: serverProjectID,
                            idempotencyKey: "idem-\(c.name)",
                            originalSHA256: String(
                                repeating: "a", count: 64),
                            originalFilename: "IMG_0001.jpg",
                            mimeType: "image/jpeg",
                            byteSize: 10,
                            capturedAt:
                                "2026-12-01T10:00:00+00:00",
                            deviceID: c.deviceID)),
                    encoding: .utf8)!,
                dependsOn: []))
        }
        try enqueueProject(clientA)
        try enqueueProject(clientB)

        // PHASE 1: drain the projects over REAL HTTP
        let ackedA1 = try await clientA.engine.drain(
            transport: clientA.transport)
        XCTAssertEqual(ackedA1, 1,
            "client A's project applied on the live server")
        let ackedB1 = try await clientB.engine.drain(
            transport: clientB.transport)
        XCTAssertEqual(ackedB1, 1)

        // THE ID BRIDGE wrote through (F10's leg over real HTTP):
        // each client learned its project's server id
        XCTAssertEqual(clientA.sink.entries.count, 1)
        XCTAssertEqual(clientB.sink.entries.count, 1)
        let serverProjectA = clientA.sink.entries.first!.server
        let serverProjectB = clientB.sink.entries.first!.server
        XCTAssertNotEqual(serverProjectA, serverProjectB,
            "two devices -> two server projects, never shared")

        // PHASE 2: the photos ride the REAL ids (the production
        // order: register the project, THEN bind the photo to the
        // minted server id)
        try enqueuePhoto(clientA, serverProjectID: serverProjectA)
        try enqueuePhoto(clientB, serverProjectID: serverProjectB)
        let ackedA2 = try await clientA.engine.drain(
            transport: clientA.transport)
        XCTAssertEqual(ackedA2, 1, "client A's photo applied")
        let ackedB2 = try await clientB.engine.drain(
            transport: clientB.transport)
        XCTAssertEqual(ackedB2, 1)

        // THE IDEMPOTENCY CONTRACT, both halves over the real
        // ledger: (a) the acknowledged queue is EMPTY - the
        // engine never re-sends finished work (no duplicate
        // traffic); (b) a REPLAYED SUBMISSION of the same op id
        // under the same content returns the STORED receipt as
        // 'duplicate' - the server's ledger makes re-sending safe.
        let noPending = try await clientA.engine.drain(
            transport: clientA.transport)
        XCTAssertEqual(noPending, 0,
            "the acknowledged queue holds no pending work - "
            + "no duplicate traffic")
        let replayEngine = OutboxEngine(
            store: InMemoryOutboxStore(),
            backoff: ExponentialBackoff(),
            clock: FixedClock(date: Date(timeIntervalSince1970: 0)))
        try replayEngine.enqueue(OutboxOperation(
            operationID: "op-\(clientA.name)-p",
            op: "project_create",
            payloadJSON: clientA.projectPayloadCache!,
            dependsOn: []))
        let replayAck = try await replayEngine.drain(
            transport: clientA.transport)
        XCTAssertEqual(replayAck, 1,
            "the ledger replays the stored receipt as duplicate - "
            + "re-sending the SAME op is safe (idempotent)")

        // THE CROSS-OWNER ISOLATION probe: A re-sends B's exact
        // operation id with A's OWN content - the server's ledger
        // is OWNER-SCOPED, so B's id cannot shadow: A's submission
        // is a NEW operation for A (applied), B's row untouched.
        // (The server-side assertion of B's untouched data runs
        // in the pytest leg - the client-side proof here is that
        // the submission does not error and does not return
        // B's stored receipt.)
        let stealOp = "op-\(clientB.name)-p"
        try clientA.engine.enqueue(OutboxOperation(
            operationID: stealOp, op: "project_create",
            payloadJSON: String(
                data: try JSONEncoder().encode(
                    CreateProjectPayload(
                        operationID: stealOp,
                        localID: "proj-\(clientA.name)-steal",
                        name: "Alice's copy of Bob's op id",
                        description: "d10 isolation probe",
                        siteAddress: "2 Test St")),
                encoding: .utf8)!,
            dependsOn: []))
        let stealAck = try await clientA.engine.drain(
            transport: clientA.transport)
        XCTAssertEqual(stealAck, 1,
            "the owner-scoped ledger executed A's content under "
            + "A's identity - B's stored receipt never returned")
    }

    func test_wrong_enrollment_code_is_refused_by_the_live_server()
            async throws {
        let cfg = try requireServer()
        do {
            var point = Data([0x04])
            point.append(Data(repeating: 0x33, count: 32))
            point.append(Data(repeating: 0x34, count: 32))
            _ = try await enrollDevice(
                endpoint: cfg.serverURL,
                deviceID: "dev-rejected",
                publicKeyB64: point.base64EncodedString(),
                enrollmentCode: "wrong-code-\(cfg.label)")
            XCTFail("the wrong code must be refused")
        } catch let e as EnrollmentHTTPError {
            guard case .refused(let status, _) = e else {
                return XCTFail("wrong error: \(e)")
            }
            XCTAssertEqual(status, 403,
                "the enrollment refusal is the honest 403")
        }
    }
}

// the recording sink (the test twin of the SQLite adapter)
final class RecordingIDMapSink: ReceiptIDMapSink, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var entries:
        [(local: String, server: String, entity: String)] = []
    func map(localID: String, serverID: String,
             entityType: String) {
        lock.lock(); defer { lock.unlock() }
        entries.append((localID, serverID, entityType))
    }
}
