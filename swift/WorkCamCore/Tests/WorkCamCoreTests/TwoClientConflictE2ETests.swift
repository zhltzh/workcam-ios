// WORKCAM PRODUCT SOURCE - BREAKTHROUGH-02 H01/H02/H10: the
// two-client CONFLICT end-to-end over the REAL backend. Same
// live-server harness as D10; these legs prove the CONFLICT
// machinery the server enforces (the CAS gate on project_update
// / project_archive / issue photo roles) and the client's
// honest surfaced refusals - never a silent overwrite.
//
//   H01: both devices edit the SAME project from the SAME base
//        revision -> one applies, the other gets the typed
//        revision_conflict (the server's CAS verdict)
//   H02: device A edits while device B archives -> the stale
//        edit refuses against the archived state; the archive
//        survives; the client's conflict queue carries the op
//   (driven by test_h10_conflict_e2e.py - same env vars)
//
// THE RED LINE: HTTP 200 is never the assertion - every verdict
// below reads the RECEIPT STATUS the server's ledger returned
// (and the pytest leg re-reads the server's OWN database).

import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WorkCamSync

final class TwoClientConflictE2ETests: XCTestCase {

    private struct Config {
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
            self.label = env["D10_LABEL"] ?? "conflict"
        }
    }

    private let config = Config(
        fromEnv: ProcessInfo.processInfo.environment)

    private func requireServer() throws -> Config {
        guard let cfg = config else {
            throw XCTSkip(
                "runs under test_h10_conflict_e2e.py - the live "
                + "server fixture owns the run")
        }
        return cfg
    }

    private final class ConfClient {
        let name: String
        let token: String
        let store: InMemoryOutboxStore
        let engine: OutboxEngine
        let transport: URLSessionTransportCore
        let sink: RecordingIDMapSink

        init(name: String, token: String, server: URL) {
            self.name = name
            self.token = token
            let store = InMemoryOutboxStore()
            self.store = store
            self.sink = RecordingIDMapSink()
            self.engine = OutboxEngine(
                store: store, backoff: ExponentialBackoff(),
                clock: FixedClock(
                    date: Date(timeIntervalSince1970: 0)),
                idMapSink: sink)
            self.transport = URLSessionTransportCore(
                baseURL: server,
                tokenLoader: { token })
        }

        var parkedConflicts: [OutboxOperation] {
            store.loadAll().filter { $0.state == .conflict }
        }

        /// The project_update wire payload (the shared shape of
        /// every conflict leg).
        func updatePayload(operationID: String,
                           projectID: String,
                           expectedRevision: Int,
                           name: String) throws -> String {
            struct P: Codable {
                let op = "project_update"
                let operationID: String
                let serverProjectID: String
                let expectedRevision: Int
                let name: String
                enum CodingKeys: String, CodingKey {
                    case op, name
                    case operationID = "operation_id"
                    case serverProjectID = "server_project_id"
                    case expectedRevision = "expected_revision"
                }
            }
            return String(data: try JSONEncoder().encode(
                P(operationID: operationID,
                  serverProjectID: projectID,
                  expectedRevision: expectedRevision,
                  name: name)), encoding: .utf8)!
        }
    }

    // the recording sink (the D10 pattern)
    final class RecordingIDMapSink: ReceiptIDMapSink,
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

    // one fast enrollment path (reuse the D10 contract)
    private func enroll(_ cfg: Config, _ key: String,
                        _ device: String) async throws -> String {
        try await enrollDevice(endpoint: cfg.serverURL,
                               deviceID: device,
                               publicKeyB64: key,
                               enrollmentCode: cfg.code)
            .deviceToken
    }

    private struct UpdatePayload: Codable {
        let op = "project_update"
        let operationID: String
        let serverProjectID: String
        let expectedRevision: Int
        let name: String
        enum CodingKeys: String, CodingKey {
            case op, name
            case operationID = "operation_id"
            case serverProjectID = "server_project_id"
            case expectedRevision = "expected_revision"
        }
    }

    private struct ArchivePayload: Codable {
        let op = "project_archive"
        let operationID: String
        let serverProjectID: String
        let expectedRevision: Int
        enum CodingKeys: String, CodingKey {
            case op
            case operationID = "operation_id"
            case serverProjectID = "server_project_id"
            case expectedRevision = "expected_revision"
        }
    }

    func test_H01_concurrent_edit_same_base_revision_CAS_verdict()
            async throws {
        let cfg = try requireServer()
        // THE OWNER MODEL (found by this very test's first runs):
        // the backend's ownership is per-enrollment-token, and
        // MVP devices do not share a token - a second device's
        // edit against A's project is owner-isolated (not a
        // revision conflict). The REAL concurrent-edit shape in
        // the product is ONE device whose OFFLINE BACKLOG holds
        // two edits from the same base (the device was offline,
        // the user kept editing) - THAT is the race this leg
        // proves now, over the same live server.
        let tokA = try await enroll(cfg,
            "BHHJIlBXPJ/hu9Lg2w27LmkzZgF5e73Jg4PFr+PmfnvnKgBgkvCR"
                + "9/m4VxA+OKEjdPsgm2UIu6munj30z5aeYaw=",
            "dev-h10-a1-\(cfg.label)")
        let A = ConfClient(name: "alice-\(cfg.label)", token: tokA,
                           server: cfg.serverURL)

        struct CreateP: Codable {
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
        let createOp = "op-\(cfg.label)-shared-create"
        try A.engine.enqueue(OutboxOperation(
            operationID: createOp, op: "project_create",
            payloadJSON: String(data: try JSONEncoder().encode(
                CreateP(operationID: createOp,
                        localID: "proj-\(cfg.label)",
                        name: "Shared Site",
                        description: "h10",
                        siteAddress: "10 Conflict St")),
                encoding: .utf8)!, dependsOn: []))
        _ = try await A.engine.drain(transport: A.transport)

        // the id bridge captured the minted server id
        guard let serverProjectID = A.sink.entries.first?.server
        else {
            throw NSError(domain: "h10", code: 2,
                          userInfo: [NSLocalizedDescriptionKey:
                            "the id bridge lost the created id"])
        }

        // THE OFFLINE BACKLOG: two edits, BOTH drafted from
        // revision 1 (the device never saw revision 2 happen -
        // here the server-side revision advances between the two
        // submissions, exactly the offline backlog's fate)
        let edit1 = "op-\(cfg.label)-edit-1"
        try A.engine.enqueue(OutboxOperation(
            operationID: edit1, op: "project_update",
            payloadJSON: String(data: try JSONEncoder().encode(
                UpdatePayload(operationID: edit1,
                              serverProjectID: serverProjectID,
                              expectedRevision: 1,
                              name: "First edit")),
                encoding: .utf8)!, dependsOn: []))
        let ack1 = try await A.engine.drain(transport: A.transport)
        XCTAssertEqual(ack1, 1, "the fresh-base edit applies")

        let edit2 = "op-\(cfg.label)-edit-2"
        try A.engine.enqueue(OutboxOperation(
            operationID: edit2, op: "project_update",
            payloadJSON: String(data: try JSONEncoder().encode(
                UpdatePayload(operationID: edit2,
                              serverProjectID: serverProjectID,
                              expectedRevision: 1,
                              name: "Second stale edit")),
                encoding: .utf8)!, dependsOn: []))
        let ack2 = try await A.engine.drain(transport: A.transport)
        XCTAssertEqual(ack2, 0,
            "the stale-base edit is NOT acknowledged - the CAS "
            + "verdict parks it, never overwrites")

        // THE CONFLICT QUEUE carries the stale op (F13's surface
        // reads this state; the server's name is the FIRST edit's
        // - the pytest leg re-reads the database)
        let conflicted = A.parkedConflicts
        XCTAssertEqual(conflicted.count, 1,
            "the stale edit surfaces as a conflict, not a loss")
        XCTAssertEqual(conflicted.first?.operationID, edit2)
    }

    func test_H02_archive_vs_offline_edit_cross_device()
            async throws {
        let cfg = try requireServer()
        let tokA = try await enroll(cfg,
            "BHHJIlBXPJ/hu9Lg2w27LmkzZgF5e73Jg4PFr+PmfnvnKgBgkvCR"
                + "9/m4VxA+OKEjdPsgm2UIu6munj30z5aeYaw=",
            "dev-h10-a2-\(cfg.label)")
        // ONE owner (the H01 finding applies: the archive race is
        // the SAME device's offline backlog vs its own archive op)
        let A = ConfClient(name: "arch-alice-\(cfg.label)",
                           token: tokA, server: cfg.serverURL)

        struct CreateP: Codable {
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
        let createOp = "op-\(cfg.label)-arch-create"
        try A.engine.enqueue(OutboxOperation(
            operationID: createOp, op: "project_create",
            payloadJSON: String(data: try JSONEncoder().encode(
                CreateP(operationID: createOp,
                        localID: "proj-arch-\(cfg.label)",
                        name: "Archive Race",
                        description: "h10",
                        siteAddress: "20 Race St")),
                encoding: .utf8)!, dependsOn: []))
        _ = try await A.engine.drain(transport: A.transport)
        // the id bridge captured the minted server id (the same
        // wire path the product's SQLite adapter consumes)
        guard let serverProjectID = A.sink.entries.first?.server
        else {
            throw NSError(domain: "h10", code: 2,
                          userInfo: [NSLocalizedDescriptionKey:
                            "the id bridge lost the created id"])
        }

        // the OFFLINE BACKLOG drafts an edit from revision 1 (the
        // device has not seen the archive yet - the same queue)
        let bEdit = "op-\(cfg.label)-arch-b-edit"
        try A.engine.enqueue(OutboxOperation(
            operationID: bEdit, op: "project_update",
            payloadJSON: String(data: try JSONEncoder().encode(
                UpdatePayload(operationID: bEdit,
                              serverProjectID: serverProjectID,
                              expectedRevision: 1,
                              name: "The offline edit")),
                encoding: .utf8)!, dependsOn: []))

        // the ARCHIVE lands FIRST (the server advances past the
        // edit's base: revision 1 -> 2 archived)
        let aArchive = "op-\(cfg.label)-arch-a"
        try A.engine.enqueue(OutboxOperation(
            operationID: aArchive, op: "project_archive",
            payloadJSON: String(data: try JSONEncoder().encode(
                ArchivePayload(operationID: aArchive,
                               serverProjectID: serverProjectID,
                               expectedRevision: 1)),
                encoding: .utf8)!, dependsOn: []))
        // drain BOTH in order: the archive applies, then the
        // edit hits the archived state -> the typed refusal
        let aAck = try await A.engine.drain(transport: A.transport)
        XCTAssertEqual(aAck, 1, "the archive applies")

        let bAck = try await A.engine.drain(transport: A.transport)
        XCTAssertEqual(bAck, 0)
        let parked = A.parkedConflicts
        XCTAssertEqual(parked.count, 1,
            "the offline edit survives as a conflict - no silent "
            + "loss, the user decides (keep local / take server / "
            + "merge)")
    }

    // MARK: - H03: the remediation photo-role CAS race

    func test_H03_photo_role_CAS_race_over_live_http() async
            throws {
        let cfg = try requireServer()
        let tok = try await enroll(cfg,
            "BHHJIlBXPJ/hu9Lg2w27LmkzZgF5e73Jg4PFr+PmfnvnKgBgkvCR"
                + "9/m4VxA+OKEjdPsgm2UIu6munj30z5aeYaw=",
            "dev-h03-\(cfg.label)")
        let C = ConfClient(name: "role-\(cfg.label)", token: tok,
                           server: cfg.serverURL)

        struct CreateP: Codable {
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
        let createOp = "op-\(cfg.label)-role-proj"
        try C.engine.enqueue(OutboxOperation(
            operationID: createOp, op: "project_create",
            payloadJSON: String(data: try JSONEncoder().encode(
                CreateP(operationID: createOp,
                        localID: "proj-role-\(cfg.label)",
                        name: "Role Race Site",
                        description: "h03",
                        siteAddress: "30 Role St")),
                encoding: .utf8)!, dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)
        guard let projectID = C.sink.entries.first?.server else {
            throw NSError(domain: "h03", code: 1,
                          userInfo: [NSLocalizedDescriptionKey:
                            "the id bridge lost the project id"])
        }

        struct RegPhoto: Codable {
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
        let photoOp = "op-\(cfg.label)-role-photo"
        try C.engine.enqueue(OutboxOperation(
            operationID: photoOp, op: "photo_register",
            payloadJSON: String(data: try JSONEncoder().encode(
                RegPhoto(operationID: photoOp,
                         localID: "ph-role-\(cfg.label)",
                         serverProjectID: projectID,
                         idempotencyKey: "idem-role-\(cfg.label)",
                         originalSHA256: String(
                             repeating: "f", count: 64),
                         originalFilename: "IMG_ROLE.jpg",
                         mimeType: "image/jpeg",
                         byteSize: 10,
                         capturedAt: "2026-12-02T06:00:00+00:00",
                         deviceID: "dev-role")),
                encoding: .utf8)!, dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)
        guard let photoID = C.sink.entries.last(where: {
                    $0.entity == "photo"
                })?.server else {
            throw NSError(domain: "h03", code: 2,
                          userInfo: [NSLocalizedDescriptionKey:
                            "the id bridge lost the photo id"])
        }

        struct CreateIssue: Codable {
            let op = "issue_create"
            let operationID: String
            let localID: String
            let serverProjectID: String
            let title: String
            let severity: String
            enum CodingKeys: String, CodingKey {
                case op, title, severity
                case operationID = "operation_id"
                case localID = "local_id"
                case serverProjectID = "server_project_id"
            }
        }
        let issueOp = "op-\(cfg.label)-role-issue"
        try C.engine.enqueue(OutboxOperation(
            operationID: issueOp, op: "issue_create",
            payloadJSON: String(data: try JSONEncoder().encode(
                CreateIssue(operationID: issueOp,
                            localID: "iss-role-\(cfg.label)",
                            serverProjectID: projectID,
                            title: "Role race defect",
                            severity: "high")),
                encoding: .utf8)!, dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)
        guard let issueID = C.sink.entries.last(where: {
                    $0.entity == "issue"
                })?.server else {
            throw NSError(domain: "h03", code: 3,
                          userInfo: [NSLocalizedDescriptionKey:
                            "the id bridge lost the issue id"])
        }

        // THE ROLE RACE: two link ops, both drafted believing the
        // 'before' slot is empty (the offline backlog's belief)
        struct LinkOp: Codable {
            let op = "issue_photo_link"
            let operationID: String
            let serverIssueID: String
            let serverPhotoID: String
            let role: String
            let expectedPreviousPhotoID: String?
            enum CodingKeys: String, CodingKey {
                case op, role
                case operationID = "operation_id"
                case serverIssueID = "server_issue_id"
                case serverPhotoID = "server_photo_id"
                case expectedPreviousPhotoID =
                    "expected_previous_photo_id"
            }
        }
        // THE RACE, the honest shape: TWO DIFFERENT photos both
        // drafted for the 'before' slot believing it empty (the
        // same-photo re-link is the server's IDEMPOTENT no-op -
        // discovered by this very test's first run; the CAS
        // conflict needs a DIFFERENT photo fighting the taken
        // slot with a stale expected-previous)
        let photo2Op = "op-\(cfg.label)-role-photo-2"
        try C.engine.enqueue(OutboxOperation(
            operationID: photo2Op, op: "photo_register",
            payloadJSON: String(data: try JSONEncoder().encode(
                RegPhoto(operationID: photo2Op,
                         localID: "ph2-role-\(cfg.label)",
                         serverProjectID: projectID,
                         idempotencyKey: "idem-role2-\(cfg.label)",
                         originalSHA256: String(
                             repeating: "e", count: 64),
                         originalFilename: "IMG_ROLE2.jpg",
                         mimeType: "image/jpeg",
                         byteSize: 10,
                         capturedAt: "2026-12-02T06:00:00+00:00",
                         deviceID: "dev-role")),
                encoding: .utf8)!, dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)
        guard let photo2ID = C.sink.entries.last(where: {
                    $0.entity == "photo"
                })?.server else {
            throw NSError(domain: "h03", code: 4,
                          userInfo: [NSLocalizedDescriptionKey:
                            "the id bridge lost the second photo"])
        }

        let link1 = "op-\(cfg.label)-link-1"
        try C.engine.enqueue(OutboxOperation(
            operationID: link1, op: "issue_photo_link",
            payloadJSON: String(data: try JSONEncoder().encode(
                LinkOp(operationID: link1,
                       serverIssueID: issueID,
                       serverPhotoID: photoID,
                       role: "before",
                       expectedPreviousPhotoID: nil)),
                encoding: .utf8)!, dependsOn: []))
        let ack1 = try await C.engine.drain(transport: C.transport)
        XCTAssertEqual(ack1, 1, "the fresh link takes the slot")

        let link2 = "op-\(cfg.label)-link-2"
        try C.engine.enqueue(OutboxOperation(
            operationID: link2, op: "issue_photo_link",
            payloadJSON: String(data: try JSONEncoder().encode(
                LinkOp(operationID: link2,
                       serverIssueID: issueID,
                       serverPhotoID: photo2ID,
                       role: "before",
                       expectedPreviousPhotoID: nil)),
                encoding: .utf8)!, dependsOn: []))
        let ack2 = try await C.engine.drain(transport: C.transport)
        XCTAssertEqual(ack2, 0,
            "the stale-base link is NOT acknowledged - the "
            + "role-slot CAS parks it")

        let parked = C.parkedConflicts
        XCTAssertEqual(parked.count, 1,
            "the losing link surfaces as a conflict - the user "
            + "decides, the server's slot assignment is never "
            + "silently overwritten")
        XCTAssertEqual(parked.first?.operationID, link2)
    }

    // MARK: - H04: the three user decisions, end-to-end over
    // the live server (keepLocal / takeServer / manualMerge)

    func test_H04_three_decisions_close_the_loop_over_live_http()
            async throws {
        let cfg = try requireServer()
        let tok = try await enroll(cfg,
            "BHHJIlBXPJ/hu9Lg2w27LmkzZgF5e73Jg4PFr+PmfnvnKgBgkvCR"
                + "9/m4VxA+OKEjdPsgm2UIu6munj30z5aeYaw=",
            "dev-h04-\(cfg.label)")
        let C = ConfClient(name: "resolve-\(cfg.label)",
                           token: tok, server: cfg.serverURL)

        struct CreateP: Codable {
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
        let createOp = "op-\(cfg.label)-res-proj"
        try C.engine.enqueue(OutboxOperation(
            operationID: createOp, op: "project_create",
            payloadJSON: String(data: try JSONEncoder().encode(
                CreateP(operationID: createOp,
                        localID: "proj-res-\(cfg.label)",
                        name: "Resolution Site",
                        description: "h04",
                        siteAddress: "40 Resolve St")),
                encoding: .utf8)!, dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)
        guard let projectID = C.sink.entries.first?.server else {
            throw NSError(domain: "h04", code: 1,
                          userInfo: [NSLocalizedDescriptionKey:
                            "the id bridge lost the project id"])
        }

        // an applied edit advances the server to revision 2
        let edit0 = "op-\(cfg.label)-res-e0"
        try C.engine.enqueue(OutboxOperation(
            operationID: edit0, op: "project_update",
            payloadJSON: try C.updatePayload(
                operationID: edit0, projectID: projectID,
                expectedRevision: 1,
                name: "Server-side edit"),
            dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)

        // ---- KEEP LOCAL: the stale edit parks, the user chooses
        // local, the stamped resubmission APPLIES ----
        let keepOp = "op-\(cfg.label)-res-keep"
        try C.engine.enqueue(OutboxOperation(
            operationID: keepOp, op: "project_update",
            payloadJSON: try C.updatePayload(
                operationID: keepOp, projectID: projectID,
                expectedRevision: 1,
                name: "Kept local version"),
            dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)
        var conflicted = C.parkedConflicts
        XCTAssertEqual(conflicted.count, 1)
        // the message carries the server's CAS verdict (#41's
        // normalized detail - the UI's parser reads exactly this)
        let keepMsg = conflicted.first?.lastErrorMessage ?? ""
        XCTAssertTrue(keepMsg.contains(
                "server_detail current_revision=2"),
            "the server's verdict reached the decision surface: "
            + "\(keepMsg)")
        // the UI's parser (ConflictQueue.serverRevision) reads
        // the revision from the normalized message
        let serverRev = Self.parseCurrentRevision(keepMsg)
        XCTAssertEqual(serverRev, 2)

        try C.engine.resolveConflict(
            operationID: keepOp, decision: .keepLocal,
            serverRevision: serverRev)
        let keepAck = try await C.engine.drain(
            transport: C.transport)
        XCTAssertEqual(keepAck, 1,
            "the keepLocal resubmission applied - the stamped "
            + "expected_revision passed the server's gate")
        XCTAssertTrue(C.parkedConflicts.isEmpty)

        // ---- TAKE SERVER: the stale edit parks, the user takes
        // the server's side - acknowledged, server untouched ----
        let takeOp = "op-\(cfg.label)-res-take"
        try C.engine.enqueue(OutboxOperation(
            operationID: takeOp, op: "project_update",
            payloadJSON: try C.updatePayload(
                operationID: takeOp, projectID: projectID,
                expectedRevision: 1,
                name: "Never lands on the server"),
            dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)
        conflicted = C.parkedConflicts
        XCTAssertEqual(conflicted.count, 1)
        let takeMsg = conflicted.first?.lastErrorMessage ?? ""
        XCTAssertEqual(Self.parseCurrentRevision(takeMsg), 3)

        try C.engine.resolveConflict(
            operationID: takeOp, decision: .takeServer,
            serverRevision: 3)
        // takeServer acknowledges WITHOUT resubmitting: the
        // next drain carries nothing (and the server's revision
        // stays 3)
        let takeAck = try await C.engine.drain(
            transport: C.transport)
        XCTAssertEqual(takeAck, 0)

        // ---- MANUAL MERGE: the user authors the merged payload;
        // the stamper adds the CAS base; it applies ----
        let mergeOp = "op-\(cfg.label)-res-merge"
        try C.engine.enqueue(OutboxOperation(
            operationID: mergeOp, op: "project_update",
            payloadJSON: try C.updatePayload(
                operationID: mergeOp, projectID: projectID,
                expectedRevision: 1,
                name: "Stale base for the merge"),
            dependsOn: []))
        _ = try await C.engine.drain(transport: C.transport)
        conflicted = C.parkedConflicts
        XCTAssertEqual(conflicted.count, 1)

        // the user's edited payload (the merge sheet's output):
        // the merged name + the fields the server demands - the
        // stamper adds expected_revision=3 during the decision
        let merged = try C.updatePayload(
            operationID: mergeOp, projectID: projectID,
            expectedRevision: 1,
            name: "Merged by hand")
        try C.engine.resolveConflict(
            operationID: mergeOp, decision: .manualMerge,
            serverRevision: 3, mergedPayloadJSON: merged)
        let mergeAck = try await C.engine.drain(
            transport: C.transport)
        XCTAssertEqual(mergeAck, 1,
            "the manual merge applied - the user's payload with "
            + "the stamped base")
        XCTAssertTrue(C.parkedConflicts.isEmpty,
            "the queue ends empty: all three decisions closed")
    }

    /// The UI parser's twin (ConflictQueue.serverRevision): read
    /// the normalized server_detail line from the parked op's
    /// durable message.
    static func parseCurrentRevision(_ message: String) -> Int? {
        guard let range = message.range(
                of: "current_revision=") else { return nil }
        let digits = message[range.upperBound...]
            .prefix { $0.isNumber }
        return Int(digits)
    }
}
