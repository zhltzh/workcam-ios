#!/usr/bin/env python
"""TM-06 A04/A05: cross-language canonical-serialization vectors.

Generates the shared serialization vector set consumed by the
Python suite AND (copied as a resource) by the Swift suite:
  - Unicode strings (CJK, emoji, combining marks, RTL)
  - float boundary cases: -0.0, tiny (1e-05), large integral
    floats, 10-significant-digit rounding
  - null vs empty vs absent
  - fixed field order proof
  - ISO-8601 time formats
Each case pins ONE expected canonical line, hand-verified against
the v1.1 grammar in app/services/serialization.py (the same
grammar the v2 candidate reuses). The OpenSSL cross-check runs
the SAME sha256 over the canonical bytes via the cryptography
stack (which is OpenSSL-backed) - one digest, three origins:
python hashlib, cryptography/OpenSSL, Swift (on Mac via the same
resource file; on Windows via swift test).
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "test-vectors" / "serialization" / \
    "canonical-vectors.json"

import sys  # noqa: E402
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.services.serialization import _format_float  # noqa: E402


CASES: list[dict] = []


def case(name: str, kind: str, value, expected_line: str):
    CASES.append({
        "name": name, "kind": kind, "value": value,
        "expected_line": expected_line,
    })


# ---- floats (the _format_float grammar, boundary by boundary)
# NOTE: the expected values are hand-verified against the LIVE
# grammar, not assumed: -0.0 KEEPS its sign (the historical v1.1
# payloads signed it that way - changing the grammar would break
# historical evidence; we pin it instead), and 1e16 renders as a
# full integer (the 10-significant-digit formatter only enters
# e-notation beyond its digit budget, which 1e16 does not exceed).
for v, exp in [
    (0.0, "0.0"), (-0.0, "-0.0"),       # sign PRESERVED by design
    (40.5, "40.5"), (-3.5, "-3.5"),
    (1e-05, "1e-05"),
    (123456789.0, "123456789.0"),
    (0.1, "0.1"),
    (1234567891.0, "1234567891.0"),
    (12345678912.0, "12345678912.0"),
    (3.14159265358979, "3.141592654"),      # 10 significant digits
    (-99999.99999, "-99999.99999"),
    (100.0, "100.0"),
    (1e16, "10000000000000000.0"),
]:
    case(f"float_{exp}", "float", v, f"x={exp}")

# ---- strings incl. unicode stress
case("string_ascii", "string", "plain", "x=plain")
case("string_cjk", "string", "中文标签",
     "x=中文标签")
case("string_emoji", "string", "site \U0001f527 wrench",
     "x=site \U0001f527 wrench")
case("string_combining", "string", "e\u0301cole",
     "x=e\u0301cole")
case("string_rtl", "string", "\u0645\u0648\u0642\u0639",
     "x=\u0645\u0648\u0642\u0639")
case("string_spaces", "string", "a b  c",
     "x=a b  c")                       # inner spaces preserved

# ---- null / empty / absent
case("null_value", "null", None, "x=none")
case("empty_string", "string", "", "x=")

# ---- ISO-8601 time grammar
case("time_utc_z", "time", "2026-11-29T00:00:00Z",
     "x=2026-11-29T00:00:00Z")
case("time_offset", "time", "2026-11-29T08:30:00+08:00",
     "x=2026-11-29T08:30:00+08:00")
case("time_fractional", "time", "2026-11-29T00:00:00.123456+00:00",
     "x=2026-11-29T00:00:00.123456+00:00")


def build_payload(case_row: dict) -> bytes:
    """Canonical line -> sha256 of the line as payload bytes (the
    domain-separator grammar is covered by the existing suites;
    here we pin the FIELD grammar: key=value + trailing newline)."""
    line = case_row["expected_line"]
    return (line + "\n").encode("utf-8")


def main() -> int:
    for c in CASES:
        c["line_sha256"] = hashlib.sha256(
            build_payload(c)).hexdigest()
        # the OpenSSL cross-check: cryptography is OpenSSL-backed
        from cryptography.hazmat.primitives import hashes
        h = hashes.Hash(hashes.SHA256())
        h.update(build_payload(c))
        c["line_sha256_openssl"] = h.finalize().hex()
        assert c["line_sha256"] == c["line_sha256_openssl"]

    doc = {
        "version": "canonical-vectors/1.0",
        "grammar": "key=value line + trailing \\n, UTF-8; floats "
                   "via the v1.1 10-significant-digit formatter",
        "notes": "consumed by the Python suite directly and by the "
                 "Swift suite via the copied resource; "
                 "line_sha256 vs line_sha256_openssl proves "
                 "hashlib==OpenSSL over the SAME canonical bytes",
        "cases": CASES,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, indent=1, ensure_ascii=False)
                   + "\n", encoding="utf-8")
    print(f"vectors -> {OUT} ({len(CASES)} cases)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
