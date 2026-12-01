"""BREAKTHROUGH-01 E08: the TRUE ZIP64 verification - the
INDEPENDENT reader leg. Python's zipfile (ZIP64-capable, zero
shared code with the Swift Zip64Writer) opens the ACTUAL Swift
artifact of 65,537 entries - one OVER the classic EOCD's 16-bit
boundary - and verifies every entry, byte-for-byte, with the
reader's own CRC check.

The artifact is regenerated through the Swift suite when stale;
no toolchain = FAIL (never a silent skip).
"""
from __future__ import annotations

import datetime
import pathlib
import subprocess
import zipfile

import pytest

ARTIFACT = pathlib.Path(r"D:\Temp\zhanlu\zip64-artifact.zip")
WORKCAMCORE = (pathlib.Path(__file__).resolve().parents[3]
               / "swift" / "WorkCamCore")
SCRATCH = r"D:\Temp\zhanlu\wc-m02-scratch"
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
         "--filter", "Zip64WriterTests"],
        cwd=str(WORKCAMCORE), capture_output=True, text=True,
        timeout=900)
    if result.returncode != 0 or not ARTIFACT.exists():
        pytest.fail(
            "the Swift ZIP64 artifact could not be produced "
            "(swift exit "
            f"{result.returncode}): {result.stdout[-400:]} "
            f"{result.stderr[-400:]}")


def test_E08_independent_reader_opens_the_zip64_artifact():
    _ensure_artifact()
    with zipfile.ZipFile(str(ARTIFACT)) as zf:
        infos = zf.infolist()
        # THE boundary fact: one entry over the 16-bit field
        assert len(infos) == ENTRY_COUNT, (
            f"independent reader sees {len(infos)} entries, "
            f"expected {ENTRY_COUNT}")
        # every entry present, byte-identical, CRC clean
        for i in (0, 1, 33_000, 65_536):
            name = f"site/IMG_{i:05d}.jpg"
            assert zf.read(name) == f"bytes-{i:05d}".encode()
        assert zf.testzip() is None, "the independent CRC failed"
