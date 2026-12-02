"""BREAKTHROUGH-02 H08: the SERVER restart leg - the same
database, the server killed and relaunched mid-life, the data
and the idempotency ledger intact. The CLIENT restart half is
the engine's own suite (recoverAfterRestart, C17's kill-recovery
over the real engine + the H05 restart-over-the-same-store leg);
THIS leg proves the other side of the double restart: after the
server process dies and returns on the SAME database, every
acknowledged fact survives, replays return the STORED receipts
(duplicate - never a re-execution), and the CAS gate resumes at
the exact revision it held."""
from __future__ import annotations

import json
import os
import socket
import sqlite3
import subprocess
import sys
import time
import uuid
from pathlib import Path
from urllib import error, request

import pytest

REPO_ROOT = Path(__file__).resolve().parents[3]


def _free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _launch(port: int, db_path: Path):
    env = dict(
        os.environ,
        WORKCAM_BUSINESS_DB=str(db_path),
        WORKCAM_ENROLLMENT_CODE="d10-enroll-secret",
        WORKCAM_UPLOAD_AUTH="1",
        PYTHONIOENCODING="utf-8",
    )
    return subprocess.Popen(
        [sys.executable, "-m", "uvicorn", "app.main:app",
         "--host", "127.0.0.1", "--port", str(port),
         "--log-level", "warning"],
        cwd=str(REPO_ROOT / "backend"), env=env,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )


def _wait_ready(proc, port: int) -> None:
    for _ in range(120):
        if proc.poll() is not None:
            pytest.fail("uvicorn died at boot")
        try:
            with socket.create_connection(("127.0.0.1", port),
                                           timeout=0.5):
                return
        except OSError:
            time.sleep(0.25)
    pytest.fail("uvicorn never became ready")


def _post(port: int, path: str, body: dict, token: str | None):
    req = request.Request(
        f"http://127.0.0.1:{port}{path}",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"})
    if token:
        req.add_header("X-Device-Token", token)
    try:
        with request.urlopen(req, timeout=8) as r:
            return r.status, json.loads(r.read())
    except error.HTTPError as e:
        return e.code, json.loads(e.read())


def test_H08_server_restart_preserves_data_and_ledger(tmp_path):
    db_path = tmp_path / f"h08-{uuid.uuid4().hex}.db"
    key = ("BHHJIlBXPJ/hu9Lg2w27LmkzZgF5e73Jg4PFr+PmfnvnKgBgkvCR"
           "9/m4VxA+OKEjdPsgm2UIu6munj30z5aeYaw=")

    # ---- life #1: enroll, create, advance to revision 2 ----
    port1 = _free_port()
    s1 = _launch(port1, db_path)
    _wait_ready(s1, port1)
    try:
        status, enroll = _post(
            port1, "/api/v1/devices/enroll",
            {"public_key_b64": key, "device_id": "dev-h08",
             "enrollment_code": "d10-enroll-secret"}, None)
        assert status == 201, enroll
        token = enroll["device_token"]

        status, batch = _post(port1, "/api/v1/sync/batch", {
            "operations": [
                {"op": "project_create", "operation_id": "h08-c",
                 "payload": {"operation_id": "h08-c",
                             "local_id": "proj-h08",
                             "name": "Before Restart",
                             "description": "",
                             "site_address": "80 Survive St"}}]},
            token)
        assert status == 200
        assert batch["receipts"][0]["status"] == "applied"
        pid = batch["receipts"][0]["result"][
            "server_project_id"]

        status, batch = _post(port1, "/api/v1/sync/batch", {
            "operations": [
                {"op": "project_update", "operation_id": "h08-e",
                 "payload": {"operation_id": "h08-e",
                             "server_project_id": pid,
                             "expected_revision": 1,
                             "name": "Revision Two"}}]},
            token)
        assert batch["receipts"][0]["status"] == "applied"
    finally:
        s1.terminate()
        try:
            s1.wait(timeout=10)
        except subprocess.TimeoutExpired:
            s1.kill()

    # ---- the DEATH window: the server is DOWN (the double
    # restart's midpoint; the client half of H08 is the engine
    # suite's recoverAfterRestart + the H05 restart leg) ----

    # ---- life #2: the SAME database, a fresh process ----
    port2 = _free_port()
    s2 = _launch(port2, db_path)
    _wait_ready(s2, port2)
    try:
        # the replay of the CREATE: the ledger holds it - the
        # stored receipt returns as duplicate, NEVER a second
        # project row
        status, batch = _post(port2, "/api/v1/sync/batch", {
            "operations": [
                {"op": "project_create", "operation_id": "h08-c",
                 "payload": {"operation_id": "h08-c",
                             "local_id": "proj-h08",
                             "name": "Before Restart",
                             "description": "",
                             "site_address": "80 Survive St"}}]},
            token)
        assert status == 200
        assert batch["receipts"][0]["status"] == "duplicate", (
            "the restarted server's ledger returns the STORED "
            "receipt - never a re-execution")
        assert batch["receipts"][0]["result"][
            "server_project_id"] == pid, (
            "the replayed receipt carries the SAME server id")

        # the CAS gate resumed exactly where it held: revision 2
        status, batch = _post(port2, "/api/v1/sync/batch", {
            "operations": [
                {"op": "project_update", "operation_id": "h08-e2",
                 "payload": {"operation_id": "h08-e2",
                             "server_project_id": pid,
                             "expected_revision": 1,
                             "name": "Stale after restart"}}]},
            token)
        assert batch["receipts"][0]["error"]["code"] == \
            "revision_conflict", (
            "the revision the dead server held is the revision "
            "the restarted one enforces")

        status, batch = _post(port2, "/api/v1/sync/batch", {
            "operations": [
                {"op": "project_update", "operation_id": "h08-e3",
                 "payload": {"operation_id": "h08-e3",
                             "server_project_id": pid,
                             "expected_revision": 2,
                             "name": "Revision Three"}}]},
            token)
        assert batch["receipts"][0]["status"] == "applied"

        # the DATABASE's own truth: ONE project row, the survived
        # name, the ledger's op rows intact
        conn = sqlite3.connect(db_path)
        conn.row_factory = sqlite3.Row
        try:
            rows = conn.execute(
                "SELECT name, revision FROM mvp_projects"
            ).fetchall()
            assert len(rows) == 1, (
                f"exactly one project across both lives: {rows}")
            assert rows[0]["name"] == "Revision Three"
            assert rows[0]["revision"] == 3
            ledger = conn.execute(
                "SELECT operation_id, result_json "
                "FROM mvp_sync_ops WHERE operation_id LIKE "
                "'h08-%'").fetchall()
            assert len(ledger) == 4, (
                "create + edit1 + edit2(stale) + edit3 recorded")
        finally:
            conn.close()
    finally:
        s2.terminate()
        try:
            s2.wait(timeout=10)
        except subprocess.TimeoutExpired:
            s2.kill()
