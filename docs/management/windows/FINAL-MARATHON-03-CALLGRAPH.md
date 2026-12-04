# FINAL-MARATHON-03 — J15: the formal product call graph + the five engineering-scenario acceptance matrix

> **UO-01 AMENDMENT (2026-12-04)**: the graph below gains these
> edges this round - OnboardingView before the tabs (M15);
> AnnotationEditorView's selection mode + the derivative render
> (G01/G08: save() -> DerivativeImageRenderer -> the plan);
> SetupHomeView -> BrandingSettingsView -> the v11 KV ->
> ReportHomeView's composer inputs (L13); MeasurementView ->
> CalibrationToolView -> the per-mode CSV (H19); PhotoManagement
> -> OCRConfirmSheet's Recognize section -> NameplateFlow ->
> the confirmation (J03). The five scenarios' verdicts below
> hold at the UO-01 freeze with the suite at 540/534/6/0.

Branch `dev/windows-final-marathon-03` @ `e8beb01`. This is the
closing deliverable of the J queue: the formal entry-to-persistence
call graph (every major surface), and the five engineering
scenarios with their acceptance verdicts at the Windows tier.
The verdict vocabulary is the mandated discipline: DESKTOP_VERIFIED
only where a Windows execution happened; everything Apple-side
stays XCODE_PENDING / DEVICE_PENDING - never claimed.

## 1. The formal call graph (entry -> page -> service -> verified core -> persistence)

```
WorkCamApp
 └─ AppShell (tab navigation; ContentView hosts)
     ├─ ShootHomeView -> ProfessionalCameraView
     │    ├─ CaptureDestinationSheet (project/area/floor pick)
     │    ├─ CameraSessionController (AVCapturePhotoOutput; @MainActor)
     │    │    └─ CaptureRequestQueue (E08 backpressure: maxPending=5)
     │    ├─ CameraController.savePhoto -> CaptureStore (digest-addressed)
     │    └─ CaptureCoordinator.completeCapture
     │         └─ ProductAssembly.commitCapture (ONE transaction):
     │              photos + evidence_meta + outbox (+ capture_journal
     │              recovery at boot: CaptureRecovery)
     │              [DESKTOP_VERIFIED: RealSQLiteStoreTests
     │               test_capture_commit_order_lands_together;
     │               test_mid_transaction_failure_rolls_back_everything]
     │
     ├─ JobsHomeView -> ProjectsListView (search/archive/restore)
     │    └─ ProjectDetailView (the photo grid)
     │         ├─ PhotoThumbView (B10: off-main downsampled decode
     │         │    via the E07 ImageDecodeBudget)
     │         ├─ PhotoDetailView (trust rows; the location chain)
     │         │    └─ TrustStatusView (per-claim, seven dimensions)
     │         └─ AnnotationEditorView (C11/C12/C05: the v8/v9 store)
     │              └─ SQLiteAnnotationRepository.list/save
     │                   [DESKTOP_VERIFIED: test_C11 17/17 + mirror 9/9]
     │
     ├─ MeasurementView (B15/G07: four modes; the E08-adjacent session)
     │    └─ Save -> SQLiteMeasurementRepository (G08, the v10 store)
     │         └─ ReportHomeView feeds ReportContentComposer
     │              [DESKTOP_VERIFIED: test_G08 18/18]
     │
     ├─ InspectionIssuesView -> IssueList (G13 before/after compare)
     │    └─ DefectCreateView -> ProductAssembly.commitIssue
     │         (issue row + issue_create op, ONE transaction)
     │    └─ SQLiteIssueRepository + SQLiteIssuePhotoLinkRepository
     │         [DESKTOP_VERIFIED: the real-engine suite + mirror]
     │
     ├─ ReportHomeView (B04/B16: the six types + progress states)
     │    ├─ ReportContentComposer (D02-D09/D15: REAL data binding)
     │    ├─ OfflineReportRenderer -> PDFKit (XCODE_PENDING the render)
     │    └─ EvidenceZipExporter -> WorkCamEvidence ZipWriter /
     │         StreamingZipArchive (E19's ZipEntryNamePolicy gate;
     │         ZIP64 >4GB real bytes)
     │         [DESKTOP_VERIFIED: the ZIP suites + ExportInterruption]
     │
     ├─ OCRConfirm -> SQLiteConfirmedTextRepository (H05; the
     │    confirm gate: unconfirmed text NEVER enters the index)
     │    └─ TextSearchView (H06: the REAL search)
     │         [DESKTOP_VERIFIED: the repo tests in the full suite]
     │
     ├─ SyncStatusView -> BackendSyncView -> URLSessionTransportCore
     │    ├─ OutboxEngine (drain/backoff/recoverAfterRestart)
     │    ├─ SQLiteOutboxStore + SQLiteIDMapStore (F10 bridge)
     │    └─ ConflictQueueView (the typed CAS verdicts, #41)
     │         [DESKTOP_VERIFIED: E17/E18 + the fault-injection suite]
     │
     └─ SetupHomeView
          ├─ PlanSettingsView (StoreAdapter seam; StoreKit2 on Mac)
          ├─ DeviceEnrollment, TrustStatusView
          └─ (F07 onboarding + D12 branding: the remaining source legs)
```

