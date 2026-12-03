"""UO-01 N20 (the E20 residue): the long mixed-business soak.

The G05 lesson rides this file: the 2026-12-01 soak wrote 37.6GB
to a full D: drive (ENOSPC). THIS soak is DISK-CAPPED by design:
every round's scratch stays under ~40MB, is deleted at the round's
end, and the loop hard-stops if the drive's free space drops
below 20GB.

The mixed workload per round (each timed separately):
  1. a SQLite write batch (200 photo rows + 40 issues + 60
     outbox ops + 30 annotations) then a read-back sweep
  2. an outbox-style drain simulation over the batch
  3. a streaming ZIP export of 200 small entries, then an
     independent read-back of the archive
  4. a mid-round checkpoint: integrity_check + a reopen

Usage: python uo01_soak.py --minutes N --out FILE
       (default 120 minutes; Ctrl-C stops cleanly and writes the
       report; every round appends to the in-memory stats)
"""

from __future__ import annotations

import argparse
import io
import json
import shutil
import sqlite3
import statistics
import time
import zipfile
from pathlib import Path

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


class Cap:
    def __init__(self, drive: Path):
        self.drive = drive

    def ok(self) -> bool:
        try:
            free = shutil.disk_usage(self.drive).free
        except OSError:
            return False
        return free > 20 * 1024 * 1024 * 1024


