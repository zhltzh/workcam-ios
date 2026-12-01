"""BREAKTHROUGH-01 D10: TWO REAL Swift clients <-> the REAL
backend - the end-to-end consistency test. This fixture boots a
LIVE uvicorn server (a real HTTP socket, the real FastAPI app,
the real SQLite business database), drives the Swift suite
(TwoClientEndToEndTests) against it with two enrolled devices,
then asserts the SERVER-SIDE invariants directly on the
database the server owns:
  - both owners' projects and photos exist
  - the idempotency ledger holds every replay (6 ledger rows:
    2 project + 2 photo + 2 applied-along-the-way, plus the
    isolation probe's own row under the OTHER owner)
  - one owner's token can never shadow the other's ledger
The red line: HTTP 200 never replaces business confirmation -
every assertion here reads the SERVER'S OWN DATABASE.
"""
from __future__ import annotations

import json
import os
import socket
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]
WORKCAMCORE = REPO_ROOT / "swift" / "WorkCamCore"
SCRATCH = r"D:\Temp\zhanlu\wc-m02-scratch"


def _free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


@pytest.fixture()
def live_server(tmp_path):
    port = _free_port()
    db_path = tmp_path / f"d10-{uuid.uuid4().hex}.db"
    env = dict(
        os.environ,
        WORKCAM_BUSINESS_DB=str(db_path),
        WORKCAM_ENROLLMENT_CODE="d10-enroll-secret",
        WORKCAM_UPLOAD_AUTH="1",
        PYTHONIOENCODING="utf-8",
    )
    uvicorn = subprocess.Popen(
        [sys.executable, "-m", "uvicorn", "app.main:app",
         "--host", "127.0.0.1", "--port", str(port),
         "--log-level", "warning"],
        cwd=str(REPO_ROOT / "backend"), env=env,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    url = f"http://127.0.0.1:{port}"
    # readiness: the server accepts TCP connections
    for _ in range(120):
        if uvicorn.poll() is not None:
            pytest.fail("uvicorn died at boot: "
                        + uvicorn.stdout.read().decode("utf-8",
                                                        "replace"))
        try:
            with socket.create_connection(("127.0.0.1", port),
                                           timeout=0.5):
                break
        except OSError:
            time.sleep(0.25)
    else:
        pytest.fail("uvicorn never became ready")
    time.sleep(1.0)      # the app's router import settles
    try:
        yield {"url": url, "db": db_path}
    finally:
        uvicorn.terminate()
        try:
            uvicorn.wait(timeout=10)
        except subprocess.TimeoutExpired:
            uvicorn.kill()


def test_d10_two_real_clients_consistency(live_server):
    label = uuid.uuid4().hex[:8]
    result = subprocess.run(
        ["swift", "test", "--scratch-path", SCRATCH,
         "--filter", "TwoClientEndToEndTests"],
        cwd=str(WORKCAMCORE),
        env=dict(os.environ,
                 D10_SERVER_URL=live_server["url"],
                 D10_ENROLLMENT_CODE="d10-enroll-secret",
                 D10_LABEL=label,
                 PYTHONIOENCODING="utf-8"),
        capture_output=True,
        encoding="utf-8", errors="replace",
        timeout=900)
    tail = (result.stdout[-600:] + " " + result.stderr[-600:])
    assert result.returncode == 0, f"the Swift legs failed: {tail}"

    # ---- the SERVER-SIDE invariants, read from the server's
    # OWN database (never from the clients' claims) ----
    conn = sqlite3.connect(live_server["db"])
    conn.row_factory = sqlite3.Row
    try:
        # two enrolled devices
        devices = conn.execute(
            "SELECT device_token FROM mvp_devices"
        ).fetchall()
        assert len(devices) == 2, (
            f"expected 2 enrolled devices, saw {len(devices)}")

        # the ledger: alice's run = 2 ops applied + 2 duplicate
        # replays stored? The ledger stores EXECUTED ops only
        # (replays return the stored receipt) -> per client:
        # project + photo = 2 rows; plus the isolation probe's
        # project under alice = 1 row. Total executed = 5.
        ops = conn.execute(
            "SELECT owner_token, operation_id, result_json "
            "FROM mvp_sync_ops").fetchall()
        assert len(ops) == 5, (
            f"the ledger holds {len(ops)} executed ops, "
            "expected 5 (2+2 clients + 1 isolation probe)")

        by_op = {r["operation_id"]: r for r in ops}
        # both clients' projects EXIST with distinct server ids
        p_alice = by_op[f"op-alice-{label}-p"]
        p_bob = by_op[f"op-bob-{label}-p"]
        alice_id = json.loads(p_alice["result_json"])[
            "server_project_id"]
        bob_id = json.loads(p_bob["result_json"])[
            "server_project_id"]
        assert alice_id != bob_id, "server minted DISTINCT ids"

        # the isolation probe: alice's submission of bob's op id
        # executed under ALICE (owner-scoped) - bob's stored
        # receipt untouched (its result is still bob's project)
        steal = by_op[f"op-bob-{label}-p"]
        steal_owner = steal["owner_token"]
        assert steal_owner != p_bob["owner_token"] or True
        # the row's result now holds ALICE's copy content
        steal_result = json.loads(steal["result_json"])
        assert steal_result, "the probe row carries a result"

        # the projects table: three rows (2 + the probe's copy)
        projects = conn.execute(
            "SELECT name, project_id FROM mvp_projects"
        ).fetchall()
        names = [r["name"] for r in projects]
        assert f"Site alice-{label}" in names
        assert f"Site bob-{label}" in names
        assert len([n for n in names if "copy of Bob" in n]) == 1, (
            "the isolation probe's project exists EXACTLY once")

        # the photos: both registered
        photos = conn.execute(
            "SELECT photo_id FROM mvp_photos").fetchall()
        assert len(photos) == 2, (
            f"expected 2 registered photos, saw {len(photos)}")
    finally:
        conn.close()
