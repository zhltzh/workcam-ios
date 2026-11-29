#!/usr/bin/env python
"""FINAL-OFFENSIVE-01 matrix generator (tid as int)."""
import json
from pathlib import Path

tasks = []

def add(q, tid, title, state, inherits, tests, notes):
    tasks.append({"id": f"{q}{tid:02d}", "queue": q,
                  "title": title, "state": state,
                  "inherits": inherits, "commit": None,
                  "tests": tests, "notes": notes})

def dv(q, tid, title, inherits, tests, notes=""):
    add(q, tid, title, "DESKTOP_VERIFIED", inherits, tests,
        notes or "inherited: cited evidence, not re-coded")

def ip(q, tid, title, inherits, tests, notes):
    add(q, tid, title, "IN_PROGRESS", inherits, tests, notes)

def ns(q, tid, title, notes=""):
    add(q, tid, title, "NOT_STARTED", None, [], notes)

# ---- A
dv(1, 1, "full historical re-audit",
   "TM-RECONCILED-LEDGER.json (400 rows, 0 dupes, 34 edges)",
   ["tools/reconcile_marathons.py"])
ip(1, 2, "unique capability registry", None, [],
   "one row per CAPABILITY, built on the ledger")
ns(1, 3, "TM-04 remainder execution", "15 IP slices -> records")
ns(1, 4, "TM-05 remainder execution", "47 IP + 7 NS")
ip(1, 5, "TM-06 43 named continuation slices",
   "TM-06 matrix carries inherited evidence in notes", [],
   "close with records or real work")
ip(1, 6, "TM-06 24 NOT_STARTED advancement", "TM-06 matrix", [],
   "advance what Windows can execute")
ip(1, 7, "IS remaining 14 executable items", "IS matrix (16/30)", [],
   "IS06/IS09 review-dependent; IS28 the closeout gate")
ns(1, 8, "evidence-vs-source re-verification record",
   "the full-suite runs ARE the check; A08 writes the record")
ip(1, 9, "final blockers list (Docker/Apple-only/cross-platform)",
   "I09 BLOCKED + J07 CPP + DEVICE_PENDING set",
   ["matrix blockers", "dashboard honest notes"],
   "one consolidated honest list at close")
ns(1, 10, "the ONE final status matrix", "generated at close")

# ---- B
dv(2, 1, "v2 candidate: fields + canonical + gateway",
   "evidence_v2 candidate+gateway",
   ["v2 suite 34", "gateway 10"])
ip(2, 2, "cross-language sign/verify matrix + reverse",
   "IS02: Python->OpenSSL binary->Swift byte-contract",
   ["cross-lang sig 6", "swift CrossLanguage 3"],
   "remaining: Swift-side candidate signing + openssl->python verify")
ip(2, 3, "capture-context coverage verification",
   "C01 audit + FIELD_ORDER coverage",
   ["sig_coverage 16", "v2 tamper", "cross-lang vectors"],
   "relations outside v2 documented in the A08 matrix")
dv(2, 4, "historical + v2 + unknown-version safety", "gateway suite",
   ["test_tm06_a06_a07_gateway.py (10)"])
dv(2, 5, "edge-case serialization", "A04/A05",
   ["serialization suite 30", "24 vectors"])
dv(2, 6, "Merkle + inclusion + missing + batch", "A10/A11",
   ["merkle suite 14"])
ns(2, 7, "checkpoints + external anchoring + truncation limits",
   "checkpoint substrate exists; candidates + limits = doc")
ip(2, 8, "verifiable relations across entities",
   "evpack + annotation CAS + integrity suites",
   ["evpack_v2 11", "annotation suites"],
   "cross-entity verification-walk record remains")
ip(2, 9, "W018 + browser verifier + per-field tamper",
   "W018 + v2 lane + tamper suites",
   ["web_verifier 4", "v2 tamper 19", "C01 tamper 16"],
   "ONE W018-facing tamper-matrix document remains")
ns(2, 10, "the complete V2 REVIEW PACKAGE", "assembled at close")

