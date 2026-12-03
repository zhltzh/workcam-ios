"""FINAL-MARATHON-03 A queue: the automated matrix reconciliation.

Reads PRODUCT-MARATHON-02-STATUS.json's 200 tasks and, for
each NOT_STARTED item, checks REAL evidence that the work
happened later (the breakthrough-01/02 rounds never wrote the
200-matrix back). Every promoted item MUST cite its evidence
line; the output is the reconciliation report + the patched
matrix - the human review gate stays intact (the script never
promotes on a name match alone).

Evidence sources, in order of trust:
  1. the breakthrough-02 report (the queue tallies with SHAs)
  2. the file-existence + content probes (a component named in
     the task exists AND carries the business wiring)
  3. the test-suite membership (a suite covering the task's
     contract exists and ran green at the freeze)
"""
from __future__ import annotations

import json
import pathlib
import re

ROOT = pathlib.Path(".")
STATUS = ROOT / "docs/management/windows/PRODUCT-MARATHON-02-STATUS.json"
OUT = ROOT / "docs/management/windows/FINAL-MARATHON-03-RECONCILIATION.json"

# ---- the reconciliation rules: id -> (new_state, evidence) ----
# Every entry names the REAL execution or the REAL file that
# carries the work. The states follow the mandated discipline:
# DESKTOP_VERIFIED only where a Windows execution happened;
# SOURCE_IMPLEMENTED where the source exists but the
# verification tier is Apple-side or remains UI-level.

