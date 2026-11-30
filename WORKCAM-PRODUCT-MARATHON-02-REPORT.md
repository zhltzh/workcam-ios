# WORKCAM PRODUCT-MARATHON-02 — Report (interim)

Status at: 2026-12-01 05:45 (session 2 of the marathon, continuing
the interrupted session 1). Branch `dev/windows-product-marathon-02`,
pushed through `2821121`. Baseline inherited: `1d80444`, 74 DV /
76 IP / 0 NS, Python 2154/0, WorkCamCore Swift 323/0.

This report follows the 15 mandated sections; sections still in
flight are marked. The final freeze report supersedes this file.

## 1. The 76 historical IP items — closure state

The 76 IP items of the 150-item matrix map forward per
PRODUCT-MARATHON-02-QUEUE.md (211→I01 … 1301-1310→N). Closures so
far this marathon: B-line (411-415 → B11-B14 all sourced/verified),
E-line leg (512/513 remain open), M-line discovery (1201-1205 were
ALREADY SOURCED at `1d80444` — StoreKit2Adapter + PlanSettingsView —
but the old matrix was never written back; closed as duplicate work
A03).

## 2. The 200 items — state (see PRODUCT-MARATHON-02-STATUS.json)

Current distribution: 4 DESKTOP_VERIFIED, 30 SOURCE_IMPLEMENTED,
10 IN_PROGRESS, 156 NOT_STARTED. Every state change cites a test
run or a fixed SHA. Highlights of this session:
- F01/F02 URLSessionTransportCore — compiles+runs on Windows;
  11/11 tests (wire contract + C17 recovery table + C18 RetryAdvisor)
- A14/A08: ProductAssembly wires ONE SQLite file for projects+
  photos+outbox (the repos existed since `55bba3d` but were never
  adopted — the audit caught the gap)
- B02-B04, B11-B14: batch operations are REAL writes (Classify
  per-photo repository writes; Add-to-Report carries the exact
  selection into the generator; Archive = state flip on the new
  v2 schema), archived projects freeze write paths and restore
  from the real repository
- C16/C17/C19: capture commits photo+evidence+outbox in ONE
  transaction (the signature DER was previously DROPPED — evidence
  chain broken); recoverAfterRestart() now actually called at
  boot; backup/integrity engine-verified both ladders

## 3. The 47-vs-42 file-count discrepancy — ROOT-CAUSED (A04)