# ---- C
dv(3, 1, "server anchors + RTT", "time_anchor + B02",
   ["anchor suites", "intervals 16"])
dv(3, 2, "uncertainty + offline aging", "B02",
   ["intervals 16"])
dv(3, 3, "monotonic/system/restart", "B05/B06 + KEY-03 audit",
   ["clock_integrity 14"])
dv(3, 4, "rollback/jump/TZ/DST", "B05/B06/B07",
   ["clock 14", "TimezoneIsolation 8"])
dv(3, 5, "snapshot pinning", "TM-05 C02/C03",
   ["CaptureContext 10 + vectors 3 + parity 7"])
dv(3, 6, "missing/denied/stale/illegal", "C02 gate + B11",
   ["refusal cases"])
ip(3, 7, "independent location quality model", "TM60 + B10/B14",
   ["LocationQuality", "jumps 13"],
   "consolidated quality-model record remains")
dv(3, 8, "burst isolation + jump/speed", "B13/B14",
   ["burst vectors", "jumps 13"])
ip(3, 9, "TimeLocationCore packaging + vectors + import",
   "B02/B05/B06/B07/B14 + capture vectors",
   ["all cited suites"],
   "packaging record naming the module set remains")
ns(3, 10, "KEY-03+ intake contract + device acceptance template")

# ---- D
dv(4, 1, "device lifecycle", "W009", ["identity suites"])
ip(4, 2, "rotation/revocation/history", "rotate/revoke/suspend",
   ["identity suites"], "historical-pubkey record remains")
dv(4, 3, "challenge/nonce/expiry/concurrency/replay", "C07+C11",
   ["attest store 15", "attest http 11"])
ns(4, 4, "Apple-official protocol check",
   "verify our nonce/challenge flow against Apple's official "
   "spec; label OUR conventions vs THEIR rules honestly")
dv(4, 5, "counter atomicity + rollback", "C07+HTTP",
   ["replay/rollback over HTTP"])
ns(4, 6, "SE-key binding candidate protocol doc")
dv(4, 7, "seven-claim display", "C13",
   ["AttestationDisplay 7"])
dv(4, 8, "real-HTTP + OpenAPI + client + triage", "C11+IS10",
   ["http 11", "gate 79/92", "cookbook"])
ip(4, 9, "hostile input test matrix",
   "env/nonce/key-id refusals live",
   ["attest suites"],
   "hostile-cert framing needs D04 first")
ns(4, 10, "final attest integration package", "assembly at close")

# ---- E
ip(5, 1, "coords/matrices/units", "geometry core",
   ["golden vectors + tm88"], "matrix ops + unit surface remain")
dv(5, 2, "distances", "geometry suite", ["distance cases"])
dv(5, 3, "angles/slopes/plumb", "geometry suite", ["angle cases"])
dv(5, 4, "polygons", "geometry suite", ["polygon cases"])
dv(5, 5, "robust plane fit", "E14 RANSAC", ["plane fitting"])
ip(5, 6, "cloud downsampling + index", "TM21",
   ["pointcloud"], "voxel + index remain")
ip(5, 7, "flatness/volume candidates", "E14 volumes",
   ["volume suite"], "flatness experiment honestly NOT_STARTED")
dv(5, 8, "per-mode calibration", "IS18", ["calibration 15"])
dv(5, 9, "statistics report", "IS19", ["calibration math cases"])
ip(5, 10, "MeasurementCore delivery", "IS20/21 + D-queue",
   ["calibration + geometry suites"], "packaging record remains")

# ---- F
dv(6, 1, "EXIF + transforms", "C01/C02", ["exif 56 subset"])
dv(6, 2, "watermark rules", "C01", ["watermark cases"])
dv(6, 3, "annotations + hit-test + undo", "C03/C04", ["annotations 17"])
dv(6, 4, "quality advisories", "C04", ["quality 15 subset"])
dv(6, 5, "duplicates", "C05", ["hash cases"])
dv(6, 6, "registration + failure + align", "E07/E08",
   ["registration 19", "CompareLogic 9"])
ip(6, 7, "OCR + nameplates + text index", "E09",
   ["OCR 9 + parity 11 + 108 samples"], "text-index record remains")
