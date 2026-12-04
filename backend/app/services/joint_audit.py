"""DT-03 C14: the joint invariant audit - the single pass that
walks the THREE-SIDED evidence contract:

  photo.original_sha256 (the capture-time claim)
    <-> mvp_photo_originals (the explicit binding)
    <-> mvp_originals (the object row)
    <-> the file on disk (the bytes, hashed)

Every finding is NAMED by class (row_missing / file_missing /
digest_mismatch / binding_orphan / claim_mismatch) - the audit
never silently drops, and the caller (the ops surface or the
test) decides the response.
"""

from __future__ import annotations

import hashlib
import pathlib

from app.db import db
from app.services.original_store import object_path

_CHUNK = 1024 * 1024


def _hash_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while block := f.read(_CHUNK):
            h.update(block)
    return h.hexdigest()


def audit() -> dict:
    """One pass over the whole contract. Returns
    {"ok": bool, "findings": [str], "checked": int}."""
    findings: list[str] = []
    checked = 0
    with db() as conn:
        bindings = conn.execute(
            "SELECT b.photo_id, b.sha256 FROM mvp_photo_originals b"
        ).fetchall()
        originals = {r["sha256"]: r for r in conn.execute(
            "SELECT sha256, byte_size, status FROM mvp_originals")}
        photos = {r["photo_id"]: r["original_sha256"] for r in
                  conn.execute("SELECT photo_id, original_sha256 "
                               "FROM mvp_photos")}
    for b in bindings:
        checked += 1
        sha = b["sha256"]
        pid = b["photo_id"]
        # side 1: the binding's object row
        if sha not in originals:
            findings.append(
                f"row_missing: binding {pid}/{sha[:12]} has no "
                f"mvp_originals row")
            continue
        # side 2: the object's file + its digest
        target = object_path(sha)
        if not target.exists():
            findings.append(
                f"file_missing: {pid}/{sha[:12]} row exists, "
                f"the object file is absent")
            continue
        if _hash_file(target) != sha:
            findings.append(
                f"digest_mismatch: {pid}/{sha[:12]} file content "
                f"does not hash to its claimed sha256")
        # side 3: the photo row's own claim agrees with the bind
        if pid in photos and photos[pid] != sha:
            findings.append(
                f"claim_mismatch: photo {pid} claims "
                f"{str(photos[pid])[:12]} but is bound to "
                f"{sha[:12]}")
    # the orphan direction: object rows nothing binds (a legal
    # state mid-upload or after cleanup - REPORTED, never acted on)
    bound_shas = {b["sha256"] for b in bindings}
    for sha in originals:
        checked += 1
        if sha not in bound_shas:
            findings.append(
                f"binding_orphan: object {sha[:12]} exists with no "
                f"photo binding (mid-upload or pre-capture state - "
                f"reported, not acted on)")
    return {"ok": len(findings) == 0,
            "findings": findings, "checked": checked}
