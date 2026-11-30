# WORKCAM PRODUCT-MARATHON-02 — Queue (200 items)

Nightly continuous product R&D, 2026-11-30 → 12-01. Windows owns all
independently-doable product work (SwiftUI source, Apple API source,
algorithms, database, sync, business logic, report engine, tests,
delivery tooling). Mac only: Xcode builds, simulator, device, Apple-only
field debugging.

## Baseline

- Latest remote head at start: `1d80444`
- Matrix at start: 74 DV / 76 IP / 0 NS (150-item PRODUCT-MARATHON-01)
- Product source files: 42 (see A04: the "47" was a stale pre-I12 count;
  real history 39 → 40 → 41 → 42 → 43 verified by the audit tool)
- Branch: `dev/windows-product-marathon-02` (from `1d80444`)
- Python full: 2154/0; WorkCamCore Swift: 323/0 (real Windows execution)
- Frozen tags unchanged. History inherited: PRODUCT-MARATHON-01,
  OVERNIGHT-01/02, NIGHT-FINAL-01/02 (RC1 tag `544bcec`, rc2 `1a1422d`),
  DAY-MARATHON-01 (RC3 line), TM-01..06, RC1/RC2.

## Historical IP mapping (the 76 IN_PROGRESS items of the 150 matrix)

MARATHON-02's 200 packages are continuation + deepening + real
integration + defect fix + verification — NOT 200 new features.
The 76 IP items map forward as:

| History (150-matrix) | Subject | MARATHON-02 home |
|---|---|---|
| 211 | ImageCore integration | I01 |
| 411-415 | projects & photos 11-15 (filters/batch/tests) | B07-B15 |
| 512-513 | trusted evidence 12-13 | E11-E13 |
| 608,609,613 | measurement 8/9/13 | H08,H09,H13 |
| 701-710 | smart images 1-10 | I01-I10 |
| 801-810 | inspections & remediation 1-10 | G01-G15 |
| 901-910 | reports & delivery 1-10 | J01-J20 |
| 1001-1010 | offline sync & data management 1-10 | F01-F15 |
| 1101-1110 | UI & interaction 1-10 | K01-K15 |
| 1201-1205 | commercialization 1-5 | M01-M10 (⚠ 1201-1205 already sourced at `1d80444` — StoreKit2Adapter + PlanSettingsView; matrix was never written back; A03 closes this) |
| 1301-1310 | automation tests & Mac delivery 1-10 | N01-N10 |

Early-session progress (before this QUEUE was persisted):
- A04 file-count discrepancy: ROOT-CAUSED, DESKTOP_VERIFIED (`4d7facc`)
- B06 ProjectQuickSwitchSheet: SOURCE_IMPLEMENTED (`4d7facc`)
- C05..C15 SQLite repositories: SOURCE_IMPLEMENTED (`55bba3d`)
- F01/F02 URLSessionTransportCore: in flight this session

## A — history & source audit (10)

A01 verify all 76 IP items of the 150 matrix (real state, no pbxproj-PASS
    as feature-verified)
A02 verify the 74 DV items' real verification tier (Python run / Swift run
    / static only)
A03 reconcile history inheritance; eliminate duplicate work (incl. the
    1201-1205 write-back)
A04 47-vs-42 product source file count — DONE (`4d7facc`)
A05 check for lost historical pages/components/features
A06 audit the real app entry + every real navigation path
A07 audit every button → real business behavior
A08 audit every Repository → real persistence
A09 audit placeholders/empty impls/mock data on real run paths
A10 build the unique first-release capability matrix + blocking defect list

## B — projects & photo management (15)

B01 project create & edit
B02 ProjectArchiveSheet real business wiring
B03 archive / restore / history retention
B04 archived project: capture & modify permissions
B05 area / floor / room hierarchy
B06 quick project switch + recents — DONE (`4d7facc`)
B07 photo grid, list, paging
B08 PhotoDetailView real data binding
B09 original view, zoom, orientation
B10 capture context & evidence detail
B11 PhotoFilterEngine edge & combined filters (Today = timezone/dayline,
    Queued = real outbox state)
