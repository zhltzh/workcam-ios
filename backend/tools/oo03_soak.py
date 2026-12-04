"""DEEP-TECH-OFFENSIVE-03 H02: the mixed soak EXTENDED with real
CONCURRENT UPLOADS - the harness runs the OO-02 workload (write
batch / read sweep / outbox drain / zip round-trip / integrity
checkpoint) PLUS a per-round concurrent store_original leg:

  - TWO THREADS race store_original on the SAME sha (the exact
    T04 window, manufactured every round at the service layer:
    real files, real BEGIN IMMEDIATE transactions, real locks)
  - assertion: exactly ONE mvp_originals row + the file content
    hashes to the sha + a photo binding succeeds
  - an INTERLEAVED second sha runs concurrently (cross-object
    lock contention, no false conflicts)

Disk discipline (inherited): scratch under ~40MB/round, cleaned
per round; hard stop under 20GB free. The concurrent leg uses
the app's own db path env so every round is a REAL service call.

Usage: python oo03_soak.py --minutes N --out FILE
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import pathlib
import shutil
import sqlite3
import statistics
import sys
import time
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

MIGRATIONS = [
    """
    CREATE TABLE projects (project_id TEXT PRIMARY KEY, name TEXT,
        description TEXT NOT NULL DEFAULT '', site_address TEXT
        NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT
        'active', revision INTEGER NOT NULL DEFAULT 1,
        created_at REAL NOT NULL, updated_at REAL NOT NULL);
    """,
    """
    CREATE TABLE photos (photo_id TEXT PRIMARY KEY, project_id
        TEXT NOT NULL REFERENCES projects(project_id),
        original_sha256 TEXT, original_filename TEXT NOT NULL,
        mime_type TEXT NOT NULL, byte_size INTEGER NOT NULL,
        captured_at REAL, tags TEXT NOT NULL DEFAULT '[]',
        category TEXT NOT NULL DEFAULT '', note TEXT NOT NULL
        DEFAULT '', has_original_on_disk INTEGER NOT NULL DEFAULT
        0, is_bound INTEGER NOT NULL DEFAULT 0, created_at REAL
        NOT NULL);
    """,
    """
    CREATE TABLE issues (issue_id TEXT PRIMARY KEY, project_id
        TEXT NOT NULL REFERENCES projects(project_id), title TEXT
        NOT NULL, severity TEXT NOT NULL DEFAULT 'low', status
        TEXT NOT NULL DEFAULT 'open', created_at REAL NOT NULL);
    """,
    """
    CREATE TABLE outbox (operation_id TEXT PRIMARY KEY, op TEXT
        NOT NULL, payload_json TEXT NOT NULL, state TEXT NOT NULL
        DEFAULT 'pending', attempts INTEGER NOT NULL DEFAULT 0,
        next_attempt_at REAL, last_error TEXT);
    """,
    """
    CREATE TABLE annotations (annotation_id TEXT PRIMARY KEY,
        photo_id TEXT NOT NULL REFERENCES photos(photo_id), kind
        TEXT NOT NULL, points_json TEXT NOT NULL, color_hex TEXT
        NOT NULL DEFAULT '#FF6600', stroke_width REAL NOT NULL
        DEFAULT 3.0, text_content TEXT, marker_number INTEGER,
        z_order INTEGER NOT NULL DEFAULT 0, version INTEGER NOT
        NULL DEFAULT 1, updated_at REAL NOT NULL);
    """,
]

PERM = (1 << 32) - 1


def as_int(x):
    return x & PERM


class Cap:
    def __init__(self, drive: str):
        self.drive = drive

    def ok(self) -> bool:
        try:
            return shutil.disk_usage(self.drive).free \
                > 20 * 1024 * 1024 * 1024
        except OSError:
            return False


def one_round(round_dir: pathlib.Path, db_root: pathlib.Path,
              r: int) -> dict:
    import hashlib

    t0 = time.perf_counter()
    stats: dict = {"round": r}

    # -- the OO-02 mixed workload (same shape) -----------------
    db = round_dir / f"soak-{r}.db"
    conn = sqlite3.connect(db)
    conn.execute("PRAGMA journal_mode=WAL;")
    t = time.perf_counter()
    with conn:
        for sql in MIGRATIONS:
            conn.execute(sql)
        conn.execute(
            "INSERT OR REPLACE INTO projects VALUES "
            "('p1','Soak Tower','','','active',1,1,1);")
        conn.executemany(
            "INSERT INTO photos (photo_id, project_id, "
            "original_sha256, original_filename, mime_type, "
            "byte_size, captured_at, created_at) VALUES "
            "(?,?,?,?,'image/jpeg',?,?,?)",
            [(f"ph-{r}-{i}", "p1", "a" * 64, f"photo-{i}.jpg",
              1_000_000, 1000.0 + i, 2000.0 + i)
             for i in range(200)])
        conn.executemany(
            "INSERT INTO issues (issue_id, project_id, title, "
            "severity, status, created_at) VALUES "
            "(?,?,?,'high','open',1)",
            [(f"is-{r}-{i}", "p1", f"Issue {i}")
             for i in range(40)])
        conn.executemany(
            "INSERT INTO outbox (operation_id, op, payload_json) "
            "VALUES (?,?,?)",
            [(f"op-{r}-{i}", "photo_register", '{"local_id":"x"}')
             for i in range(60)])
        conn.executemany(
            "INSERT INTO annotations (annotation_id, photo_id, "
            "kind, points_json, updated_at) VALUES "
            "(?, 'ph-0', 'arrow', ?, 1)",
            [(f"ann-{r}-{i}",
              '[{"u":0.1,"v":0.2},{"u":0.5,"v":0.6}]')
             for i in range(30)])
    stats["write_batch_s"] = time.perf_counter() - t

    t = time.perf_counter()
    rows = conn.execute(
        "SELECT photo_id FROM photos WHERE project_id='p1' "
        "ORDER BY created_at LIMIT 400").fetchall()
    assert len(rows) == 200
    stats["read_sweep_s"] = time.perf_counter() - t

    t = time.perf_counter()
    with conn:
        conn.execute("UPDATE outbox SET state='sending'")
        conn.execute("UPDATE outbox SET state='acknowledged'")
    assert conn.execute(
        "SELECT COUNT(*) FROM outbox WHERE "
        "state != 'acknowledged'").fetchone()[0] == 0
    stats["outbox_drain_s"] = time.perf_counter() - t
    verdict = conn.execute(
        "PRAGMA integrity_check").fetchone()[0]
    assert verdict == "ok"
    conn.close()
    db.unlink(missing_ok=True)
    for side in (db.parent / (db.name + "-wal"),
                 db.parent / (db.name + "-shm")):
        side.unlink(missing_ok=True)

    # -- zip round-trip (the OO-02 leg) ------------------------
    t = time.perf_counter()
    zpath = round_dir / f"soak-{r}.zip"
    with zipfile.ZipFile(zpath, "w", zipfile.ZIP_STORED) as zf:
        for i in range(200):
            payload = bytes(
                (i * 7 + j) % 251 for j in range(4096))
            zf.writestr(f"photos/photo-{i}.jpg", payload)
    with zipfile.ZipFile(zpath) as zf:
        assert len(zf.namelist()) == 200
        assert len(zf.read(zf.namelist()[0])) == 4096
    zpath.unlink(missing_ok=True)
    stats["zip_roundtrip_s"] = time.perf_counter() - t

    # -- H02: the CONCURRENT UPLOAD leg (the service layer) ----
    # the per-round service DB: migrate the app schema, then two
    # threads race store_original on the same sha + one interleaved.
    # store_root() follows the DB path's parent/originals - the
    # per-round subdir below keeps every round's objects isolated
    # AND collectible (the OO-03 smoke exposed the leak: a shared
    # parent accumulated originals across rounds).
    t = time.perf_counter()
    import threading

    round_root = db_root / f"svc-{r}"
    round_root.mkdir(parents=True, exist_ok=True)
    service_db = round_root / "svc.db"
    env = {
        "WORKCAM_BUSINESS_DB": str(service_db),
    }
    old_env = {}
    for k, v in env.items():
        old_env[k] = os.environ.get(k)
        os.environ[k] = v
    try:
        from app import db as dbm
        from app.services import original_store

        dbm.migrate()

        data = os.urandom(4096)          # round-unique content
        sha = hashlib.sha256(data).hexdigest()
        data2 = os.urandom(2048)
        sha2 = hashlib.sha256(data2).hexdigest()

        def racer(payload, claimed):
            return original_store.store_original(payload, claimed)

        with concurrent.futures.ThreadPoolExecutor(
                max_workers=3) as ex:
            futs = [ex.submit(racer, data, sha),
                    ex.submit(racer, data, sha),
                    ex.submit(racer, data2, sha2)]
            results = [f.result() for f in futs]
        # invariants (the T04 window, closed every round):
        #  - exactly one mvp_originals row per sha
        #  - the file content hashes to the claim
        #  - a photo binding succeeds (the old crash site)
        svc = sqlite3.connect(str(service_db))
        svc.row_factory = sqlite3.Row
        n_rows = svc.execute(
            "SELECT COUNT(*) FROM mvp_originals WHERE sha256=?",
            (sha,)).fetchone()[0]
        assert n_rows == 1, f"round {r}: {n_rows} rows for the sha"
        on_disk = original_store.object_path(sha).read_bytes()
        assert hashlib.sha256(on_disk).hexdigest() == sha
        # the binding (the bare-FK crash site of the T04 finding)
        svc.execute(
            "INSERT INTO mvp_projects (project_id, owner_token, "
            "name, created_at, updated_at) VALUES "
            "('p1','t','P','0','0')")
        svc.execute(
            "INSERT INTO mvp_photos (photo_id, project_id, "
            "idempotency_key, original_sha256, "
            "original_filename, mime_type, byte_size, "
            "captured_at, received_at, device_id, created_at) "
            "VALUES ('ph1','p1','ik1',?,'f.jpg','image/jpeg',?,"
            "'0','0','d','0')", (sha, len(data)))
        svc.execute(
            "INSERT INTO mvp_photo_originals (photo_id, sha256, "
            "owner_token, bound_at) VALUES ('ph1',?,'t','0')",
            (sha,))
        svc.commit()
        n_bind = svc.execute(
            "SELECT COUNT(*) FROM mvp_photo_originals WHERE "
            "sha256=?", (sha,)).fetchone()[0]
        assert n_bind == 1
        svc.close()
        stats["concurrent_uploads_ok"] = True
        stats["concurrent_results"] = \
            [r_["idempotent_replay"] for r_ in results]
    finally:
        for k, v in old_env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v
        # the round root holds the DB AND its originals/ subdir
        shutil.rmtree(round_root, ignore_errors=True)
    stats["concurrent_upload_s"] = time.perf_counter() - t

    stats["round_s"] = time.perf_counter() - t0
    return stats


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--minutes", type=float, default=90.0)
    ap.add_argument("--out", required=True)
    ap.add_argument("--scratch",
                    default="D:/Temp/zhanlu/oo03-soak")
    args = ap.parse_args()

    scratch = pathlib.Path(args.scratch)
    if scratch.exists():
        shutil.rmtree(scratch, ignore_errors=True)
    scratch.mkdir(parents=True, exist_ok=True)
    cap = Cap("D:/")
    deadline = time.monotonic() + args.minutes * 60

    rounds: list[dict] = []
    errors: list[str] = []
    r = 0
    print(f"H02 soak start: {args.minutes} minutes", flush=True)
    while time.monotonic() < deadline:
        r += 1
        if not cap.ok():
            errors.append(f"round {r}: disk cap - stopped safely")
            break
        try:
            rounds.append(one_round(scratch, scratch, r))
            if r % 25 == 0:
                print(f"round {r} ok "
                      f"({rounds[-1]['round_s']:.3f}s)",
                      flush=True)
        except Exception as exc:               # noqa: BLE001
            import traceback
            tb = traceback.format_exc().strip().splitlines()
            errors.append(f"round {r}: {exc!r} | {tb[-1]}")
            break
        time.sleep(0.5)

    def pct(vals, p):
        if not vals:
            return None
        vals = sorted(vals)
        k = max(0, min(len(vals) - 1,
                       int(round(p / 100 * (len(vals) - 1)))))
        return vals[k]

    def summarize(key):
        vals = [x[key] for x in rounds if key in x]
        return {
            "n": len(vals),
            "p50": pct(vals, 50), "p95": pct(vals, 95),
            "p99": pct(vals, 99), "max": max(vals) if vals else None,
            "mean": statistics.fmean(vals) if vals else None,
        }

    report = {
        "task": "DEEP-TECH-OFFENSIVE-03 H02 (the concurrent-upload soak)",
        "env": "Windows desktop, Python 3.12, the REAL app service "
               "layer (store_original under 3 racing threads/round), "
               "disk-capped",
        "minutes_requested": args.minutes,
        "rounds_completed": len(rounds),
        "concurrent_leg_all_ok": all(
            x.get("concurrent_uploads_ok") for x in rounds),
        "errors": errors,
        "disk_free_gb_at_end":
            shutil.disk_usage("D:/").free / 1024**3,
        "latency_s": {
            "write_batch": summarize("write_batch_s"),
            "read_sweep": summarize("read_sweep_s"),
            "outbox_drain": summarize("outbox_drain_s"),
            "zip_roundtrip": summarize("zip_roundtrip_s"),
            "concurrent_upload": summarize("concurrent_upload_s"),
            "round_total": summarize("round_s"),
        },
        "failure_rate": (len(errors) / (len(rounds) + len(errors))
                        if (rounds or errors) else None),
    }
    pathlib.Path(args.out).write_text(
        json.dumps(report, indent=1), encoding="utf-8")
    print(f"H02 soak done: {len(rounds)} rounds, "
          f"{len(errors)} errors -> {args.out}", flush=True)


if __name__ == "__main__":
    main()
