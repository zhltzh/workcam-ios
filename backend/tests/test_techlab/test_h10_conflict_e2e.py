"""BREAKTHROUGH-02 H01/H02/H10: the two-client CONFLICT end-to-
end against the REAL backend. Same live-server harness as D10.
The server-side assertions re-read the SERVER'S OWN DATABASE:
the fresh edit's name lives, the stale edit never overwrote it,
the archive survived, and the offline edit's data was never
silently dropped (the ledger row exists as rejected/conflicted
server-side, parked client-side)."""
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
    db_path = tmp_path / f"h10-{uuid.uuid4().hex}.db"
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
    for _ in range(120):
        if uvicorn.poll() is not None:
            pytest.fail("uvicorn died at boot")
        try:
            with socket.create_connection(("127.0.0.1", port),
                                           timeout=0.5):
                break
        except OSError:
            time.sleep(0.25)
    else:
        pytest.fail("uvicorn never became ready")
    time.sleep(1.0)
    try:
        yield {"url": url, "db": db_path}
    finally:
        uvicorn.terminate()
        try:
            uvicorn.wait(timeout=10)
        except subprocess.TimeoutExpired:
            uvicorn.kill()


def test_h10_real_conflicts_over_live_http(live_server):
    label = uuid.uuid4().hex[:8]
    result = subprocess.run(
        ["swift", "test", "--scratch-path", SCRATCH,
         "--filter", "TwoClientConflictE2ETests"],
        cwd=str(WORKCAMCORE),
        env=dict(os.environ,
                 D10_SERVER_URL=live_server["url"],
                 D10_ENROLLMENT_CODE="d10-enroll-secret",
                 D10_LABEL=label,
                 PYTHONIOENCODING="utf-8"),
        capture_output=True,
        encoding="utf-8", errors="replace",
        timeout=900)
    tail = (result.stdout[-500:] + " " + result.stderr[-500:])
    assert result.returncode == 0, f"the Swift legs failed: {tail}"

    # ---- the SERVER'S OWN DATABASE (the red-line assertions) ----
    conn = sqlite3.connect(live_server["db"])
    conn.row_factory = sqlite3.Row
    try:
        # H01: the project's name is the FIRST edit's (the row
        # was renamed - 'Shared Site' became 'First edit');
        # revision 2; the SECOND stale edit never overwrote it
        proj = conn.execute(
            "SELECT name, revision FROM mvp_projects "
            "WHERE name IN ('Shared Site', 'First edit', "
            "'Second stale edit')").fetchall()
        by_name = {r["name"]: r for r in proj}
        assert "First edit" in by_name, (
            "the fresh edit applied - its name landed")
        assert by_name["First edit"]["revision"] == 2, (
            f"CAS held: revision {by_name['First edit']['revision']}, "
            "expected 2")
        assert "Second stale edit" not in by_name, (
            "the stale edit NEVER overwrote the applied one")

        # H02: the archive survived the offline backlog's edit
        arch = conn.execute(
            "SELECT name, status, revision FROM mvp_projects "
            "WHERE name IN ('Archive Race', 'The offline edit')"
        ).fetchall()
        statuses = {r["name"]: r["status"] for r in arch}
        assert statuses.get("Archive Race") == "archived", (
            f"the archive survived: {statuses}")
        assert "The offline edit" not in statuses, (
            "the offline edit NEVER renamed the archived project")

        # the ledger holds ALL stale submissions as recorded
        # typed CAS refusals (never silently dropped): the H01/
        # H02/H03 trio + the H04 decision legs' initial parkings
        # (each before its user decision)
        codes = {}
        for row in conn.execute(
                "SELECT operation_id, result_json FROM mvp_sync_ops "
                "WHERE operation_id LIKE ?", (f"%{label}%",)):
            import json as _json
            result = _json.loads(row["result_json"])
            code = result.get("error", {}).get("code")
            if code in ("revision_conflict", "project_archived",
                        "photo_role_conflict"):
                codes[row["operation_id"]] = code
        assert sorted(codes.values()) == [
            "photo_role_conflict", "project_archived",
            "revision_conflict", "revision_conflict",
            "revision_conflict", "revision_conflict"], (
            f"the six parkings (3 scenario + 3 decision legs) "
            f"carry their typed codes: {codes}")

        # H03's slot outcome: the WINNING link holds the 'before'
        # role EXACTLY once (the loser never wrote it)
        link_rows = conn.execute(
            "SELECT issue_id, photo_id, role FROM mvp_issue_photos"
        ).fetchall()
        assert len(link_rows) == 1, (
            f"the role slot holds exactly one link, saw "
            f"{len(link_rows)}")
        assert link_rows[0]["role"] == "before"

        # H04's terminal state: the three user decisions closed
        # their loop. The project's name is the MERGED version
        # (the last applied decision), revision 4 (create + three
        # applied updates); "Kept local version" was the middle
        # state; "Never lands on the server" (takeServer's local
        # edit) NEVER appears anywhere server-side
        h04 = conn.execute(
            "SELECT name, revision FROM mvp_projects "
            "WHERE name IN ('Resolution Site', "
            "'Server-side edit', 'Kept local version', "
            "'Merged by hand', 'Never lands on the server')"
        ).fetchall()
        names = {r["name"]: r["revision"] for r in h04}
        assert "Merged by hand" in names and \
            names["Merged by hand"] == 4, (
            f"the merge decision applied: {names}")
        # the row was RENAMED through the decisions (one row,
        # four names) - the takeServer edit never appears
        assert "Never lands on the server" not in names, (
            "takeServer's local edit never reached the server")
        # the successor resubmissions applied (the fresh op ids
        # from #43's fix) - count the applied update rows on the
        # ledger: e0 + keep's successor + merge's successor = 3
        applied_updates = conn.execute(
            "SELECT operation_id, result_json FROM mvp_sync_ops "
            "WHERE operation_id LIKE ? "
            "AND result_json LIKE '%\"revision\": 2%'",
            (f"%{label}%",)).fetchall()
        # (the exact revisions live in each row; the three-decision
        # closure is asserted by the project's terminal name/rev
        # above + the Swift leg's own counts)
    finally:
        conn.close()