B12 BatchActionBar real batch classify
B13 batch add-to-report
B14 batch archive, confirm, failure recovery
B15 project/photo/filter/batch/restart-recovery tests

## C — database & offline storage (20)

C01 verify real Swift SQLite binding state
C02 cross-platform SQLite compile & link
C03 SQLite Connection lifecycle
C04 prepared statements & parameter binding
C05..C15 repositories (project/photo/evidence-signature/area-floor/
     annotation-issue/measurement/report/ocr-text/outbox/cursor/idmap) —
     DONE (`55bba3d`)
C16 file+DB cross-resource transaction
C17 process kill & startup recovery
C18 schema migration & compatibility
C19 DB backup, restore, integrity check
C20 real Swift read/write real SQLite file integration tests

## D — professional camera (15)

D01 shutter → AVCapturePhotoOutput call-chain audit
D02 CaptureDelegate lifecycle
D03 real JPEG/HEIF byte wiring
D04 capture-context freeze
D05 continuous capture & callback identity isolation
D06 lens switch & device capability gates
D07 focus/metering/zoom feedback
D08 flash/grid/level assist
D09 orientation & EXIF retention
D10 five engineering watermark templates
D11 live watermark preview & position choice
D12 last-capture quick preview
D13 project/area/tag pick on capture
D14 permission/interruption/background/exception recovery
D15 camera test source + device acceptance script

## E — trusted capture & evidence security (15)

E01 original bytes SHA-256
E02 Secure Enclave signature source
E03 Keychain key storage
E04 key create/load/rotate/revoke
E05 signature failure & hardware-unavailable handling
E06 offline time anchor & monotonic clock
E07 location source/accuracy/missing-reason
E08 capture context ↔ evidence binding
E09 V1.1 historical evidence compatibility
E10 V2 protocol candidate & signature coverage audit
E11 App Attest client source
E12 server-side attestation verification
E13 assertion full signature & counter verification
E14 dual-key association candidate + 7-dim trust state
E15 independent verify / tamper / key-confusion / evidence-link tests

## F — offline sync & conflict handling (15)

F01 URLSessionSyncTransport real call chain (URLSessionTransportCore)
F02 cross-platform Swift HTTP real execution
F03 device registration & token lifecycle
F04 persistent outbox ↔ network transport
F05 op dependencies & failure isolation
F06 idempotent replay & batch submit
F07 photo chunked upload
F08 resume & session expiry
F09 paged download & atomic cursor update
F10 local↔server ID mapping
F11 project edit & archive conflicts
F12 remediation photo-role CAS conflicts
F13 keep-local / take-server / manual merge
F14 weak-net, long-offline, restart, differentiated error recovery
F15 two real Swift clients ↔ backend end-to-end tests

## G — annotations & remediation (15)

G01 all 9 AnnotationKind audit
G02 annotation type picker
G03 multi-select & edit
G04 coordinate transform & scaling
G05 drag & rotate
G06 color/width/text styles
G07 undo/redo
G08 annotation layer persistence
G09 derivative render
G10 defect (issue) create & edit
G11 severity/owner/deadline
G12 Before/Progress/After photo links
G13 before/after compare
G14 review close & history audit
G15 inspection → annotation → remediation → review → report loop tests

## H — professional measurement & LiDAR (15)

H01 ARKit session lifecycle
H02 device capability detection
H03 Raycast source
H04 Scene Depth source
H05 Smoothed Scene Depth source
H06 depth confidence filtering
H07 screen/camera/world coordinate transforms
H08 measure-point pick & feedback
H09 distance & multi-segment
H10 height
H11 angle & slope
H12 area
H13 flatness & volume experimental candidate
H14 measurement persistence & report link
H15 calibration CSV, three-mode stats, device evaluation tool

## I — smart images & OCR (10)

I01 ImageCore real product integration
I02 Apple Vision OCR source
I03 equipment nameplate & engineering text recognition
I04 manual confirmation UI
I05 ConfirmedTextEntry persistence
I06 offline photo-text search
I07 blur/exposure/low-light detection
I08 duplicate & near-duplicate retrieval
I09 remediation photo registration & sensitive-area masking
I10 real-device OCR evaluation & failure-sample tool

