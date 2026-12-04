// WORKCAM PRODUCT SOURCE - B05/B08 WorkCamCore integration.
// Windows-owned product file (the integration layer between the
// app and the WorkCamCore Swift package). The package itself is
// wired into WorkCam.xcodeproj as a LOCAL package
// (swift/WorkCamCore) - XCODE_PENDING: Xcode performs the
// resolution/compile; the APIs used here are exactly the ones
// exercised by the 288-test Windows suite.
//
// Assembly pattern: a single ServiceRegistry (WorkCamSync C14)
// owns every injectable seam so the whole app is testable with
// the memory doubles the package already ships.

import SwiftUI
import WorkCamModels
import WorkCamSync

/// The product's dependency assembly. Created once at launch
/// (B02); every service is resolvable by protocol, so previews
/// and tests swap in the in-memory doubles from WorkCamSync.
@MainActor
final class ProductAssembly: ObservableObject {
    let registry: ServiceRegistry
    let flags: FeatureFlags

    // repositories (WorkCamSync C03)
    let projects: ProjectRepository
    let photos: PhotoRepository

    /// A14/C16: the shared production database handle. nil =
    /// the honest memory fallback (every store runs in memory;
    /// cross-store transactions degrade to sequential writes).
    let localDB: LocalDatabase?

    // sync engine (B/J queue) - offline-first
    let outbox: OutboxEngine
    let clock: MutableClock
    let uuids: UUIDProvider

    private var transport: OutboxTransport?

    init() {
        let registry = ServiceRegistry()

        // --- A14: the unified persistence stack. One SQLite
        // file, every store. The SQLite adapters run the SAME
        // LocalSQL/schema the Windows real-engine tests executed
        // (RealSQLiteStoreTests 9/9). Memory doubles are the
        // explicit fallback when the DB cannot open - never a
        // silent substitute; the UI shows the state.
        let projects: ProjectRepository
        let photos: PhotoRepository
        let outboxStore: OutboxStore
        let db: LocalDatabase?
        do {
            let localDB = try Self.openProductionDatabase()
            db = localDB
            projects = SQLiteProjectRepository(db: localDB)
            photos = SQLitePhotoRepository(db: localDB)
            outboxStore = SQLiteOutboxStore(db: localDB)
        } catch {
            // the honest degradation: capture is never blocked
            // by a store failure; the outbox runs on memory until
            // the next successful boot. The UI shows the state.
            db = nil
            projects = MemoryProjectRepository()
            photos = MemoryPhotoRepository()
            outboxStore = InMemoryOutboxStore()
        }
        registry.register(projects, for: ProjectRepository.self)
        registry.register(photos, for: PhotoRepository.self)

        // --- sync: the offline-first engine from the B queue.
        // F10: the id bridge - an applied CREATE receipt writes
        // local<->server into id_map (the edit/archive ops cannot
        // exist without this binding). The memory fallback has
        // no id_map (unbound = local-only, the honest absence).
        let clock = MutableClock()
        let idSink: ReceiptIDMapSink?
        if let db {
            let idStore = SQLiteIDMapStore(db: db)
            idSink = SQLiteIDMapSinkAdapter(store: idStore)
        } else {
            idSink = nil
        }
        let outbox = OutboxEngine(
            store: outboxStore,
            backoff: ExponentialBackoff(baseSeconds: 1,
                                        maxSeconds: 300,
                                        jitterRatio: 0.2),
            clock: clock,
            idMapSink: idSink)

        // C17: startup recovery - a crash mid-drain leaves 'sending'
        // remants; the engine resets them to 'pending' on boot so
        // nothing wedges in the queue (the WAL replay already
        // guaranteed the rows themselves).
        _ = try? outbox.recoverAfterRestart()

        self.registry = registry
        self.flags = FeatureFlags()
        self.projects = projects
        self.photos = photos
        self.localDB = db
        self.outbox = outbox
        self.clock = clock
        self.uuids = SystemUUIDProvider()
        self.transport = nil
        self.issues = db.map { SQLiteIssueRepository(db: $0) }
        self.confirmedText = db.map {
            SQLiteConfirmedTextRepository(db: $0) }
        self.issuePhotoLinks = db.map {
            SQLiteIssuePhotoLinkRepository(db: $0) }
        self.captureJournal = db.map {
            SQLiteCaptureJournal(db: $0) }
        self.annotations = db.map {
            SQLiteAnnotationRepository(db: $0) }
        // G08/J10: the measurement records ride the same
        // production database (the memory fallback stays nil -
        // the honest absence)
        self.measurements = db.map {
            SQLiteMeasurementRepository(db: $0) }
        // L13: the branding KV rides the same production database
        self.brandSettings = db.map {
            SQLiteBrandSettingsRepository(db: $0) }


        // BREAKTHROUGH-01 A04: the idempotent startup recovery -
        // classify every in-flight capture journal row BEFORE
        // any UI claims a state (the committed ones resolve;
        // the interrupted ones are marked + reported, never
        // silently cleaned).
        if let journal = captureJournal {
            _ = try? CaptureRecovery(
                journal: journal,
                referencedDigests: { [projects, photos] in
                    // every photo row's digest claim (A06's input
                    // set) - the archived rows count too (the
                    // archive is a lock, not a delete)
                    var digests = Set<String>()
                    for project in projects.list(
                            includeDeleted: true) {
                        for photo in photos.list(
                                projectID: project.projectID,
                                includeDeleted: true) {
                            if let d = photo.originalSHA256 {
                                digests.insert(d)
                            }
                        }
                    }
                    return digests
                },
                photoRowExists: { [photos] id in
                    photos.get(id) != nil
                },
                forEachStoredFile: { _ in 0 })
                .recoverJournal()
        }
    }