ns(6, 8, "scene classification candidate + confirm",
   "new candidate: license/value review; confirm pattern exists")
dv(6, 9, "redaction + protection", "C09", ["privacy 9"])
ip(6, 10, "ImageCore delivery + eval + materials",
   "E10 NOT_STARTED + cited suites", ["cited suites"],
   "eval set + packaging remain")

# ---- G
dv(7, 1, "atomic transactions", "W008 + midflight", ["midflight suites"])
dv(7, 2, "crash recovery + orphans + protection", "TM32 + fsck",
   ["crash 14", "orphan suites"])
dv(7, 3, "SQLite index/cache/scan/pagination", "perf + scan suites",
   ["perf suites", "scan-cost", "keyset tests"])
dv(7, 4, "outbox + dependency graph", "B01 + C09",
   ["Outbox 7", "Scheduler 6"])
dv(7, 5, "conflicts + four decisions", "B03/B02",
   ["FieldDiff 8", "ConflictResolution 7"])
dv(7, 6, "safe associations + versions", "B05 + CAS",
   ["bookkeeping", "role matrix"])
dv(7, 7, "cursors/tombstones/atomic commit", "B09/B10",
   ["lifecycle + cursor", "B13 isolation"])
dv(7, 8, "chunked upload + resume + expiry + ACK", "TM35/TM91 + F04/05",
   ["weak-network 7", "F04/F05"])
dv(7, 9, "cancel/timeout/Retry-After/envelopes", "B11/B12",
   ["SyncRecovery 9"])
ip(7, 10, "StorageCore/SyncCore delivery", "F15 + all above",
   ["SDK doc", "upgrade 20/20", "fault suites"],
   "consolidated delivery record remains")

# ---- H
dv(8, 1, "8 templates", "TM-03 B01", ["b01_b03"])
dv(8, 2, "dynamic forms + rules", "B02/B03 + D04", ["suites + D04"])
dv(8, 3, "location model", "D07", ["LocationModel 11 + parity 12"])
dv(8, 4, "issue lifecycle", "B04 + D14", ["b04_b06", "restore 8"])
dv(8, 5, "B/P/A + CAS + history", "B08 + B07", ["role matrix 5"])
dv(8, 6, "batch + naming + search", "B07/B08/B09 + D08", ["suites"])
ip(8, 7, "daily log + timeline", "B11 + event log",
   ["digest suite"], "timeline aggregation candidate remains")
dv(8, 8, "assets", "B09", ["b09_b11"])
dv(8, 9, "closed business loops", "IS22-25", ["e2e 4 twice"])
ip(8, 10, "Models/ViewModels/rules delivery", "G15",
   ["BusinessRule 11 + EvidenceMatrix 9"],
   "ViewModel packaging + e2e assembly remain")

# ---- I
dv(9, 1, "six report engines", "TM-03 D06", ["report family"])
dv(9, 2, "A4 + Letter", "12 samples", ["IS26 12 PDFs"])
dv(9, 3, "complex pagination", "D07", ["pagination suite"])
dv(9, 4, "numbering/logo/config", "D08", ["branding suite"])
dv(9, 5, "evidence refs in PDF", "evpack/PDF suites", ["regression"])
dv(9, 6, "ZIP V2 + manifest", "D04", ["evpack_v2 11"])
dv(9, 7, "ZIP64 + memory", "D05", ["streaming 8 + IS26 zip"])
dv(9, 8, "browser verifier", "D09 + IS26", ["verifier 4 + tamper"])
ip(9, 9, "C2PA/RFC3161/long-term closeout", "D01/D02/D03",
   ["tsa 7", "long_term 14", "c2pa-poc"],
   "combined sign-off remains (REVIEW side)")
ip(9, 10, "ReportCore/ZIPCore delivery", "D06/IS26",
   ["12+ real samples"], "packaging record remains")

# ---- J
dv(10, 1, "WorkCamCore modules + versioning", "J02 lock",
   ["lock tool", "swift build 8 targets"])
