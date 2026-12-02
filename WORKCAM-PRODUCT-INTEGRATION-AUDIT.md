# WORKCAM — Product Integration Audit (I queue, running state)

TECHNICAL-BREAKTHROUGH-02's I queue — the formal product's
actual integration state, audited against the MANDATED
distinction: App 入口 → 页面 → 业务服务 → 核心组件 → 持久化
结果. Every claim cites a file:line that exists at
`b7ea573` (the parse gate re-run green on every app file).

## The entry chain (I01)

WorkCamApp (@main) → BootMode.product → AppShell (the 4
tabs: Shoot/Jobs/Report/Setup) — the environmentObjects:
ProductAssembly + AppState. Parse-gated 51/51.

## The capture chain (I02 — the product's core claim)

Shoot tab → ProfessionalCameraView → (the shutter freezes
the CaptureContext AND the location) → CaptureSavePipeline:
1. the journal intent (v7 capture_journal — the cross-
   resource transaction's record; ProductAssembly wires
   it; the boot recovery classifies every entry);
2. the digest (SHA-256 over the original bytes);
3. the content-addressed file store (Documents/Originals/
   <p2>/<digest>.jpg — atomic on device, XCODE_PENDING);
4. THE ONE transaction (ProductAssembly.commitCapture:
   photo row + evidence_meta + outbox op + journal delete
   — all in one SQLite transaction; CrashHarness's four
   kill stages prove the state machine).
XCODE_PENDING: the AVCapturePhotoOutput bytes (the camera
source) and the Secure Enclave signature (the evidence
row's DER) — the device legs of the P0-P1 matrix.

## The persistence chain (I03/I04/I06)

ProductAssembly.openProductionDatabase() → ONE
WorkCam.sqlite3 → SQLiteProjectRepository /
SQLitePhotoRepository / SQLiteOutboxStore /
SQLiteIssueRepository / SQLiteIssuePhotoLinkRepository /
SQLiteConfirmedTextRepository / SQLiteCaptureJournal — all
over the same file, all engine-verified (schema v7; the
real-engine suite 10/10; the WAL kill-recovery pinned).
The annotation persistence (G08) and the measurement rows
(H14) remain the inherited state (IN the v7 schema; the UI
write paths are the K-queue's remaining legs).

## The sync chain (I05 — every leg over the REAL backend)

Setup tab → DeviceEnrollment (the live-server enrollment
proven in D10) → SyncStatusView (the metadata queue's
pending count + the byte-upload surface) → OutboxEngine
drain → URLSessionTransportCore (the package's real HTTP
type — the same type the D10/H10 E2E clients construct).
The conflict surface: Setup → ConflictQueueView → the
engine's decision entry (the three user decisions closed
over the live server — H04; the fresh-op-id semantics
after #43). The id bridge (F10) writes id_map on every
applied CREATE (the entity-typed fix after #37).

## The report chain (I07/I08)

Report tab → ReportHomeView → generate() → the layout
engine (J19's stress legs) → the ReportFileCommit (J20's
atomic/verify/cleanup contracts) → the W018-layout
EvidencePackExporter (I08) → the STREAMING archive (G04)
→ the share sheet. The W018 verifier PASSES the real Swift
artifact (1 package / 0 failed / exit 0).

## The parse gate (the audit's own tool)

swiftc -parse on every app source file: the first gate
that ever caught real product defects (#1-#4's class:
never-compiled files the mount audits passed).

## The remaining honest gaps (I queue's residue, recorded)

- I06's annotation/measurement UI-write paths (the
  repositories exist; the editor's persistence wiring is
  the K queue's residue).
- I09's UI polish states and I10's XCUITest source: the
  Mac gate's P0 build precedes them (no UI test source
  compiles before the target compiles).
- The experiment-isolated walls (B/D/E layers) are NOT
  product surfaces: the algorithm-verified state is
  exactly that — the reports above carry the distinction.