## 2. The five engineering scenarios

### S1. Capture a trusted photo in the field (offline)
| step | surface | tier |
|---|---|---|
| pick project/area/floor | CaptureDestinationSheet | SOURCE (XCODE_PENDING visual) |
| freeze context at the shutter | CaptureContext (v1.1 payload) | DESKTOP_VERIFIED (vectors) |
| sign | PhotoSigningKeyManager -> SE on device / nil honest | DESKTOP_VERIFIED (engine), DEVICE (SE) |
| photo + evidence + outbox in ONE transaction | commitCapture | DESKTOP_VERIFIED (18/18) |
| burst under load | CaptureRequestQueue maxPending=5 | SOURCE (DEVICE the burst behavior) |
| crash mid-capture | capture_journal + CaptureRecovery | DESKTOP_VERIFIED (E16 hard-kill) |

### S2. Review + annotate + report
grid (B10 downsampled) -> editor (v8/v9 store, undo/redo, font
scales) -> the six-type composer (D15 matrix) -> the honest PDF
render chain (XCODE_PENDING the Apple drawing). Annotation writes
NEVER touch the original digest - DESKTOP_VERIFIED (test_C11's
red line).

### S3. Defect -> remediation -> closure
DefectCreateView (one-transaction issue commit) -> IssueList's
before/progress/after links (G12/G13) -> the defect report's
per-issue sections with the linked-pair note - DESKTOP_VERIFIED at
the composer/repo tier; the photo-comparison PIXEL render is
XCODE_PENDING.

### S4. Measure and report
MeasurementView (four modes) -> Save -> the v10 store -> the
measurement report reads the REAL rows - DESKTOP_VERIFIED (G08);
the ARKit value source is DEVICE_PENDING (uncalibrated values are
labeled "geometric, not accuracy-certified" in the UI - no
precision claim).

### S5. Offline backlog sync + conflict survival
500-op backlog drains chunk-by-chunk, zero loss; the 503 restart
window backs off and finishes with duplicate-receipt idempotency;
crash residue recovers via recoverAfterRestart - DESKTOP_VERIFIED
(E17/E18). Live two-client HTTP conflict legs: DESKTOP_VERIFIED
under pytest (test_h10/d10 lineage; the Swift side skips defer to
the pytest server fixture by design).

## 3. The honest remaining NS at this SHA

C06 (multi-object selection), C13 (derivative-image pixel export),
G09 (three-mode calibration tool), H03/H10 (nameplate flow + the
real-device OCR evaluation tool), E20 (the long mixed soak - the
parallel stress branch owns the artifacts), D12/F07 (branding +
first-launch surfaces), and the K03-K08 closing gates + K10's RC3
freeze. Each is recorded in FINAL-MARATHON-03-STATUS.json with
its real status - none is silently promoted.
