"""OVERNIGHT-OFFENSIVE-02 O04: the STREAMING writer's count
boundary - the independent reader leg. Python's zipfile (zero
shared code with the Swift StreamingZipArchive) opens the
ACTUAL streaming artifact of 65,537 entries and verifies the
count, spot bytes, and the reader's own CRC.

The in-memory leg (test_e08) covers Zip64Writer; THIS file
covers the STREAMING path - the writer the product's evidence
export actually uses. The artifact is regenerated through the
Swift suite when stale; no toolchain = FAIL (never a silent
skip).
"""
from __future__ import annotations

import datetime
import pathlib
import subprocess
import zipfile

import pytest

ARTIFACT = pathlib.Path(r"D:\Temp\zhanlu\oo02-stream-count.zip")
WORKCAMCORE = (pathlib.Path(__file__).resolve().parents[3]
               / "swift" / "WorkCamCore")
SCRATCH = r"D:\Temp\zhanlu\swift-scratch"
FRESH_WINDOW = datetime.timedelta(hours=48)
ENTRY_COUNT = 65_537


def _ensure_artifact() -> None:
    if ARTIFACT.exists():
        age = datetime.datetime.now() - datetime.datetime.fromtimestamp(
            ARTIFACT.stat().st_mtime)
        if age < FRESH_WINDOW:
            return
    ARTIFACT.parent.mkdir(parents=True, exist_ok=True)
    result = subprocess.run(
        ["swift", "test", "--scratch-path", SCRATCH,
         "--filter", "StreamingZipCountBoundary"],
        cwd=str(WORKCAMCORE), capture_output=True, text=True,
        timeout=900)
    if result.returncode != 0 or not ARTIFACT.exists():
        pytest.fail(
            "the streaming count artifact could not be produced "
            f"(swift exit {result.returncode}): "
            f"{result.stdout[-400:]} {result.stderr[-400:]}")


def test_O04_independent_reader_opens_the_streaming_zip64():
    _ensure_artifact()
    with zipfile.ZipFile(str(ARTIFACT)) as zf:
        infos = zf.infolist()
        assert len(infos) == ENTRY_COUNT, (
            f"independent reader sees {len(infos)} entries on the "
            f"STREAMING artifact, expected {ENTRY_COUNT}")
        for i in (0, 1, 33_000, 65_536):
            name = f"site/IMG_{i:05d}.jpg"
            assert zf.read(name) == f"bytes-{i:05d}".encode()
        assert zf.testzip() is None, "the independent CRC failed"