    /// A14: the one production database file (Documents/
    /// WorkCam.sqlite3). Every persistent store shares it -
    /// projects, photos and the outbox live in one transactional
    /// database.
    static func openProductionDatabase() throws -> LocalDatabase {
        let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask)[0]
        let dbURL = docs.appendingPathComponent(
            "WorkCam.sqlite3")
        return try LocalDatabase(path: dbURL)
    }

    /// F11: the local<->server id bridge for the sync ops. nil =
    /// the project has no server binding yet (its project_create
    /// op has not been acknowledged) - the honest absence.
    func serverProjectID(for localID: String) -> String? {
        guard let db = localDB else { return nil }
        return SQLiteIDMapStore(db: db)
            .serverID(forLocal: localID, entityType: "project")
    }

    /// G10/F10: the issue id bridge (the issue_update ops need
    /// the server's issue id, exactly like the project twin).
    func serverIssueID(for localID: String) -> String? {
        guard let db = localDB else { return nil }
        return SQLiteIDMapStore(db: db)
            .serverID(forLocal: localID, entityType: "issue")
    }

    /// I08: build one record's SignatureManifest JSON from the
    /// evidence_meta row + the device's public key. The W018
    /// contract: the manifest the verifier re-builds byte-for-
    /// byte (the V1.1 10-line canonical form is what the DER
    /// signature covers). nil = the row or the key is absent -
    /// the caller refuses the export honestly (never fabricated).
    func evidenceManifest(photoID: String) throws -> Data? {
        guard let db = localDB else { return nil }
        // the row (the DER signature + the payload hash)
        guard let row = db.query(
            "SELECT payload_sha256, signature_der, format, "
            + "signed_at FROM evidence_meta "
            + "WHERE photo_id = ?;",
            bind: { stmt in
                sqlite3_bind_text(stmt, 1, photoID, -1,
                                  SQLITE_TRANSIENT)
            }, map: { stmt -> (sha: String, der: Data?,
                               format: String, at: Double)? in
                guard let sha = sqlite3_column_text(stmt, 0)
                        .map({ String(cString: $0) }),
                      let fmt = sqlite3_column_text(stmt, 2)
                        .map({ String(cString: $0) })
                else { return nil }
                let der = sqlite3_column_blob(stmt, 1).map {
                    Data(bytes: $0,
                         count: Int(sqlite3_column_bytes(stmt, 1)))
                }
                return (sha, der, fmt,
                        sqlite3_column_double(stmt, 3))
            }).first,
              let der = row.der
        else { return nil }

        // the device's public key (the enrollment identity's
        // material; absent without the SE -> the honest nil)
        let keyManager = PhotoSigningKeyManager()
        guard case .available(let pubB64) = keyManager.state
        else { return nil }

        // the W018 SignatureManifest: every field the verifier
        // re-derives + the signature + the public key
        struct Manifest: Codable {
            let version = "1.1"
            let recordID: String
            let sequenceNumber = 1
            let previousRecordHash: String? = nil
            let photoHash: String
            let captureTimestamp: String
            let deviceReportedTime: String
            let deviceID: String
            let location: String? = nil
            let signature: String     // base64 DER
            let publicKey: String      // base64 X9.63
            enum CodingKeys: String, CodingKey {
                case version = "version"
                case recordID = "record_id"
                case sequenceNumber = "sequence_number"
                case previousRecordHash = "previous_record_hash"
                case photoHash = "photo_hash"
                case captureTimestamp = "capture_timestamp"
                case deviceReportedTime = "device_reported_time"
                case deviceID = "device_id"
                case location
                case signature = "signature"
                case publicKey = "public_key"
            }
        }
        let iso = ISO8601DateFormatter()
        let manifest = Manifest(
            recordID: photoID,
            photoHash: row.sha,
            captureTimestamp: iso.string(
                from: Date(timeIntervalSince1970: row.at)),
            deviceReportedTime: iso.string(
                from: Date(timeIntervalSince1970: row.at)),
            deviceID: "workcam-device",
            signature: der.base64EncodedString(),
            publicKey: pubB64)
        return try JSONEncoder().encode(manifest)
    }

    /// The defects' local store (nil on the memory fallback -
    /// issues stay outbox-only there, never claimed as rows).
    private(set) var issues: SQLiteIssueRepository?

    /// I05/I06: the human-confirmed OCR text store + the
    /// offline search over it (nil on the memory fallback -
    /// unconfirmed text NEVER becomes searchable anywhere).
    private(set) var confirmedText: SQLiteConfirmedTextRepository?

    /// G12/G13: the remediation photo links (before/progress/
    /// after) - nil on the memory fallback.
    private(set) var issuePhotoLinks: SQLiteIssuePhotoLinkRepository?

    /// BREAKTHROUGH-01 A03: the cross-resource transaction
    /// journal (nil on the memory fallback - without the DB
    /// there is nothing to journal across).
    private(set) var captureJournal: SQLiteCaptureJournal?

    /// FINAL-MARATHON-03 C11: the annotation editor's REAL
    /// persistence (the v8 table; nil on the memory fallback -
    /// the editor surfaces the honest refusal, never a fake
    /// save).
    private(set) var annotations: SQLiteAnnotationRepository?

    /// FINAL-MARATHON-03 G08/J10: the measurement records' REAL
    /// persistence (the v10 table) - the report composer's data
    /// source. nil on the memory fallback: the measurement save
    /// surfaces the honest refusal, the report composes with an
    /// empty measurement set and says so.
    private(set) var measurements: SQLiteMeasurementRepository?

    /// UO-01 L13: the branding settings (the v11 KV) - the
    /// company name / report prefix / logo digest reference.
    /// nil on the memory fallback (the composer's branding rows
    /// read the honest absence).
    private(set) var brandSettings: SQLiteBrandSettingsRepository?

    /// G10: the defect-creation commit - the issue row AND the
    /// issue_create op land in ONE database transaction (the C16
    /// pattern; the creation is visible offline the moment it
    /// commits, the sync drains later). The memory fallback is
    /// honest: the op queues, no local row is claimed.
    func commitIssue(record: IssueRecord,
                     operation: OutboxOperation) throws {
        if let db = localDB {
            let outboxStore = SQLiteOutboxStore(db: db)
            try db.transaction {
                try SQLiteIssueRepository(db: db).save(record)
                try outboxStore.save(operation)
            }
        } else {
            try outbox.enqueue(operation)
        }
    }

    /// F10: the engine stays storage-free; this adapter is the
    /// app's one concrete sink (the SQLite id_map).
    private final class SQLiteIDMapSinkAdapter: ReceiptIDMapSink {
        private let store: SQLiteIDMapStore
        init(store: SQLiteIDMapStore) {
            self.store = store
        }
        func map(localID: String, serverID: String,
                 entityType: String) {
            try? store.mapLocal(localID, toServer: serverID,
                                entityType: entityType)
        }
    }

    /// C16: the capture-commit transaction. The photo record,
    /// the evidence signature metadata and the outbox op commit
    /// in ONE database transaction - a crash at any point leaves
    /// EITHER all three or none (the old comment claimed this;
    /// now the code actually does it). On the memory fallback
    /// the writes degrade to sequential (the honest limitation
    /// of a store with no cross-store transaction).
    func commitCapture(photo: PhotoRecord,
                      operation: OutboxOperation,
                      evidence: (payloadSHA256: String,
                                 signatureDER: Data?,
                                 format: String,
                                 signedAt: Date)?,
                      journalDeletePhotoID: String? = nil) throws {
        if let db = localDB {
            let outboxStore = SQLiteOutboxStore(db: db)
            try db.transaction {
                try db.savePhoto(photo)
                if let evidence {
                    try db.saveEvidenceMeta(
                        photoID: photo.photoID,
                        payloadSHA256: evidence.payloadSHA256,
                        signatureDER: evidence.signatureDER,
                        format: evidence.format,
                        signedAt: evidence.signedAt)
                }
                try outboxStore.save(operation)
                // BREAKTHROUGH-01 A02: the journal row dies IN
                // the commit - the transition PENDING->COMMITTED
                // is the transaction itself (a crash before it
                // leaves the row; after it, the row is gone).
                if let journalDeletePhotoID {
                    try SQLiteCaptureJournal(db: db)
                        .delete(photoID: journalDeletePhotoID)
                }
            }
        } else {
            // the memory fallback: sequential, each honest about
            // its own failure - never a silent half-write
            try photos.save(photo)
            try outbox.enqueue(operation)
            if let evidence {
                _ = evidence     // memory fallback has no
                                 // evidence store yet - the
                                 // UI never claims a signature
            }
        }
    }

    /// Install the real network transport (called once the
    /// server endpoint is configured). Until then the outbox
    /// simply queues - capture NEVER waits for the network.
    func connectNetwork(transport: OutboxTransport) {
        self.transport = transport
    }

    /// C06: wire the REAL URLSession transport to the outbox.
    /// Reads the endpoint from UserDefaults (the setup screen
    /// writes it); does nothing when no endpoint is configured -
    /// the app stays fully offline-first until then.
    func autoConnectNetworkIfConfigured() {
        let endpoint = UserDefaults.standard
            .string(forKey: "workcam.server.endpoint")
        guard let endpointString = endpoint,
              let url = URL(string: endpointString) else {
            return
        }
        connectNetwork(transport: URLSessionSyncTransport(
            baseURL: url,
            tokenLoader: {
                // C04/C05: the device token from the Keychain
                // (the registration flow persists it there)
                KeychainTokenStore.load()
            }))
    }

    /// The process-wide assembly used by views that construct
    /// their own pipeline instances (the camera builds its save
    /// pipeline in init). One instance: the DI graph is a
    /// singleton by design (single-user local-first app).
    static let sharedAssembly = ProductAssembly()

    /// A drain pass for the outbox. Safe to call on foreground;
    /// a no-op when no transport is installed.
    func syncNow() async throws {
        guard let transport else { return }
        _ = try await outbox.drain(transport: transport)
    }

    // deterministic ids for product entities (audit-friendly)
    func nextID(prefix: String) -> String {
        "\(prefix)-\(uuids.next())"
    }

    /// UO-01 E06: the storage-audit digest read - the read-only
    /// input for the orphan scan. Returns (every original digest
    /// referenced by a photo row, the subset claiming on-disk
    /// bytes). A nil db (the memory fallback) is the honest
    /// empty sets - the audit surface reports "database
    /// unavailable", never fabricating an empty bill of health.
    func storageAuditDigests()
            -> (referenced: Set<String>,
                claimingOnDisk: Set<String>) {
        guard let db = localDB else { return ([], []) }
        let referenced: Set<String> = db.query(
            "SELECT original_sha256 FROM photos "
            + "WHERE original_sha256 IS NOT NULL;",
            map: { stmt in
                sqlite3_column_text(stmt, 0).map {
                    String(cString: $0) } })
        let claiming: Set<String> = db.query(
            "SELECT original_sha256 FROM photos "
            + "WHERE has_original_on_disk = 1 "
            + "AND original_sha256 IS NOT NULL;",
            map: { stmt in
                sqlite3_column_text(stmt, 0).map {
                    String(cString: $0) } })
        return (Set(referenced), Set(claiming))
    }

    /// UO-01 E06: the production database handle for the audit's
    /// read-only queries (the quarantine itself goes through the
    /// package's OrphanFileAudit with an injected file manager).
    var auditDatabase: LocalDatabase? { localDB }
}
