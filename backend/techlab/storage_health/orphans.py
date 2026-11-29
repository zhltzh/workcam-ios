"""TM-06 F04 (P0, the queue's last open F item): orphan-record
IDENTIFICATION and SAFE recovery planning over the REAL store +
DB.

What 'orphan' means here (four classes, all named):
  missing_original   - a photo row exists, the original bytes
                       do not (or the digest no longer matches)
  unregistered_bytes - object files exist in the store with NO
                       photo row referencing them
  dangling_link      - an evidence link references a photo that
                       does not exist
  dangling_annotation- an annotation row for a photo that does
                       not exist

SAFETY CONTRACT (the F-queue red lines):
  - identification NEVER deletes or modifies anything: the scan
    is read-only; output is a report + a RECOVERY PLAN
  - unregistered_bytes are the most dangerous class (deleting
    them could destroy the ONLY copy of real evidence): the plan
    proposes REGISTRATION (re-derive a photo row) as the safe
    action, never deletion; the caller must decide per item
  - missing_original rows are flagged data-loss: the plan lists
    them for the user with NO fabricated recovery (the bytes are
    gone or corrupt - say so)
"""

from __future__ import annotations

import hashlib
from dataclasses import dataclass, field
from pathlib import Path


class OrphanScanError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


@dataclass(frozen=True)
class OrphanFinding:
    kind: str                     # the four classes above
    subject: str                  # photo id / sha / link id
    detail: str = ""


@dataclass
class RecoveryPlan:
    """Read-only scan results + proposed actions. NOTHING in this
    structure has been executed; `apply` is the caller's explicit
    decision per item."""
    findings: list[OrphanFinding] = field(default_factory=list)
    register_bytes: list[dict] = field(default_factory=list)
    # ^ [{sha256, byte_size, suggested_action: 'register' }]
    remove_row: list[dict] = field(default_factory=list)
    # ^ [{photo_id, reason}] - proposed ONLY for rows whose bytes
    #   are gone AND whose digest was never verified anywhere
    flag_data_loss: list[dict] = field(default_factory=list)
    # ^ [{photo_id, original_sha256}] - honestly unrecoverable

    @property
    def is_clean(self) -> bool:
        return not self.findings


def _hash_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while block := f.read(1 << 16):
            h.update(block)
    return h.hexdigest()


def scan_for_orphans(conn, originals_root: Path) -> RecoveryPlan:
    """Read-only scan. `conn`: the business DB connection;
    `originals_root`: the object store root. Every DB row and
    every file on disk is examined exactly once; nothing is
    written."""
    originals_root = Path(originals_root)
    if not originals_root.is_dir():
        raise OrphanScanError("store_root_missing",
                              str(originals_root))

    plan = RecoveryPlan()

    # 1. referenced digests (photo rows)
    rows = conn.execute(
        "SELECT photo_id, original_sha256 FROM mvp_photos"
    ).fetchall()
    referenced: dict[str, str] = {}
    for row in rows:
        sha = row["original_sha256"]
        if not sha:
            plan.findings.append(OrphanFinding(
                "missing_original", row["photo_id"],
                "row has no digest"))
            continue
        referenced[sha] = row["photo_id"]
        obj = originals_root / sha[:2] / f"{sha}.jpg"
        if not obj.is_file():
            plan.findings.append(OrphanFinding(
                "missing_original", row["photo_id"],
                f"object {sha} not on disk"))
            plan.flag_data_loss.append({
                "photo_id": row["photo_id"],
                "original_sha256": sha})
            continue
        # digest re-verification (the bytes may be corrupt)
        actual = _hash_file(obj)
        if actual != sha:
            plan.findings.append(OrphanFinding(
                "missing_original", row["photo_id"],
                f"digest mismatch: on-disk {actual}"))
            plan.flag_data_loss.append({
                "photo_id": row["photo_id"],
                "original_sha256": sha,
                "corruption_detected": True})

    # 2. unregistered bytes: every object file NOT referenced
    for obj in sorted(originals_root.rglob("*.jpg")):
        sha = obj.stem
        if sha not in referenced:
            plan.findings.append(OrphanFinding(
                "unregistered_bytes", sha,
                str(obj.relative_to(originals_root))))
            plan.register_bytes.append({
                "sha256": sha,
                "byte_size": obj.stat().st_size,
                "suggested_action": "register",
                "note": "the SAFE action is registration "
                        "(re-derive a photo row); deletion may "
                        "destroy the only copy of real evidence"})

    # 3. dangling evidence links
    known_ids = {r["photo_id"] for r in rows}
    link_rows = conn.execute(
        "SELECT evidence_link_id, photo_id, evidence_reference "
        "FROM mvp_evidence_links").fetchall()
    for lr in link_rows:
        if lr["photo_id"] not in known_ids:
            plan.findings.append(OrphanFinding(
                "dangling_link", lr["evidence_link_id"],
                f"references missing photo {lr['photo_id']}"))

    # 4. dangling annotations
    ann_rows = conn.execute(
        "SELECT annotation_id, photo_id FROM mvp_annotations"
    ).fetchall()
    for ar in ann_rows:
        if ar["photo_id"] not in known_ids:
            plan.findings.append(OrphanFinding(
                "dangling_annotation", ar["annotation_id"],
                f"references missing photo {ar['photo_id']}"))

    return plan
