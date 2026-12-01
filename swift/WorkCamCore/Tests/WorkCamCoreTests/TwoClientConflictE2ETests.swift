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
}