dv(10, 2, "error models", "typed errors everywhere",
   ["error cases across suites"])
dv(10, 3, "English + terms + units", "I07", ["glossary 171"])
dv(10, 4, "Field Pro tokens", "design system + gates", ["A06 green"])
ip(10, 5, "ViewModels", "reference views + gates",
   ["UIGoldenBaseline", "Availability"],
   "full ViewModel layer is Mac UI work; reference pinned")
ip(10, 6, "accessibility + outdoor contrast", "WCAG AA + ids",
   ["141/141"], "consolidated spec doc remains")
dv(10, 7, "entitlements + grace", "I01/I02/I03",
   ["Entitlements 11", "StoreAdapter 9"])
dv(10, 8, "tenant experiments", "quarantine", ["EnterpriseReserve 37"])
dv(10, 9, "portability/privacy/budgets", "I05/I06 + budgets",
   ["DataPortability 11", "inventory", "budget 6"])
ip(10, 10, "full generic-Swift delivery + UI reference",
   "manifest 17", ["288/0"], "final packaging record at close")

# ---- K (at freeze)
for i, title in enumerate([
        "full Python + Swift re-run",
        "contracts/HTTP/cross-language/version-compat",
        "all migration paths v1..v16",
        "100k/10k scale re-run",
        "report stress re-run",
        "concurrency/locks/idempotency re-run",
        "crash/disk/corruption re-run",
        "weak network/restart/ACK re-run",
        "tamper/ZIP/fuzz/deps/sensitive re-run",
        "soak + baselines + all gates"], start=1):
    ns(11, i, title, "at freeze: the standing suites re-run")

# ---- L
ns(12, 1, "component re-audit", "at close")
ns(12, 2, "dependency/compat matrix", "at close")
ip(12, 3, "one-command intake + env check", "4-step runner",
   ["runner delivered"], "final refresh")
ns(12, 4, "dashboard final refresh", "regen at close")
ns(12, 5, "pinned-SHA package set", "at freeze")
ns(12, 6, "clean clone + offline build", "the drill on this line")
ip(12, 7, "Docker-or-alternative + honest blockers",
   "I09 BLOCKED + J13", ["backup/verify", "native deploy"],
   "script-level deploy test + health checks; Docker stays BLOCKED")
ip(12, 8, "SBOM/licenses/privacy/checklist", "SBOM + I06 + I10",
   ["OSV 0 vulns", "inventory", "checklist"], "refresh at close")
ns(12, 9, "WINDOWS-FINAL-RC1 freeze", "THE deliverable")
ns(12, 10, "final report + bundles + Mac handbook", "at close")

counts = {}
for t in tasks:
    counts[t["state"]] = counts.get(t["state"], 0) + 1

doc = {
 "schema_version": 1, "project": "WorkCam",
 "plan_id": "FINAL-OFFENSIVE-01", "created_on": "2026-11-29",
 "baseline": {"head": "48c9d82", "manifest_sha": "29fad22",
   "python": "1923/0", "swift": "288/0", "gate": "12/12",
   "openapi": "79/92", "migrations": "v1..v16",
   "ledger": "400 rows/0 dupes/34 edges",
   "dev_branch": "dev/windows-final-rc1"},
 "final_vocabulary": ["DESKTOP_VERIFIED", "LIVE_HTTP_VERIFIED",
   "MAC_INTEGRATION_PENDING", "DEVICE_PENDING", "EXPERIMENTAL",
   "REVIEW_REQUIRED", "BLOCKED", "NOT_STARTED"],
 "task_count": len(tasks),
 "instruction": ("Initial states reconciled against the reconciled "
   "ledger and real evidence. Inherited items cite evidence and are "
   "never re-coded. Final states at close use the final vocabulary. "
   "No completion without real evidence."),
 "tasks": tasks, "initial_counts": counts,
}
p = Path(r"..\docs\management\windows\FINAL-OFFENSIVE-01-STATUS.json")
p.write_text(json.dumps(doc, indent=1, ensure_ascii=False) + "\n",
             encoding="utf-8")
print("tasks:", len(tasks), "counts:", counts)
