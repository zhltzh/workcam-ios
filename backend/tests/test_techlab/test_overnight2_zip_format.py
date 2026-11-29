"""OVERNIGHT-02 verification helper: reproduce the Swift Archive
writer's EXACT byte layout, then open the result with a REAL
zipfile reader and verify the evpack/2.0 manifest. This pins the
client-side ZIP format (EvidenceZipExporter.swift) against an
independent reader.

Run from backend/: python -m pytest tests/test_techlab/
test_overnight2_zip_format.py
"""
from __future__ import annotations

import hashlib
import io
import json
import struct
import zipfile


def build_zip(entries):
    """The byte-exact twin of Archive in
    Features/Reports/EvidenceZipExporter.swift."""
    buf = io.BytesIO()
    index = []
    for name, data in entries:
        offset = buf.tell()
        # CRC-32/IEEE (the zlib algorithm, byte-order correct)
        import zlib
        crc = zlib.crc32(data) & 0xFFFFFFFF
        # local file header (PK\x03\x04), STORED with real sizes
        # (no data descriptor: the single-pass writer knows the
        # bytes before writing the header - simpler and a format
        # every reader accepts):
        # I(sig) H(ver) H(flags=0) H(method=0) H(time) H(date)
        # I(crc) I(csize) I(usize) H(namelen) H(extralen)
        buf.write(struct.pack(
            "<IHHHHHIIIHH",
            0x04034B50, 20, 0, 0, 0, 0,
            crc, len(data), len(data),
            len(name), 0))
        buf.write(name.encode())
        buf.write(data)
        index.append((name, crc, len(data), offset))
    cd_start = buf.tell()
    for name, crc, size, offset in index:
        buf.write(struct.pack(
            "<IHHHHHHIIIHHHHHII",
            0x02014B50, 20, 20, 0, 0, 0, 0,
            crc, size, size,
            len(name), 0, 0, 0, 0, 0,
            offset))
        buf.write(name.encode())
    cd_size = buf.tell() - cd_start
    buf.write(struct.pack(
        "<IHHHHIIH",
        0x06054B50, 0, 0,
        len(index), len(index),
        cd_size, cd_start, 0))
    return buf.getvalue()


def test_offline_zip_opens_in_a_real_reader():
    photo = b"\xff\xd8fake-original-bytes"
    digest = hashlib.sha256(photo).hexdigest()
    manifest = {
        "schema": "evidence-zip/2.0",
        "project": {
            "project_id": "p1",
            "name": "S",
            "site_address": "",
        },
        "exported_at": 1.0,
        "files": {
            f"originals/{digest}.jpg": {
                "sha256": digest,
                "size": len(photo),
            }
        },
    }
    zip_bytes = build_zip([
        (f"originals/{digest}.jpg", photo),
        ("manifest.json", json.dumps(manifest).encode()),
    ])

    z = zipfile.ZipFile(io.BytesIO(zip_bytes))
    names = set(z.namelist())
    assert names == {f"originals/{digest}.jpg",
                     "manifest.json"}, names
    assert z.read(f"originals/{digest}.jpg") == photo
    m = json.loads(z.read("manifest.json"))
    assert m["files"][f"originals/{digest}.jpg"][
        "sha256"] == digest
    assert z.testzip() is None        # CRCs valid in the reader


def test_local_header_shape_stored_no_descriptor():
    """The Swift writer emits STORED entries with real sizes in
    the local header (single-pass: sizes are known; no data
    descriptors - the format every independent reader accepts).
    The 0x0800 flag bit is NOT set."""
    zip_bytes = build_zip([("a.txt", b"hello")])
    assert zip_bytes[:4] == b"PK\x03\x04"        # local sig
    assert zip_bytes[6:8] == b"\x00\x00"         # flags clear
    assert b"PK\x01\x02" in zip_bytes            # central dir
    assert b"PK\x05\x06" in zip_bytes            # the EOCD
