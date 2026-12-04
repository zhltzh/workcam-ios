"""OO02 race fix regression: the store_original FAST PATH must
ensure the mvp_originals row exists before returning - a racing
first-store can have the FILE renamed while its INSERT transaction
is still in flight, and the replay used to return without the
row, blowing the caller's photo-binding FK (a bare 500, not the
typed contract).

This test manufactures the exact window: the file is planted
(the rename visible), the DB row is NOT, then the fast path runs
- it must produce the row, and a binding INSERT must succeed.
"""

from __future__ import annotations

import hashlib
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2]))

import pytest

from app import db as dbm
from app.services import original_store


def test_oo02_fast_path_ensures_the_db_row(tmp_path, monkeypatch):
    db_file = tmp_path / "race.db"
    monkeypatch.setenv("WORKCAM_BUSINESS_DB", str(db_file))
    # store_root() follows dbm._db_path().parent/originals - the
    # monkeypatched env carries it; no separate patch needed

    dbm.migrate()

    data = b"oo02-race-window-original-bytes"
    sha = hashlib.sha256(data).hexdigest()

    # manufacture the race window: the FILE exists (the first
    # store's atomic rename already happened) but the DB row does
    # NOT (its transaction is still in flight)
    target = original_store.object_path(sha)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
    with dbm.db() as conn:
        row = conn.execute(
            "SELECT COUNT(*) FROM mvp_originals WHERE sha256=?",
            (sha,)).fetchone()[0]
    assert row == 0, "the fixture must open the window first"

    # the fast path runs INSIDE the window
    result = original_store.store_original(data, sha)
    assert result["status"] == "stored"
    assert result["idempotent_replay"] is True

    # THE FIX: the row now exists
    with dbm.db() as conn:
        row = conn.execute(
            "SELECT COUNT(*) FROM mvp_originals WHERE sha256=?",
            (sha,)).fetchone()[0]
    assert row == 1, ("the fast path must ensure the mvp_originals "
                      "row before returning")

    # and a photo binding in the same window succeeds (the FK has
    # its target) - photo_id must exist for the photo FK too
    with dbm.db() as conn:
        conn.execute(
            "INSERT INTO mvp_projects (project_id, owner_token, "
            "name, created_at, updated_at) VALUES "
            "('p1','t','P','0','0')")
        conn.execute(
            "INSERT INTO mvp_photos (photo_id, project_id, "
            "idempotency_key, original_sha256, "
            "original_filename, mime_type, byte_size, "
            "captured_at, received_at, device_id, created_at) "
            "VALUES ('ph1','p1','ik1',?,'f.jpg','image/jpeg',?,"
            "'0','0','d','0')",
            (sha, len(data)))
    with dbm.db() as conn:
        conn.execute(
            "INSERT INTO mvp_photo_originals (photo_id, sha256, "
            "owner_token, bound_at) VALUES ('ph1',?,'t','0')",
            (sha,))       # the bare-FK crash site, now safe
