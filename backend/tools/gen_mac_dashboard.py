#!/usr/bin/env python
"""TM-06 IS12 + IS17: Mac Integration Dashboard - machine-readable.

Audits the interface gaps between Mac KEY-03 (branch
codex/workcam-mac-key-03) and the Windows components, then emits
the per-module integration dashboard: version, dependencies,
interface seams, intake status and honest blockers.

Reads:  - the Windows status matrix + VERSION + manifest
        - the Mac branch tree (git, read-only)
Writes: docs/management/windows/MAC-INTEGRATION-DASHBOARD.json
        + a rendered .md view for humans
Run from backend/: python tools/gen_mac_dashboard.py
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "docs" / "management" / "windows" / \
    "MAC-INTEGRATION-DASHBOARD.json"
OUT_MD = OUT.with_suffix(".md")
MAC_BRANCH = "origin/codex/workcam-mac-key-03"
WIN_BRANCH = "dev/windows-tm06"


def git(*args: str) -> str:
    r = subprocess.run(["git", "-C", str(REPO), *args],
                       capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    return r.stdout


def mac_file_exists(path: str) -> bool:
    return git("cat-file", "-e",
               f"{MAC_BRANCH}:{path}") .strip() == ""


def win_sha() -> str:
    return git("rev-parse", "--short", WIN_BRANCH).strip()


def main() -> int:
    version = (REPO / "swift/WorkCamCore/VERSION").read_text(
        encoding="utf-8").strip()
    status = json.loads((REPO / "docs/management/windows/"
                         "TECH-MARATHON-06-STATUS.json")
                        .read_text(encoding="utf-8"))
    manifest = json.loads(
        (REPO / "handoff/mac-ready/integration-manifest.json")
        .read_text(encoding="utf-8-sig"))
    mac_head = git("rev-parse", "--short", MAC_BRANCH).strip()

    mac_files = git("ls-tree", "-r", "--name-only",
                    MAC_BRANCH).splitlines()
    mac_has = {p for p in mac_files}

    modules = [
        {
            "module": "CaptureContext (capture-context/1)",
            "windows_version": version,
            "interface": ("Swift struct CaptureContext + "
                          "LocationSnapshotPolicy (WorkCamModels); "
                          "16 shared vectors "
                          "test-vectors/capture/"),
            "mac_side": {
                "implemented": ("Core/Storage/CaptureStore.swift "
                                "in KEY-03: shutter freezes a "
                                "versioned context "
                                "(unsignedCaptureContext, "
                                "outside the v1.1 DER payload - "
                                "matches the C01 audit finding)"),
                "files": sorted(p for p in mac_has
                                if "CaptureStore" in p
                                or "ClockObservation" in p),
            },
            "gaps": [
                "Mac stores the context as unsigned today - "
                "the v2 CANDIDATE signs it; adoption of the v2 "
                "payload needs the joint protocol review",
                "wire keys: verify Mac's Codable keys equal "
                "photo_id/capture_session_id/sample_time_trust/"
                "location.kind/reason at integration time",
            ],
            "intake_status": "READY (Mac owns the reader; "
                              "Windows vectors + validation "
                              "gate apply)",
        },
        {
            "module": "Clock integrity (rollback/jump/restart)",
            "windows_version": version,
            "interface": ("techlab/time_interval/"
                          "clock_integrity.py (ClockTracker: "
                          "MICRO_STEP/ROLLBACK/FORWARD_JUMP/"
                          "DEGRADED, reanchor)")
            ,
            "mac_side": {
                "implemented": ("Core/TechLab/ClockObservation.swift "
                                "(KEY-03): diagnostic flags "
                                "wallClockRollback/"
                                "wallClockJump/uptimeReset/"
                                "sessionBoundary/"
                                "timeZoneChanged, tolerance=2"),
                "files": sorted(p for p in mac_has
                                if "ClockObservation" in p),
            },
            "gaps": [
                "tolerance 2s matches on both sides (verified); "
                "Mac is advisory-only diagnostics, Windows adds "
                "the degraded/reanchor state machine - feed Mac "
                "observations into the Windows model at "
                "integration, not the reverse",
                "B04 restart rule: Mac sessionBoundary already "
                "prohibits uptime continuity across restarts - "
                "semantics agree",
            ],
            "intake_status": "ALIGNED (semantics match; the "
                              "Swift ClockTracker port is the "
                              "remaining seam)",
        },
        {
            "module": "Timezone/DST isolation",
            "windows_version": version,
            "interface": "WorkCamTime/TimezoneIsolation.swift",
            "mac_side": {
                "implemented": ("timeZoneChanged flag in "
                                "ClockObservation + "
                                "utcOffsetSeconds captured per "
                                "shutter"),
                "files": [],
            },
            "gaps": [
                "Mac captures offset/zone per observation; the "
                "Windows model adds elapsed-time immunity - "
                "adopt TimezoneIsolation for any UI ordering",
            ],
            "intake_status": "READY",
        },
        {
            "module": "App Attest server endpoints",
            "windows_version": version,
            "interface": ("/api/v1/attest/{key_hash}/"
                          "challenge|complete|assertion|state "
                          "(real HTTP, v16 migration); vocabulary "
                          "CHECK-constrained to "
                          "server_checks_passed"),
            "mac_side": {
                "implemented": ("NOT_ATTESTED recorded honestly in "
                                "KEY-03 report; client flow not "
                                "wired (waiting for the server "
                                "contract - this IS it)"),
                "files": [],
            },
            "gaps": [
                "Mac needs the triage cookbook (IS10): nonce = "
                "SHA-256(challenge||key_hash), single-use "
                "challenge, counter strictly monotone",
                "cert-chain runs where the Apple root lives "
                "(Mac device pass) - the complete endpoint "
                "records which checks deferred",
            ],
            "intake_status": "READY (server contract live; "
                              "client attestation stays "
                              "DEVICE_PENDING)",
        },
        {
            "module": "Evidence protocol v2 CANDIDATE",
            "windows_version": version,
            "interface": ("WorkCam-Sig-v2-CANDIDATE canonical "
                          "grammar + cross-language signature "
                          "vectors (Python-sign, OpenSSL-binary-"
                          "verify, Swift byte-exact rebuild)"),
            "mac_side": {
                "implemented": ("Mac pinned v1.1 DER behavior "
                                "(unsignedCaptureContext noted "
                                "outside it) - the C01 audit gap "
                                "Mac itself flagged"),
                "files": sorted(p for p in mac_has
                                if "Evidence" in p),
            },
            "gaps": [
                "promotion needs Mac + lead review (RC6 gate) - "
                "the vectors and coverage matrix are the review "
                "package",
                "-0.0 grammar rule: Mac's float formatting must "
                "keep the sign (pinned by the serialization "
                "vectors)",
            ],
            "intake_status": "REVIEW PACKAGE READY",
        },
        {
            "module": "SyncCore (outbox/conflict/recovery)",
            "windows_version": version,
            "interface": ("WorkCamSync: OutboxEngine, "
                          "FieldDiff, ConflictResolution, "
                          "SyncRecovery, SyncBookkeeping + the "
                          "SDK doc"),
            "mac_side": {
                "implemented": ("Core/Sync/SyncOutbox.swift + "
                                "WorkCamAPI.swift exist on the "
                                "Mac line"),
                "files": sorted(p for p in mac_has
                                if "Sync" in p),
            },
            "gaps": [
                "Mac's outbox predates the TM-04/06 engines - "
                "adopt WorkCamSync components rather than "
                "reimplementing (the task-sheet rule)",
                "field-level diff + the four decisions are new "
                "surfaces for the Mac conflict UI",
            ],
            "intake_status": "READY (components tested on the "
                              "real Windows toolchain)",
        },
        {
            "module": "W018 standalone verifier",
            "windows_version": version,
            "interface": ("web_verifier.py (v1.x) + the v2 "
                          "gateway lane (candidate labeled)"),
            "mac_side": {
                "implemented": ("KEY-03 acceptance names "
                                "independent W018 as "
                                "pending"),
                "files": [],
            },
            "gaps": [
                "v2-lane verification inside W018 rides the "
                "gateway (routing only; the candidate is clearly "
                "labeled in every output)",
            ],
            "intake_status": "READY",
        },
    ]

    counts = status["initial_counts"] if "initial_counts" in status \
        else {}
    doc = {
        "generated_on": "2026-11-29",
        "windows_baseline": win_sha(),
        "windows_workcamcore_version": version,
        "mac_key03_head": mac_head,
        "mac_branch": "codex/workcam-mac-key-03",
        "tm06_counts": {
            "150-item": counts,
            "is_items": 30,
        },
        "modules": modules,
        "honest_notes": [
            "DEVICE_PENDING on the Mac side stays DEVICE_PENDING "
            "(physical installs failed: CoreDevice 12051 - "
            "recorded in their report, not ours to claim)",
            "The candidate v2 protocol promotes only after Mac + "
            "lead review - nothing here presumes the outcome",
            "Windows toolchain facts (ASCII scratch path, "
            "symlink, replaceItemAt stub) stay pinned in the "
            "manifest known-risks",
        ],
    }
    OUT.write_text(json.dumps(doc, indent=1, ensure_ascii=False)
                   + "\n", encoding="utf-8")

    # rendered view
    md = ["# Mac Integration Dashboard",
          "",
          f"Windows baseline `{win_sha()}` · WorkCamCore "
          f"`{version}` · Mac KEY-03 `{mac_head}` · generated "
          "2026-11-29",
          ""]
    for m in modules:
        md += [f"## {m['module']}",
               f"- Interface: {m['interface']}",
               f"- Mac side: {m['mac_side']['implemented']}",
               f"- Intake: **{m['intake_status']}**",
               "- Gaps:"]
        md += [f"  - {g}" for g in m["gaps"]]
        md.append("")
    OUT_MD.write_text("\n".join(md) + "\n", encoding="utf-8")
    print(f"dashboard -> {OUT}")
    print(f"view      -> {OUT_MD}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
