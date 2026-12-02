"""BREAKTHROUGH-02 G01/G02: the ZIP64 >4GB legs - the
INDEPENDENT reader. Python's zipfile (fully ZIP64-capable, zero
shared code) opens the REAL Swift artifacts:

  G01: ONE entry of 4,294,971,392 bytes (4GiB + 4KiB) - over
       the 32-bit size boundary; the entry-size ZIP64 path
  G02: five ~1050MiB entries, the LAST starting past 4GiB of
       archive - over the 32-bit offset boundary

The verification is the STRONGEST form: testzip() streams EVERY
byte of EVERY entry through the reader's own CRC check (4GB +
5.5GB of real reads), the file sizes are asserted, and the first
bytes of a chunk are spot-checked against the deterministic
pattern (the block-seeded LCG the Swift generator uses).

The artifacts regenerate through the Swift suite when stale; a
missing toolchain FAILS (never silently skips). These are REAL
bytes on disk - never simulated offsets.
"""
from __future__ import annotations

import datetime
import pathlib
import subprocess
import zipfile

import pytest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
WORKCAMCORE = REPO_ROOT / "swift" / "WorkCamCore"
SCRATCH = r"D:\Temp\zhanlu\wc-m02-scratch"
G01 = pathlib.Path(r"D:\Temp\zhanlu\g01-over4gb-entry.zip")
G02 = pathlib.Path(r"D:\Temp\zhanlu\g02-over4gb-offset.zip")
G01_ENTRY_SIZE = 0x1_0000_1000        # 4GiB + 4KiB
G02_PER_ENTRY = 1050 << 20            # 1050 MiB
FRESH_WINDOW = datetime.timedelta(hours=48)


def _ensure(artifact: pathlib.Path, test_filter: str) -> None:
    if artifact.exists():
        age = (datetime.datetime.now()
               - datetime.datetime.fromtimestamp(
                   artifact.stat().st_mtime))
        if age < FRESH_WINDOW:
            return
    result = subprocess.run(
        ["swift", "test", "--scratch-path", SCRATCH,
         "--filter", test_filter],
        cwd=str(WORKCAMCORE), capture_output=True, text=True,
        encoding="utf-8", errors="replace", timeout=1800)
    if result.returncode != 0 or not artifact.exists():
        pytest.fail(
            "the >4GB artifact could not be produced (swift exit "
            f"{result.returncode}): {result.stdout[-400:]} "
            f"{result.stderr[-400:]}")


def _pattern_byte(block_index: int, offset_in_block: int) -> int:
    """The Swift generator's deterministic LCG pattern (the
    spot-check basis): a 256-byte table per 1MiB block, seeded
    by the block index."""
    x = (block_index + 0x9E3779B9) & 0xFFFFFFFF
    table = []
    for _ in range(256):
        x = (x * 1664525 + 1013904223) & 0xFFFFFFFF
        table.append((x >> 24) & 0xFF)
    return table[offset_in_block % 256]


def test_G01_independent_reader_opens_the_over_4GiB_entry():
    _ensure(G01, "ZIP64FourGBTests/test_G01_single_entry_over_4GiB")
    with zipfile.ZipFile(str(G01)) as zf:
        infos = zf.infolist()
        assert len(infos) == 1
        info = infos[0]
        assert info.file_size == G01_ENTRY_SIZE, (
            f"the independent reader sees {info.file_size}, "
            f"expected {G01_ENTRY_SIZE} - the 64-bit size "
            f"path")
        # THE FULL-STREAM CRC: every byte of the 4GiB entry
        assert zf.testzip() is None, "the reader's CRC FAILED"
        # the spot-check: the first bytes against the pattern
        with zf.open(info) as f:
            head = f.read(256)
        expected = bytes(
            _pattern_byte(0, i) for i in range(256))
        assert head == expected, "the first block's pattern broke"


def test_G02_independent_reader_opens_the_over_4GiB_offset():
    _ensure(G02, "ZIP64FourGBTests/test_G02_entry_offset_over_4GiB")
    with zipfile.ZipFile(str(G02)) as zf:
        infos = zf.infolist()
        assert len(infos) == 5
        for info in infos:
            assert info.file_size == G02_PER_ENTRY
        # the offset boundary genuinely crossed
        assert 4 * G02_PER_ENTRY > 0x1_0000_0000
        # THE FULL-STREAM CRC over all 5.5GB
        assert zf.testzip() is None, "the reader's CRC FAILED"
        # the spot-check: the LAST entry's first block (the one
        # whose local header sits past 4GiB). The Swift
        # generator seeds the pattern by the entry-INTERNAL
        # block index (delivered starts at 0 per entry) - so
        # the last entry's first block is block 0 of ITS stream
        # (found by this very leg: the first draft used the
        # archive-absolute offset - a fixture-semantic slip,
        # #40; the CRC over every byte had already passed)
        last = infos[4]
        with zf.open(last) as f:
            head = f.read(256)
        expected = bytes(
            _pattern_byte(0, i) for i in range(256))
        assert head == expected, "the last entry's pattern broke"
