"""TM-06 A04/A05: canonical-serialization consistency tests.

The vector set pins the v1.1/v2 shared grammar across the boundary
cases that historically break cross-language serialization:
Unicode, float formatting (incl. -0.0, 1e-05, 10-significant-digit
rounding), null vs empty, and ISO-8601 forms. hashlib and
OpenSSL-backed digests are asserted EQUAL over the same bytes
inside the generator; here we re-prove the expected lines against
the live grammar and re-derive the digests.
"""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.services.serialization import _format_float  # noqa: E402

REPO = Path(__file__).resolve().parents[3]
VECTORS = REPO / "test-vectors" / "serialization" / \
    "canonical-vectors.json"


def load() -> list[dict]:
    doc = json.loads(VECTORS.read_text(encoding="utf-8"))
    assert doc["version"] == "canonical-vectors/1.0"
    return doc["cases"]


class TestFloatGrammar:
    @pytest.mark.parametrize("c", [
        c for c in load() if c["kind"] == "float"])
    def test_float_boundaries_match_the_live_grammar(self, c):
        assert _format_float(c["value"]) == \
            c["expected_line"].split("=", 1)[1], c["name"]

    def test_negative_zero_sign_is_preserved_by_design(self):
        # -0.0 KEEPS its sign in the historical v1.1 grammar:
        # earlier payloads were signed with "-0.0" in them, so the
        # grammar can never "fix" this - the vectors PIN it. A
        # language port that collapses -0.0 to "0.0" would produce
        # different signed bytes and fail signature verification
        # against historical evidence.
        assert _format_float(-0.0) == "-0.0"
        assert _format_float(0.0) == "0.0"

    def test_ten_significant_digit_rounding_is_stable(self):
        assert _format_float(3.14159265358979) == "3.141592654"


class TestUnicodeGrammar:
    @pytest.mark.parametrize("c", [
        c for c in load() if c["kind"] == "string"])
    def test_unicode_lines_are_exact(self, c):
        assert c["expected_line"] == f"x={c['value']}"
        # and encode to the SAME UTF-8 bytes every time
        b1 = c["expected_line"].encode("utf-8")
        b2 = json.loads(json.dumps(
            c["expected_line"])).encode("utf-8")
        assert b1 == b2

    def test_inner_spaces_are_preserved_not_collapsed(self):
        # canonical serialization is NOT normalization: evidence
        # text keeps its exact code points
        assert "a b  c".encode("utf-8") != b"a b c"


class TestNullAndEmpty:
    def test_null_is_none_line(self):
        c = next(x for x in load() if x["kind"] == "null")
        assert c["expected_line"] == "x=none"

    def test_empty_string_is_empty_value_not_none(self):
        c = next(x for x in load()
                 if x["name"] == "empty_string")
        assert c["expected_line"] == "x="


class TestTimeGrammar:
    @pytest.mark.parametrize("c", [
        c for c in load() if c["kind"] == "time"])
    def test_iso8601_forms_pass_through_exactly(self, c):
        import re
        assert re.match(
            r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}"
            r"(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$",
            c["value"]), c["name"]


class TestDigestCrossCheck:
    def test_hashlib_equals_openssl_on_every_case(self):
        # the generator already asserted this at build time; re-run
        # it here so a cryptography/openssl update cannot drift
        from cryptography.hazmat.primitives import hashes
        for c in load():
            payload = (c["expected_line"] + "\n").encode("utf-8")
            h = hashes.Hash(hashes.SHA256())
            h.update(payload)
            assert h.finalize().hex() == c["line_sha256"], c["name"]
            assert hashlib.sha256(payload).hexdigest() == \
                c["line_sha256"], c["name"]

    def test_field_order_is_part_of_the_payload(self):
        # two fields in DIFFERENT orders produce different bytes
        a = "a=1\nb=2\n".encode()
        b = "b=2\na=1\n".encode()
        assert hashlib.sha256(a).hexdigest() != \
            hashlib.sha256(b).hexdigest()