## J — professional reports & file delivery (20)

J01 audit offline PDF real state
J02 pure-Swift report data & layout core
J03 Apple-native PDF render source
J04 Site Inspection Report
J05 Daily Site Report
J06 Defect Report
J07 Before/After Report
J08 Measurement Report
J09 Equipment Acceptance Report
J10 A4 & US Letter
J11 TOC, page numbers, cross-page layout
J12 photo orientation/crop/scale
J13 annotation images, remediation compare, measurement results
J14 logo, report number, branding
J15 PDFKit preview & share source
J16 real Swift ZIP artifact independent verification
J17 ZIP64 & streaming export
J18 evpack/2.0 manifest & W018 independent verification
J19 100/500/1000-photo report stress tests
J20 report cancel, disk-full, failure cleanup, file integrity tests

## K — product UI & interaction (15)

K01 Field Pro unified design system
K02 Shoot home
K03 Jobs home
K04 Report home
K05 Setup home
K06 camera pro toolbar
K07 project archive/restore interaction
K08 photo detail & evidence state
K09 photo filter & batch operations
K10 annotation editor
K11 before/after compare
K12 measurement UI
K13 report preview & export progress
K14 English, dark/light, dynamic type, accessibility
K15 empty/loading/error/offline/permission states

## L — performance & reliability (15)

L01 100k-record DB test
L02 10k-photo index & paging
L03 large-scale project search & filter
L04 thumbnail cache
L05 large-image memory budget
L06 continuous capture & queue backpressure
L07 bulk report export
L08 ZIP64 streaming export
L09 DB lock & concurrent transactions
L10 process kill & recovery
L11 disk full & file corruption
L12 long offline & network failure
L13 abnormal images, evidence pack, path safety
L14 API auth, data isolation, dependency security
L15 long mixed-business stability

## M — commercialization & overseas release prep (10)

M01 StoreKit2Adapter source & call-graph audit
M02 PurchaseStore interface & cross-platform tests
M03 verified-only entitlement mapping
M04 purchase cancel/pending/failure/unknown outcomes
M05 restore, refund, entitlement-change candidates
M06 offline entitlement cache & exception handling
M07 PlanSettingsView real entitlement display
M08 English privacy policy & permission copy
M09 App Store English listing, keywords, screenshot specs
M10 post-approval signing/capability/TestFlight/release checklist

## N — automated testing & final delivery (10)

N01 Python full regression
N02 Windows Swift full regression
N03 real SQLite, HTTP, ZIP artifact verification
N04 core-business XCUITest source
N05 Swift concurrency & Apple API static audit
N06 pbxproj / Package deps / target membership checks
N07 Mac one-command Debug/Release & simulator scripts
N08 post-approval in-place install & device acceptance script
N09 clean clone, SBOM, dependency check, quality gates
N10 freeze WINDOWS-PRODUCT-MARATHON-RC2 source candidate

## Execution order

Phase 1: A, C, B, F — close the 76 IP history, real DB, projects/photos,
         sync. Phase 2: D, E, J — trusted capture, evidence, offline
         reports. Phase 3: G, H, I, K. Phase 4: M. L & N run throughout.

## State discipline

SOURCE_IMPLEMENTED / DESKTOP_VERIFIED / STATIC_VERIFIED / XCODE_PENDING /
SIMULATOR_PENDING / DEVICE_PENDING / ACCOUNT_PENDING / REVIEW_REQUIRED /
BLOCKED. A mount PASS is never a feature verification; a static check is
never a compile; the pending account never blocks offline-first work.

## Deliverables (final)

- docs/management/windows/PRODUCT-MARATHON-02-QUEUE.md (this file)
- docs/management/windows/PRODUCT-MARATHON-02-STATUS.json
- WORKCAM-PRODUCT-MARATHON-02-REPORT.md
- WORKCAM-APPLE-ACCOUNT-PENDING-CHECKLIST.md
- WORKCAM-MAC-FINAL-ACCEPTANCE.md
- handoff/mac-ready/integration-manifest.json + mac-product-intake.sh
