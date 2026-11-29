#!/usr/bin/env python
"""FINAL-OFFENSIVE-01 A02: the unique CAPABILITY registry.

Deduplicates across marathon task ids: one row per real
capability, each citing its strongest evidence. A capability that
appears in TM-04 AND TM-06 (inherited) collapses to ONE row.

Run from backend/: python tools/gen_capability_registry.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LEDGER = REPO / "docs" / "management" / "windows" / \
    "TM-RECONCILED-LEDGER.json"
OUT = REPO / "docs" / "management" / "windows" / \
    "CAPABILITY-REGISTRY.json"

# The capability map: name -> (description, evidence citations,
# final state in the FINAL vocabulary)
CAPABILITIES: list[dict] = [
    {"capability": "evidence_signature_v1_v1_1",
     "description": "stable evidence signing + verification over "
                    "the v1/v1.1 canonical payloads",
     "evidence": ["app/services/signature.py + serialization.py",
                  "signature suites in full pytest",
                  "C01 tamper audit (16)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "evidence_protocol_v2_candidate",
     "description": "WorkCam-Sig-v2-CANDIDATE: signs gps source, "
                    "fix time, missing-reason, trust label, "
                    "capture session (the C01 gaps)",
     "evidence": ["candidate.py (34 tests)",
                  "gateway.py (10)",
                  "signing.py + cross-language vectors",
                  "review package: final-b10 doc"],
     "state": "REVIEW_REQUIRED"},
    {"capability": "cross_language_signature",
     "description": "Python<->OpenSSL-binary<->Swift signature "
                    "matrix over the v2 canonical bytes",
     "evidence": ["IS02 suite (6) + reverse arm (4)",
                  "swift CrossLanguageSignatureTests (3)",
                  "OpenSSL 3.5.7 binary both directions"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "merkle_checkpoint_substrate",
     "description": "RFC-6962-flavored inclusion proofs + chain "
                    "head/tail/missing-record checkpoints",
     "evidence": ["merkle.py suite (14)"],
     "state": "EXPERIMENTAL"},
    {"capability": "capture_context",
     "description": "versioned capture-context/1 with location "
                    "present|missing-with-reason + burst isolation",
     "evidence": ["swift CaptureContextTests (10) + vectors (3)",
                  "python parity (7)", "16 shared vectors"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "location_snapshot_freshness",
     "description": "fix-time pinning + fresh/acceptable/stale "
                    "ladder (advisory-only)",
     "evidence": ["LocationSnapshotPolicy + burst monotone cases"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "time_anchor_server",
     "description": "server-signed time anchors (W003 service)",
     "evidence": ["app/services/time_anchor.py + api routes",
                  "anchor suites in full pytest"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "time_uncertainty_intervals",
     "description": "NTP-symmetric RTT math; receipts carry "
                    "intervals, never points; offline drift "
                    "widening",
     "evidence": ["techlab/time_interval/interval.py (16)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "clock_integrity",
     "description": "rollback/jump detection on the monotonic "
                    "lattice; degraded wall + explicit re-anchor",
     "evidence": ["clock_integrity.py (14)",
                  "Mac KEY-03 ClockObservation semantics match"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "timezone_dst_isolation",
     "description": "instants as the only comparison currency",
     "evidence": ["swift TimezoneIsolationTests (8)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "location_jump_advisories",
     "description": "haversine + speed plausibility verdicts",
     "evidence": ["location_jumps.py (13)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "device_identity_lifecycle",
     "description": "enroll/rotate/revoke/suspend/resume with "
                    "challenge-response (W009)",
     "evidence": ["device_identity suites in full pytest"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "app_attest_server_prep",
     "description": "challenge/complete/assertion/state endpoints "
                    "+ the honest vocabulary (server_checks_passed "
                    "only)",
     "evidence": ["app_attest.py (15) + attest.py HTTP (11)",
                  "v16 migration", "D04 Apple-protocol check doc"],
     "state": "MAC_INTEGRATION_PENDING"},
    {"capability": "attestation_display_model",
     "description": "seven-claim separated honest display "
                    "(Swift mirror of the server vocabulary)",
     "evidence": ["AttestationDisplayTests (7)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "offline_sync_core",
     "description": "outbox engine, four conflict decisions, "
                    "HTTP recovery table, UUID maps, lifecycle "
                    "semantics, atomic cursors",
     "evidence": ["OutboxRule 7", "FieldDiff 8",
                  "ConflictResolution 7", "SyncRecovery 9",
                  "SyncBookkeeping 14", "B15 SDK doc"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "sync_conflict_convergence",
     "description": "real-backend multi-session convergence: "
                    "exactly-one-applies, typed losers, "
                    "cross-owner isolation",
     "evidence": ["B13 multiclient (7, twice)",
                  "F04/F05/F07 suites"],
     "state": "LIVE_HTTP_VERIFIED"},
    {"capability": "chunked_upload_resume",
     "description": "resumable sessions, duplicate chunks, "
                    "out-of-order, restart survival",
     "evidence": ["TM91 weak-network (7)", "TM35 suites"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "storage_atomicity_recovery",
     "description": "per-op atomicity + midflight crash states + "
                    "originals byte-intact through recovery",
     "evidence": ["F02/F03 midflight (4)",
                  "TM32 crash recovery (14)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "business_rules_engine",
     "description": "checklists, conditional fields, required "
                    "evidence (gate-bypass defects fixed), issue "
                    "lifecycle, B/P/A roles",
     "evidence": ["b01-b11 suites", "D04 matrix (gate fixes)",
                  "role matrix (5)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "location_hierarchy_model",
     "description": "area/floor/room/spot with segment-aligned "
                    "prefix matching (dual-language)",
     "evidence": ["LocationModelTests 11 + parity 12"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "business_e2e_loops",
     "description": "four closed business scenarios over the real "
                    "backend (inspection/defect-BPA/equipment/"
                    "offline-conflict-export)",
     "evidence": ["IS22-25 e2e (4, twice)"],
     "state": "LIVE_HTTP_VERIFIED"},
    {"capability": "report_generation",
     "description": "six report types, A4/Letter, complex "
                    "pagination, branding, evidence refs",
     "evidence": ["report family suites",
                  "IS26: 12 real PDFs + digest sidecars"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "evidence_zip_v2",
     "description": "ZIP V2 manifest + ZIP64 streaming + tamper "
                    "detection",
     "evidence": ["evpack_v2 (11)", "streaming (8)",
                  "IS26 zip cases"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "w018_verifier",
     "description": "standalone web verifier (real browser run "
                    "historically) + the gateway lane",
     "evidence": ["web_verifier (4)", "gateway suite"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "geometry_measurement",
     "description": "distances/angles/polygons/planes/volumes "
                    "with golden vectors (Swift+Python)",
     "evidence": ["tm_geometry_core suites",
                  "GeometryGoldenVectorTests",
                  "tm88 vectors"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "lidar_calibration_statistics",
     "description": "per-mode bias/RMSE/repeatability/outliers/CI95 "
                    "+ CSV import + template + auto report",
     "evidence": ["calibration suite (15, twice)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "advanced_volume_flatness",
     "description": "volume PoC (assumption-labeled) + flatness "
                    "(not started - honest)",
     "evidence": ["volume suite (EXPERIMENTAL labels)"],
     "state": "EXPERIMENTAL"},
    {"capability": "image_quality_duplicates",
     "description": "blur/exposure/contrast advisories + "
                    "perceptual-hash candidates (never auto-delete)",
     "evidence": ["photo_quality suite (15 subset)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "registration_candidate",
     "description": "phase-correlation + NCC PoC with named "
                    "refusals; manual-align session model",
     "evidence": ["registration suite (19)",
                  "CompareLogicTests (9)"],
     "state": "EXPERIMENTAL"},
    {"capability": "ocr_candidate",
     "description": "OCR contract + human-confirmation machine + "
                    "108 synthetic samples (recognition = Mac "
                    "device pass)",
     "evidence": ["OCRContractTests (9)", "parity (11)"],
     "state": "DEVICE_PENDING"},
    {"capability": "privacy_redaction",
     "description": "derivative-only redaction, originals intact",
     "evidence": ["privacy suite (9)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "entitlements_grace",
     "description": "Free/Pro/Team matrix + offline grace + "
                    "StoreKit seam",
     "evidence": ["EntitlementsTests (11)",
                  "StoreAdapterTests (9)"],
     "state": "REVIEW_REQUIRED"},
    {"capability": "data_portability",
     "description": "export manifest + two-phase deletion (engine "
                    "never executes)",
     "evidence": ["DataPortabilityTests (11)"],
     "state": "DESKTOP_VERIFIED"},
    {"capability": "enterprise_reserve",
     "description": "roles/invitations/audit/sharing/tenant "
                    "isolation (quarantined target)",
     "evidence": ["EnterpriseReserve suites (37)"],
     "state": "EXPERIMENTAL"},
    {"capability": "c2pa_tsa_longterm",
     "description": "isolated PoCs: C2PA, RFC3161 TSA, long-term "
                    "signatures",
     "evidence": ["tsa (7)", "long_term (14)", "c2pa-poc"],
     "state": "EXPERIMENTAL"},
    {"capability": "docker_deploy",
     "description": "Dockerfile/compose authored, never built",
     "evidence": ["W027 files"],
     "state": "BLOCKED"},
    {"capability": "mac_one_command_intake",
     "description": "4-step runner (bootstrap->pytest->swift test->"
                    "live contract)",
     "evidence": ["mac-intake-onecommand.sh"],
     "state": "MAC_INTEGRATION_PENDING"},
]


def main() -> int:
    ledger = json.loads(LEDGER.read_text(encoding="utf-8"))
    doc = {
        "generated_on": "2026-11-29",
        "source_ledger": f"{len(ledger['ledger'])} rows, "
                         f"{ledger['integrity']['duplicate_ids']} "
                         f"duplicates",
        "capability_count": len(CAPABILITIES),
        "note": ("One row per CAPABILITY (deduplicated across "
                 "marathon task ids). States use the FINAL "
                 "vocabulary. Evidence cites the strongest proof "
                 "for each."),
        "capabilities": CAPABILITIES,
    }
    OUT.write_text(json.dumps(doc, indent=1, ensure_ascii=False)
                   + "\n", encoding="utf-8")
    counts: dict[str, int] = {}
    for c in CAPABILITIES:
        counts[c["state"]] = counts.get(c["state"], 0) + 1
    print(f"registry -> {OUT} ({len(CAPABILITIES)} capabilities)")
    print("states:", counts)
    return 0


if __name__ == "__main__":
    sys.exit(main())