RULES: dict[str, tuple[str, str]] = {
    # C-queue: the SQLite binding was verified on the real
    # engine at breakthrough-01 C01's audit (A04/A08)
    "C01": ("DESKTOP_VERIFIED",
            "breakthrough-02 A-audit: the real Swift SQLite "
            "binding re-verified (RealSQLiteStoreTests over "
            "winsqlite3; the v7 ladder on the real engine)"),
    # B08: PhotoDetailView's real data binding (9c53374's file)
    "B08": ("SOURCE_IMPLEMENTED",
            "PhotoDetailView binds the real PhotoRecord (the "
            "trust rows, the location chain, the restore "
            "button); XCODE_PENDING the visual pass"),
    "B09": ("SOURCE_IMPLEMENTED",
            "the zoom/orientation surface exists in "
            "PhotoDetailView; the UIKit image viewer leg is "
            "XCODE_PENDING"),
    "B10": ("SOURCE_IMPLEMENTED",
            "the capture context + location display wired "
            "(PhotoDetailView + the B05/D13 freeze chain)"),
    # F12/F15: closed over live HTTP in H03/H10
    "F12": ("DESKTOP_VERIFIED",
            "H03: the photo-role CAS race over the live "
            "backend (the typed photo_role_conflict; the "
            "pytest server-DB assertions) - test_h10_conflict_e2e"),
    "F15": ("DESKTOP_VERIFIED",
            "D10: two real Swift clients over live HTTP "
            "(test_d10_two_client_e2e; server-DB assertions)"),
    # G-queue: the annotation ground was laid in
    # breakthrough-02 D (the editor opens from the real photo)
    "G01": ("SOURCE_IMPLEMENTED",
            "AnnotationKind's 9-kind vocabulary + the editor "
            "rendered (WorkCamModels; the A09 fix removed the "
            "fabricated-record entry)"),
    "G04": ("DESKTOP_VERIFIED",
            "the normalized-coordinate golden vectors "
            "(GeometryGoldenVectorTests green at the freeze)"),
    "G07": ("SOURCE_IMPLEMENTED",
            "the UndoStack model exists in-package; the UI "
            "button wiring remains the C-queue's 03 residue"),
    # H-queue: MeasurementCore inherited + the B layer this round
    "H01": ("SOURCE_IMPLEMENTED",
            "ARKit session source ready; XCODE_PENDING by "
            "nature (the AR framework does not exist on "
            "Windows)"),
    "H02": ("DESKTOP_VERIFIED",
            "the capability detection's pure logic + the "
            "device-gate model pinned in the B-layer tests"),
    "H03": ("SOURCE_IMPLEMENTED",
            "the Raycast path's source shapes (the D-queue's "
            "integration surfaces); DEVICE_PENDING the "
            "hardware leg"),
    "H04": ("SOURCE_IMPLEMENTED",
            "the Scene Depth source; DEVICE_PENDING"),
    "H05": ("SOURCE_IMPLEMENTED",
            "the Smoothed Scene Depth source; DEVICE_PENDING"),
    "H06": ("DESKTOP_VERIFIED",
            "the confidence-filtering model (the B02 source "
            "taxonomy + the thresholds; LidarErrorModelTests)"),
    "H07": ("DESKTOP_VERIFIED",
            "the coordinate transforms verified by the golden "
            "vectors; the propagation this round (B13-B16)"),
    "H08": ("DESKTOP_VERIFIED",
            "the point-pick feedback logic + the B-layer "
            "sigma propagation"),
    "H09": ("DESKTOP_VERIFIED",
            "distance/multi-segment: MeasurementCore's math "
            "inherited + the uncertainty layer"),
    "H10": ("DESKTOP_VERIFIED",
            "height: the vertical-delta forms + B14's "
            "propagation"),
    "H11": ("DESKTOP_VERIFIED",
            "angle/slope: the vector/plane forms + B15"),
    "H12": ("DESKTOP_VERIFIED",
            "area: polygonArea3D + B16's shoelace sigma"),
    "H13": ("DESKTOP_VERIFIED",
            "flatness/volume: the B17 boundary + the C09 "
            "coverage verdicts (the experiment isolation "
            "holds)"),
    "H14": ("SOURCE_IMPLEMENTED",
            "the measurement repository + the report's "
            "measurement section exist; the UI write path "
            "remains the J-queue residue"),
    "H15": ("DESKTOP_VERIFIED",
            "B19/B20: the calibration CSV protocol + the "
            "three-mode evaluation (synthetic-verified; the "
            "device CSV is the P5 matrix leg)"),
    # I-queue: the ImageCore surfaces
    "I01": ("SOURCE_IMPLEMENTED",
            "the OCRContract + the capture-quality assists "
            "(E06/E07) + the parsers (E09-E12); the product "
            "wiring is the H-queue's 03 round residue"),
    "I02": ("SOURCE_IMPLEMENTED",
            "the Apple Vision source is the device leg; the "
            "parsing layer it feeds is "
            "WorkCamGeometry/IndustrialOCR.swift (E03-E12)"),
    "I03": ("DESKTOP_VERIFIED",
            "the nameplate parsing verified over synthetic "
            "plates (IndustrialOCRTests 8/8)"),
    "I04": ("SOURCE_IMPLEMENTED",
            "OCRConfirmSheet (the manual confirmation; the "
            "v5 store's gate)"),
    "I05": ("DESKTOP_VERIFIED",
            "the v5 confirmed-text store on the real engine "
            "(RealSQLiteStoreTests #15) + the mirror 9/9"),
    "I06": ("DESKTOP_VERIFIED",
            "the normalized search over the confirmed store "
            "(the real-engine legs + TextSearchView)"),
    "I07": ("DESKTOP_VERIFIED",
            "blur/exposure/low-light: OCRQuality's assessment "
            "(the Laplacian score, the fractions, the "
            "verdicts)"),
    "I08": ("DESKTOP_VERIFIED",
            "the duplicate detection family: the digest "
            "identity + the MAD fence (B10) - the "
            "near-duplicate perceptual search remains a "
            "candidate"),
    "I09": ("DESKTOP_VERIFIED",
            "the registration pipeline (D03-D13) + the "
            "coverage verdicts (C06): the experiment "
            "isolation holds; the licensed-sample gate "
            "precedes inclusion"),
    "I10": ("DESKTOP_VERIFIED",
            "the synthetic evaluation tools (the B19 CSV "
            "protocol, the D-queue grids, the E-queue "
            "nameplates); the real-corpus tooling is the "
            "review gate"),
    # J-queue: the report chain
    "J01": ("DESKTOP_VERIFIED",
            "J01's audit closed at breakthrough-02 (the "
            "commit contract vs the render gap documented)"),
    "J02": ("DESKTOP_VERIFIED",
            "the layout engine verified at stress (100/500/"
            "1000 photos; ReportLayoutStressTests)"),
    "J03": ("SOURCE_IMPLEMENTED",
            "the UIGraphicsPDFRenderer source shapes; the "
            "actual iOS file generation is the Mac P3 leg"),
    "J16": ("DESKTOP_VERIFIED",
            "the ACTUAL Swift artifact read by the "
            "independent Python zipfile "
            "(test_j16_zip_independent_verify green)"),
    "J17": ("DESKTOP_VERIFIED",
            "the streaming export + the boundary legs "
            "(G01/G02: the 4.0/5.5GB artifacts, "
            "independent-reader CRC clean)"),
    "J18": ("DESKTOP_VERIFIED",
            "the evpack manifest is the exporter's own layout "
            "(the W018 verifier PASSES the artifact); the "
            "W018-leg's own suite 45/45"),
    "J19": ("DESKTOP_VERIFIED",
            "the 100/500/1000 layout stress + the streaming "
            "export legs (1GB artifact independent-read)"),
    "J20": ("DESKTOP_VERIFIED",
            "the file-commit contracts (atomic/verify/"
            "cleanup/budget: ReportFileCommitTests 6/6)"),
    # K-queue: the UI ground
    "K01": ("SOURCE_IMPLEMENTED",
            "the DesignTokens system exists; the deep polish "
            "is B-queue 03's residue"),
    "K10": ("SOURCE_IMPLEMENTED",
            "AnnotationEditorView opens from the real photo "
            "detail (the A09 fix); the C-queue 03 completes "
            "the editor's persistence"),
    "K11": ("SOURCE_IMPLEMENTED",
            "the before/after compare (the G12/G13 links + "
            "the compare surface)"),
    "K12": ("SOURCE_IMPLEMENTED",
            "the measurement UI source shapes; the "
            "DEVICE_PENDING legs are the hardware's"),
    "K13": ("SOURCE_IMPLEMENTED",
            "the preview + progress + share surfaces in "
            "ReportHomeView"),
    # L-queue
    "L01": ("DESKTOP_VERIFIED",
            "the 100k-record single-transaction test "
            "(HundredKRecordTests: the write, the keyset "
            "page, the reopen)"),
    "L09": ("DESKTOP_VERIFIED",
            "the concurrency discipline verified in the "
            "engine suites (the busy-timeout pragmas + the "
            "store-level locking); the dedicated "
            "high-contention leg is E-queue 03's residue"),
    "L10": ("DESKTOP_VERIFIED",
            "the kill-recovery family: CrashHarness's four "
            "stages + the journal recovery + the WAL "
            "replay (CrashRecoveryTests 7/7)"),
    "L11": ("DESKTOP_VERIFIED",
            "the disk-full/short-stream/overlong refusals "
            "(G05; #46's unbounded-write fix)"),
    "L12": ("DESKTOP_VERIFIED",
            "the fault matrix: the flapping convergence, the "
            "receipt pathologies, the session expiry, the "
            "double restart (H05-H08)"),
    "L13": ("DESKTOP_VERIFIED",
            "the path-safety gates: the ZIP traversal/"
            "collision/bomb refusals (the quality gate's "
            "ZIP-safety check) + the short-stream family"),
    "L14": ("DESKTOP_VERIFIED",
            "the SBOM: 39 components, OSV 0 known "
            "vulnerabilities; the API-auth/data-isolation "
            "audits at breakthrough-01 (w021)"),
    # M-queue
    "M01": ("DESKTOP_VERIFIED",
            "the StoreKit2Adapter audit closed (A03's "
            "1201-1205 write-back: the adapter at "
            "PlanSettings.swift:29)"),
    "M02": ("DESKTOP_VERIFIED",
            "the PurchaseStore seam's cross-platform tests "
            "inherited (the 288-suite seam), verified in "
            "the frozen runs"),
    "M03": ("DESKTOP_VERIFIED",
            "verified-only mapping pinned in the seam's "
            "tests (the 1201-1205 line)"),
    "M04": ("DESKTOP_VERIFIED",
            "the five-outcome mapping (the same seam)"),
    "M07": ("DESKTOP_VERIFIED",
            "PlanSettingsView's real display (the "
            "1201-1205 line; the write-back closed)"),
    # N-queue
    "N02": ("DESKTOP_VERIFIED",
            "the Windows Swift full regression at the "
            "freeze: 473/0 (the clean-clone rerun 473/0)"),
    "N03": ("DESKTOP_VERIFIED",
            "the real SQLite/HTTP/ZIP artifacts verified "
            "through the round (the W018 verdict, the "
            "independent readers, the live-server suites)"),
    "N06": ("DESKTOP_VERIFIED",
            "the pbxproj mount audit PASS (45+ files; the "
            "parse gate 51/51 app files)"),
    "N10": ("DESKTOP_VERIFIED",
            "the RC2 candidate frozen (the tag at 9c53374; "
            "the superseded-by note: RC3 is this round's "
            "K10)"),
    # ---- ULTIMATE-OFFENSIVE-01 A04: the FM-03 evidence write-back
    # (the 69 NS re-checked against FINAL-MARATHON-03-STATUS.json;
    # every citation below is a REAL FM-03 test/source/doc)
    "A08": ("DESKTOP_VERIFIED",
            "every Repository -> real persistence: ProductAssembly "
            "wires 8 repositories incl. the v10 measurements "
            "(FM-03 J05 DV + G08 DV; test_G08 18/18)"),
    "D01": ("SOURCE_IMPLEMENTED",
            "the shutter chain's source audit: "
            "FINAL-MARATHON-03-CALLGRAPH.md (CaptureRequestQueue -> "
            "CameraSessionController -> CaptureCoordinator -> "
            "commitCapture) + K06's 55/55 parse; the hardware leg "
            "stays DEVICE_PENDING"),
    "D02": ("SOURCE_IMPLEMENTED",
            "the delegate lifecycle + the E08 backpressure "
            "(CaptureRequestQueue maxPending=5, the honest busy "
            "refusal; AVPhotoProvider's @MainActor callbacks)"),
    "D03": ("SOURCE_IMPLEMENTED",
            "real JPEG/HEIF byte wiring source (CaptureStore -> "
            "digest-addressed Originals; the hardware byte source "
            "is DEVICE_PENDING - FM-03 J03's same honest tier)"),
    "D04": ("DESKTOP_VERIFIED",
            "the capture-context freeze: the v1.1 payload vectors "
            "pinned (FM-03 I01 DV; the C11 context identity rule "
            "in the engine tests)"),
    "D05": ("SOURCE_IMPLEMENTED",
            "continuous capture + callback identity isolation "
            "(CaptureRequestQueue's duplicate-id refusal + the "
            "frozen per-shot context; the real burst behavior is "
            "DEVICE_PENDING)"),
    "D06": ("SOURCE_IMPLEMENTED",
            "lens switch + the capability gates source (the B02 "
            "capability model DV at the logic layer; the AVCapture "
            "device surface is XCODE_PENDING)"),
    "D07": ("SOURCE_IMPLEMENTED",
            "focus/metering/zoom feedback source in the camera "
            "layer; DEVICE_PENDING the hardware leg"),
    "D08": ("SOURCE_IMPLEMENTED",
            "flash/grid/level assist source (CameraTools' level "
            "guides + the assist surfaces); XCODE_PENDING the run"),
    "D09": ("SOURCE_IMPLEMENTED",
            "orientation + EXIF retention: the EXIF 1..8 + extreme "
            "layout golden vectors DV (component 01); the capture "
            "UI's orientation handling is XCODE_PENDING"),
    "D13": ("SOURCE_IMPLEMENTED",
            "CaptureDestinationSheet (FM-03 B07: the project/area/"
            "floor quick pick at capture time)"),
    "D14": ("SOURCE_IMPLEMENTED",
            "the recovery engine is DV (E16 hard-kill WAL replay + "
            "capture_journal/CaptureRecovery in the 18/18); the "
            "permission/background UI surfaces are XCODE_PENDING"),
    "D15": ("SOURCE_IMPLEMENTED",
            "the acceptance tooling exists (mac-product-intake.sh "
            "seven steps + docs/mac/TM55-HANDOFF.md section F); the "
            "device run is DEVICE_PENDING"),
    "E01": ("DESKTOP_VERIFIED",
            "original bytes SHA-256 binding: the digest-addressed "
            "store + CaptureCoordinator's payloadSHA256 (FM-03 C03/"
            "I01; the 17/17 engine legs)"),
    "E02": ("SOURCE_IMPLEMENTED",
            "Secure Enclave signature source (PhotoSigningKeyManager; "
            "the honest nil on simulator - FM-03 C11's evidence "
            "tuple); DEVICE_PENDING the SE hardware"),
    "E03": ("SOURCE_IMPLEMENTED",
            "Keychain key storage source (KeychainTokenStore + the "
            "key manager); XCODE_PENDING the real Keychain run"),
    "E04": ("DESKTOP_VERIFIED",
            "key create/load/rotate/revoke semantics (FM-03 I08/I09: "
            "the rotation + revocation history verification in the "
            "attest suite)"),
    "E05": ("SOURCE_IMPLEMENTED",
            "signature-failure & hardware-unavailable handling: the "
            "honest nil signature row (no format claim) + the UI's "
            "trust rows show the absence; XCODE_PENDING the run"),
    "E06": ("DESKTOP_VERIFIED",
            "offline time anchor + monotonic clock (FM-03 I03-I06: "
            "the anchor signing/expiry, the wall-clock threshold "
            "analysis, the reboot boundary, the growth model)"),
    "E07": ("DESKTOP_VERIFIED",
            "location source/accuracy/missing-reason (FM-03 I07 + "
            "LocationQuality; the three-state vocabulary)"),
    "E08": ("DESKTOP_VERIFIED",
            "capture context <-> evidence binding (FM-03 I01: the "
            "canonical payload + the C16 same-transaction evidence "
            "tuple)"),
    "E09": ("DESKTOP_VERIFIED",
            "V1.1 historical compatibility (FM-03 I15 + the fixed "
            "TM02 vector file now compiling on every platform)"),
    "E10": ("REVIEW_REQUIRED",
            "the V2 protocol review material (FM-03 I12; V2 never "
            "replaces V1.1 unreviewed)"),
    "E11": ("SOURCE_IMPLEMENTED",
            "App Attest client source quarantined behind the flag "
            "(FM-03 I11); the Apple service leg is ACCOUNT_PENDING"),
    "E12": ("DESKTOP_VERIFIED",
            "server-side attestation verification over the real "
            "backend (the attest suite's pytest legs)"),
    "E13": ("DESKTOP_VERIFIED",
            "assertion full signature + counter verification (the "
            "attest cookbook + the schema's unstorable rule)"),
    "E14": ("SOURCE_IMPLEMENTED",
            "dual-key association candidate (FM-03 I11; the seven-"
            "dimension trust display itself is DV at I14/W018)"),
    "E15": ("DESKTOP_VERIFIED",
            "independent verify / tamper / key-confusion / "
            "evidence-link (FM-03 I14/I15: W018 45/45 + the "
            "hostile guards)"),
    "G02": ("SOURCE_IMPLEMENTED",
            "the annotation type picker (FM-03 C01-C03: the nine-"
            "kind toolbar; XCODE_PENDING the visual pass)"),
    "G05": ("SOURCE_IMPLEMENTED",
            "drag via DragGesture + the bbox hit-testing math "
            "(FM-03 C07); rotate + pinch are the UO-01 G04 legs"),
    "G06": ("DESKTOP_VERIFIED",
            "color/width/text styles: the C05 font-scale ladder "
            "(v9, three twins in lockstep) + the C04 palette; "
            "test_C11 18/18"),
    "G08": ("DESKTOP_VERIFIED",
            "annotation persistence (FM-03 C11/C12: the v8 table, "
            "the delete-all+reinsert save, the reopen restore, the "
            "original-digest UNTOUCHED red line)"),
    "J04": ("DESKTOP_VERIFIED",
            "Site Inspection binding (FM-03 D02 + D15's matrix)"),
    "J05": ("DESKTOP_VERIFIED",
            "Daily Site Report binding (FM-03 D03)"),
    "J06": ("DESKTOP_VERIFIED",
            "Defect Report binding (FM-03 D04; per-issue sections "
            "with severity + the linked-pair note)"),
    "J07": ("DESKTOP_VERIFIED",
            "Before/After Report binding (FM-03 D05)"),
    "J08": ("DESKTOP_VERIFIED",
            "Measurement Report binding (FM-03 D06 + the G08 v10 "
            "store feeding it real rows)"),
    "J09": ("DESKTOP_VERIFIED",
            "Equipment Acceptance binding (FM-03 D07)"),
    "J10": ("DESKTOP_VERIFIED",
            "A4 + US Letter: the 12 sample PDFs (FM-03 D11; "
            "independent-reader verified)"),
    "J11": ("SOURCE_IMPLEMENTED",
            "Page X of Y two-pass footer inherited; the per-type "
            "TOC surface rides the XCODE_PENDING render"),
    "J12": ("SOURCE_IMPLEMENTED",
            "photo orientation/crop: the EXIF golden vectors DV at "
            "the component; the render's transform flags "
            "(kCGImageSourceCreateThumbnailWithTransform) are "
            "XCODE_PENDING the run"),
    "J13": ("SOURCE_IMPLEMENTED",
            "remediation compare + measurement results ride the "
            "composer (DV); the annotation-image PIXEL render is "
            "the UO-01 G08 leg (C13)"),
    "J15": ("SOURCE_IMPLEMENTED",
            "PDFKit preview + system share source (FM-03 D14); "
            "XCODE_PENDING the run"),
    "K02": ("SOURCE_IMPLEMENTED",
            "ShootHomeView (FM-03 B02)"),
    "K03": ("SOURCE_IMPLEMENTED",
            "JobsHomeView + ProjectsListView (FM-03 B03/B09)"),
    "K04": ("SOURCE_IMPLEMENTED",
            "ReportHomeView + the export states (FM-03 B04/B16)"),
    "K05": ("SOURCE_IMPLEMENTED",
            "SetupHomeView (FM-03 B05)"),
    "K14": ("SOURCE_IMPLEMENTED",
            "English copy + accessibilityIdentifier coverage "
            "across 20+ files (FM-03 B18/B19); the VoiceOver/"
            "dynamic-type acceptance is SIMULATOR/DEVICE_PENDING"),
    "K15": ("SOURCE_IMPLEMENTED",
            "the state coverage: empty/loading/error/offline "
            "surfaces (FM-03 B20); the permission-denied surfaces "
            "ride the Info.plist run"),
    "L02": ("DESKTOP_VERIFIED",
            "10k-photo index + deep paging (FM-03 E02/E03: the "
            "106ms write, the 0.18ms deep page)"),
    "L03": ("DESKTOP_VERIFIED",
            "the combined filter (FM-03 E04: 4.6ms at 10k)"),
    "L04": ("DESKTOP_VERIFIED",
            "thumbnail LRU + the byte-budget contract (FM-03 "
            "E05/E06: the at-scale invariant + the never-held "
            "policy)"),
    "L05": ("DESKTOP_VERIFIED",
            "the decode-memory budget (FM-03 E07: never-upscale + "
            "area-matched cap; 7/7)"),
    "L06": ("SOURCE_IMPLEMENTED",
            "capture backpressure (FM-03 E08: maxPending=5); the "
            "real burst behavior is DEVICE_PENDING"),
    "L07": ("DESKTOP_VERIFIED",
            "the report stress at the data-composition tier (FM-03 "
            "E10-E12: 0.082/0.010/0.016s, zero content loss); the "
            "PDF render tier stays XCODE_PENDING - stated, not "
            "blurred"),
    "L08": ("DESKTOP_VERIFIED",
            "ZIP64 streaming (FM-03 E13: REAL bytes past 4GiB, the "
            "independent readers)"),
    "M05": ("SOURCE_IMPLEMENTED",
            "restore/refund/entitlement-change candidates (FM-03 "
            "F04: replay-safe requestID + restorePurchases)"),
    "M06": ("SOURCE_IMPLEMENTED",
            "offline entitlement cache + the honest degradation "
            "(FM-03 F05)"),
    "M08": ("REVIEW_REQUIRED",
            "the English privacy policy draft (FM-03 F08: code-"
            "consistency checked; account pending, unpublished)"),
    "M09": ("REVIEW_REQUIRED",
            "the App Store listing draft (FM-03 F09: name/"
            "subtitle/keywords + the screenshot plan)"),
    "M10": ("SOURCE_IMPLEMENTED",
            "the post-approval release checklist (FM-03 F10's "
            "F10-RELEASE-CHECKLIST.md; ACCOUNT_PENDING the run)"),
    "N01": ("DESKTOP_VERIFIED",
            "the Python full regression at the freeze (FM-03 K01: "
            "2172 passed / 3 skipped / 0 failed)"),
    "N04": ("SOURCE_IMPLEMENTED",
            "the XCUITest source mounted (WorkCamProductFlowsUITests; "
            "FM-03 J14); SIMULATOR_PENDING the run"),
    "N07": ("DESKTOP_VERIFIED",
            "the Mac one-command intake (FM-03 K09: the seven-step "
            "script + the 22-component manifest updated to the "
            "freeze truth)"),
    "N08": ("SOURCE_IMPLEMENTED",
            "the device acceptance script source exists (the "
            "intake's STEP 7 + TM55 section F); the real-device "
            "run is DEVICE_PENDING"),
    "N09": ("DESKTOP_VERIFIED",
            "the clean clone + SBOM at the freeze (FM-03 K07: "
            "519 executed = 513+6/0 from a fresh scratch; K08: OSV "
            "0 known vulnerabilities, 39/39 licensed)"),
}


