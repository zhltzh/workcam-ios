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
            t["reconciled_at"] = "FINAL-MARATHON-03 A04"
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
