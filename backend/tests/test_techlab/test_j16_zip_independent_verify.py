"""J16 (MARATHON-02): the ZIP artifact's INDEPENDENT verification.

The Swift ZipWriter (WorkCamEvidence) writes a REAL .zip through
ZipArtifactJ16Tests on the Windows toolchain; THIS test opens the
same bytes with Python's zipfile - an implementation sharing
zero code with the Swift writer - and checks every entry
byte-for-byte. That is the J16 contract: an actual Swift
artifact verified by an independent reader.

If the artifact is missing or stale, the test regenerates it by
running the Swift suite once. If the toolchain is absent the test
FAILS (never silently skips - the discipline: an unrun
verification is not a verification).
"""
from __future__ import annotations

import datetime
import pathlib
import subprocess
import zipfile

import pytest

ARTIFACT = pathlib.Path(r"D:\Temp\zhanlu\j16-artifact.zip")
WORKCAMCORE = (pathlib.Path(__file__).resolve().parents[3]
               / "swift" / "WorkCamCore")
SCRATCH = r"D:\Temp\zhanlu\wc-m02-scratch"
FRESH_WINDOW = datetime.timedelta(hours=48)


def _ensure_artifact() -> None:
    if ARTIFACT.exists():
        age = datetime.datetime.now() - datetime.datetime.fromtimestamp(
            ARTIFACT.stat().st_mtime)
        if age < FRESH_WINDOW:
            return
    ARTIFACT.parent.mkdir(parents=True, exist_ok=True)
    result = subprocess.run(
        ["swift", "test", "--scratch-path", SCRATCH,
         "--filter", "ZipArtifactJ16Tests"],
        cwd=str(WORKCAMCORE), capture_output=True, text=True,
        timeout=600)
    if result.returncode != 0 or not ARTIFACT.exists():
        pytest.fail(
            "the Swift artifact could not be produced - the J16 "
            "verification cannot run without ACTUAL Swift bytes "
            f"(swift exit {result.returncode}): "
            f"{result.stdout[-400:]} {result.stderr[-400:]}")


def test_j16_swift_artifact_read_by_an_independent_reader():
    _ensure_artifact()
    with zipfile.ZipFile(str(ARTIFACT)) as zf:
        names = zf.namelist()
        assert sorted(names) == sorted([
            "manifest.json",
            "照片/IMG_0001.jpg",
            "evidence/photo-1.sha256",
        ]), f"independent reader disagrees on entries: {names}"

        # byte-for-byte: the manifest
        assert zf.read("manifest.json") == \
            b'{"format":"evpack/2.0","photos":3}'

        # byte-for-byte: the 512-byte synthetic payload (i % 251)
        # under a NON-ASCII name (the UTF-8 flag leg)
        got = zf.read("照片/IMG_0001.jpg")
        assert got == bytes(i % 251 for i in range(512))
        assert len(got) == 512

        # byte-for-byte: the evidence digest
        assert zf.read("evidence/photo-1.sha256") == b"aa11bb22cc33"

        # the CRC integrity check the independent reader runs
        assert zf.testzip() is None, "the independent CRC FAILED"