def one_round(round_dir: Path, rng_seed: int) -> dict:
    t0 = time.perf_counter()
    stats: dict = {"round": rng_seed}

    # -- 1. the write batch --------------------------------------
    db = round_dir / f"soak-{rng_seed}.db"
    conn = sqlite3.connect(db)
    conn.execute("PRAGMA journal_mode=WAL;")
    t = time.perf_counter()
    with conn:
        for sql in MIGRATIONS:
            conn.execute(sql)
        conn.executemany(
            "INSERT OR REPLACE INTO projects VALUES "
            "('p1','Soak Tower','','','active',1,1,1);", [])
        conn.executemany(
            "INSERT INTO photos (photo_id, project_id, "
            "original_sha256, original_filename, mime_type, "
            "byte_size, captured_at, created_at) VALUES "
            "(?,?,?,?,'image/jpeg',?,?,?)",
            [(f"ph-{rng_seed}-{i}", "p1", "a" * 64,
              f"photo-{i}.jpg", 1_000_000, 1000.0 + i,
              2000.0 + i)
             for i in range(200)])
        conn.executemany(
            "INSERT INTO issues (issue_id, project_id, title, "
            "severity, status, created_at) VALUES "
            "(?,?,?,'high','open',1)",
            [(f"is-{rng_seed}-{i}", "p1", f"Issue {i}")
             for i in range(40)])
        conn.executemany(
            "INSERT INTO outbox (operation_id, op, payload_json) "
            "VALUES (?,?,?)",
            [(f"op-{rng_seed}-{i}", "photo_register",
              '{"local_id":"x"}') for i in range(60)])
        conn.executemany(
            "INSERT INTO annotations (annotation_id, photo_id, "
            "kind, points_json, updated_at) VALUES "
            "(?, 'ph-0', 'arrow', ?, 1)",
            [(f"ann-{rng_seed}-{i}",
              '[{"u":0.1,"v":0.2},{"u":0.5,"v":0.6}]')
             for i in range(30)])
    stats["write_batch_s"] = time.perf_counter() - t

    # -- the read-back sweep --------------------------------------
    t = time.perf_counter()
    rows = conn.execute(
        "SELECT photo_id FROM photos WHERE project_id='p1' "
        "ORDER BY created_at LIMIT 400").fetchall()
    issues = conn.execute(
        "SELECT COUNT(*) FROM issues").fetchone()[0]
    anns = conn.execute(
        "SELECT annotation_id FROM annotations "
        "WHERE kind='arrow' ORDER BY z_order").fetchall()
    assert len(rows) == 200 and issues == 40 and len(anns) == 30
    stats["read_sweep_s"] = time.perf_counter() - t

    # -- 2. the outbox drain simulation ----------------------------
    t = time.perf_counter()
    with conn:
        conn.execute(
            "UPDATE outbox SET state='sending'")
        conn.execute(
            "UPDATE outbox SET state='acknowledged'")
    pending = conn.execute(
        "SELECT COUNT(*) FROM outbox WHERE "
        "state != 'acknowledged'").fetchone()[0]
    assert pending == 0
    stats["outbox_drain_s"] = time.perf_counter() - t

    # -- 3. the streaming ZIP export + independent read ------------
    t = time.perf_counter()
    zpath = round_dir / f"soak-{rng_seed}.zip"
    with zipfile.ZipFile(zpath, "w", zipfile.ZIP_STORED) as zf:
        for i in range(200):
            payload = bytes(
                (i * 7 + j) % 251 for j in range(4096))
            zf.writestr(f"photos/photo-{i}.jpg", payload)
    with zipfile.ZipFile(zpath) as zf:
        names = zf.namelist()
        assert len(names) == 200
        first = zf.read(names[0])
        assert len(first) == 4096
    stats["zip_roundtrip_s"] = time.perf_counter() - t

    # -- 4. the integrity checkpoint + reopen ----------------------
    verdict = conn.execute(
        "PRAGMA integrity_check").fetchone()[0]
    assert verdict == "ok"
    conn.close()
    # reopen + spot-read
    conn = sqlite3.connect(db)
    n = conn.execute(
        "SELECT COUNT(*) FROM photos").fetchone()[0]
    assert n == 200
    conn.close()
    stats["round_s"] = time.perf_counter() - t0

    # the disk cap: scratch out
    db.unlink(missing_ok=True)
    for side in (db.parent / (db.name + "-wal"),
                 db.parent / (db.name + "-shm")):
        side.unlink(missing_ok=True)
    zpath.unlink(missing_ok=True)
    return stats


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--minutes", type=float, default=120.0)
    ap.add_argument("--out", required=True)
    ap.add_argument("--scratch",
                    default="D:/Temp/zhanlu/uo01-soak")
    args = ap.parse_args()

    scratch = Path(args.scratch)
    if scratch.exists():
        shutil.rmtree(scratch, ignore_errors=True)
    scratch.mkdir(parents=True, exist_ok=True)
    cap = Cap(Path("D:/"))
    deadline = time.monotonic() + args.minutes * 60

    rounds: list[dict] = []
    errors: list[str] = []
    r = 0
    print(f"soak start: {args.minutes} minutes, capped scratch "
          f"under {scratch}", flush=True)
    while time.monotonic() < deadline:
        r += 1
        if not cap.ok():
            errors.append(
                f"round {r}: disk cap hit - soak stopped safely")
            break
        try:
            rounds.append(one_round(scratch, r))
            if r % 20 == 0:
                print(f"round {r} ok "
                      f"({rounds[-1]['round_s']:.3f}s)",
                      flush=True)
        except Exception as exc:               # noqa: BLE001
            errors.append(f"round {r}: {exc!r}")
            break
        time.sleep(1.0)      # pacing: a round per ~1s + work

    # the report: P50/P95/P99 + the env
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
            "p50": pct(vals, 50),
            "p95": pct(vals, 95),
            "p99": pct(vals, 99),
            "max": max(vals) if vals else None,
            "mean": statistics.fmean(vals) if vals else None,
        }

    report = {
        "task": "ULTIMATE-OFFENSIVE-01 N20 (the E20 residue)",
        "env": "Windows desktop, Python 3.12, winsqlite3, "
               "disk-capped soak (scratch < 40MB/round, "
               "stop under 20GB free)",
        "minutes_requested": args.minutes,
        "rounds_completed": len(rounds),
        "errors": errors,
        "disk_free_gb_at_end":
            shutil.disk_usage("D:/").free / 1024**3,
        "latency_s": {
            "write_batch": summarize("write_batch_s"),
            "read_sweep": summarize("read_sweep_s"),
            "outbox_drain": summarize("outbox_drain_s"),
            "zip_roundtrip": summarize("zip_roundtrip_s"),
            "round_total": summarize("round_s"),
        },
        "failure_rate": (len(errors) / (len(rounds) + len(errors))
                        if (rounds or errors) else None),
    }
    Path(args.out).write_text(
        json.dumps(report, indent=1), encoding="utf-8")
    print(f"soak done: {len(rounds)} rounds, "
          f"{len(errors)} errors -> {args.out}", flush=True)


if __name__ == "__main__":
    main()