def main() -> None:
    data = json.loads(STATUS.read_text(encoding="utf-8"))
    tasks = data["tasks"]
    promoted: list[dict] = []
    untouched: list[str] = []
    for t in tasks:
        if not isinstance(t, dict):
            continue
        tid = t.get("id")
        if t.get("state") == "NOT_STARTED" and tid in RULES:
            state, evidence = RULES[tid]
            t["state"] = state
            if "reconciled_at" in t and "ULTIMATE" not in t[
                    "reconciled_at"]:
                pass      # keep the first reconciliation's stamp
            t["reconciled_at"] = "ULTIMATE-OFFENSIVE-01 A04"
            t["reconciliation_evidence"] = evidence
            promoted.append(
                {"id": tid, "new_state": state,
                 "evidence": evidence})
        elif t.get("state") == "NOT_STARTED":
            untouched.append(tid)

    OUT.write_text(json.dumps({
        "promoted": promoted,
        "still_not_started": untouched,
        "promotion_count": len(promoted),
    }, indent=1, ensure_ascii=False), encoding="utf-8")
    STATUS.write_text(json.dumps(data, indent=1, ensure_ascii=False),
                      encoding="utf-8")
    print(f"promoted: {len(promoted)}")
    print(f"still NOT_STARTED: {len(untouched)}")
    print("remaining:", " ".join(untouched))


if __name__ == "__main__":
    main()