The "47" was a stale count from a pre-I12 report. The real history
(per the audit tool's disk counts): 39 at the I12 audit → 40
CameraTools → 41 PhotoManagement → 42 PlanSettings → 43
ProjectQuickSwitch. (`4d7facc`)

## 4. The real pages and their real business wiring (A06/A07)

Entry: WorkCamApp → AppShell (BootMode .product; prototype fallback
one flag away). Tabs: Shoot→ProfessionalCameraView; Jobs→
ProjectsListView→ProjectDetailView (grid+filters+batch+archive);
Report→ReportHomeView (real offline renderer); Setup→SyncStatusView
(reads the REAL outbox pendingCount) / TrustStatusView.
Found+fixed: WorkCamApp.swift had THREE duplicate body blocks — a
file that never compiled anywhere while every mount audit said PASS.
The parse-level audit (swiftc -parse, 43/43 CLEAN) is now the gate
that mount audits can never be.

## 5. SQLite real persistence — state

Production path: ProductAssembly.openProductionDatabase() → ONE
WorkCam.sqlite3 → SQLiteProjectRepository / SQLitePhotoRepository /
SQLiteOutboxStore (+ commitCapture transaction covering photo row +
evidence_meta + outbox op). Memory doubles remain the explicit
fallback only when the file cannot open. Real-engine coverage:
RealSQLiteStoreTests 11/11 (full 14-column roundtrip incl. tags/
category/note/state — the hard-coded-"[]" tags bug and the mapRow
field-drops were found by THIS roundtrip and fixed), archive-state
roundtrip, CHECK refusal, backup API, WAL/busy pragmas, NOTADB
corruption split. Mirror suite 9/9 (v2 ladder, kill-recovery,
backup twin). XCODE_PENDING: the app-target compile/link.

## 6. Real Swift HTTP sync — state

URLSessionTransportCore (WorkCamSync) compiles and runs on the
Windows toolchain (FoundationNetworking): the real
/api/v1/sync/batch wire contract, receipts (applied/duplicate/
rejected + typed errors), the 401/403/409/429/5xx differentiated
recovery table, bounded retry (6 attempts, 2^n, Retry-After
clamped). TransportCoreLogicTests 11/11. The app-side
URLSessionSyncTransport keeps the Apple wiring. A REAL HTTP
server round-trip (two clients + backend, F15) remains open.

## 7. Camera bytes & trusted save — source state

AVPhotoProvider (AVCapturePhotoOutput, backpressure maxInflight=3)
inherited; CaptureSavePipeline orders bytes→digest→atomic store→
the ONE capture transaction; the signature DER now reaches
evidence_meta (previously dropped). Device behavior remains
XCODE_PENDING/DEVICE_PENDING as mandated.

## 8. Offline PDF & ZIP artifacts — state

ReportHomeView generates REAL offline PDFs through
OfflineReportRenderer (no placeholder bytes; empty projects refuse
honestly). Batch selection (B13) now feeds the generator exactly
the chosen photos. ZIP: ZipWriter 7/7 + the defect-#9 descriptor
fix inherited. Fixed this session: OfflineReportRenderer had a
cross-line interpolation syntax error (never compiled).

## 9. Annotations, remediation, measurement

AnnotationEditorView (9 kinds + undo) inherited; the fabricated
PhotoRecord entry was REMOVED — the editor now opens from the real
PhotoDetailView. DefectCreateView's hand-built JSON had a raw-
string collision AND a dropLast() bug producing broken JSON —
never ran; now a Codable-encoded payload through the outbox.

## 10. Latest test results

- Windows Swift (real toolchain): 341 passed / 0 failed
  (was 323 at baseline; +18: TransportCore 11, PhotoFilterEngine 6,
  RealSQLite new 1)
- Python full: 2155 passed / 3 skipped / 0 failed (was 2154)
- Parse-level static audit: 43/43 app files CLEAN (first time the
  app target has ever been through a real parser)
- Real defects fixed this session: 9 (triple duplicate body
  blocks; two cross-line interpolations; a raw-string collision
  producing broken JSON + the dropLeft bug; the dropped signature
  DER; the never-called recoverAfterRestart; the hard-coded tags
  write + mapRow field-drops; the unadopted SQLite repos; the
  empty-callback batch bar; the hardcoded archived population)

## 11-13. XCODE_PENDING / DEVICE_PENDING / ACCOUNT_PENDING

- XCODE_PENDING: every app-target Swift file (43) — Windows cannot
  link UIKit/StoreKit/AVFoundation; the package compiles for real.
- DEVICE_PENDING: camera hardware paths, Secure Enclave signing,
  App Attest, LiDAR, background URLSession.
- ACCOUNT_PENDING: TestFlight, real StoreKit products, App Attest
  against Apple servers, push — see the pending checklist (below).
- The parse-level gate (N05) now covers what "mount PASS" never
  could; concurrency/Apple-API static audit continues.

## 14. Shortest post-approval acceptance path

1. `git switch dev/windows-product-marathon-02` (or its final
   successor) → `bash handoff/mac-ready/mac-product-intake.sh`
2. Xcode: build Debug (WorkCamCore package + the 43 app files —
   the parse gate predicts compile-clean), run the WorkCamCoreTests
   suite on simulator (341 tests)
3. On-device: capture → SQLite commit (check Documents/
   WorkCam.sqlite3 rows + evidence_meta signature), archive→
   restore flip, offline report PDF export
4. Account steps: signing, capabilities (Keychain/SE/App Attest),
   TestFlight upload — the checklist file carries the detail.

## 15. Fixed SHAs / push / bundle

Session-2 commits (all pushed to origin/
dev/windows-product-marathon-02):
- `ef27be8` feat(product-F01/F02) transport core
- `1c1fb7b` feat(product-A14/A08) persistence swap wired + queue
- `9eaf9f0` feat(product-B02..B14/A06/A09/C18/C20/N05)
- `2821121` feat(product-C16/C17/C19)
Frozen tags untouched. No force pushes. main untouched.

## Known risks / in-flight

- A parallel session is writing docs/perf/soak-*.json and
  regenerating docs/samples/tm06-is26/*.pdf inside this worktree —
  deliberately NOT touched, NOT committed by this session (its M
  status in the working tree is CRLF-level, the working files
  verified healthy: %PDF magic, %%EOF, startxref intact).
- F03/F04/F14 (token lifecycle, background drain scheduling,
  long-offline recovery) queued next; B15 integration leg queued.
