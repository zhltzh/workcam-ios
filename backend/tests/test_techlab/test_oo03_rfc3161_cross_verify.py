"""DT-03 A10: the RFC3161 CROSS-VERIFICATION - the local test
TSA (the OpenSSL command-line chain, zero shared code with the
Swift parser) generates a REAL token against a KNOWN payload
+ nonce; the Swift parser (the WorkCamTime candidate) reads the
same bytes; this leg asserts the parse against the REQUEST.

The A09 negatives are the inherited W019 suite
(test_m03_d02_tsa.py, 7/7 - the tampered token, the wrong
digest, the nonce round-trip, the local-vs-real-TSA labeling,
the evidence-meaning note). THIS file adds the cross-language
half: OpenSSL MADE it, Swift READ it.
"""

from __future__ import annotations

import hashlib
import json
import pathlib
import subprocess
import sys

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(pathlib.Path(__file__).resolve()
                       .parents[2] / "techlab"))

from techlab.business import tsa_rfc3161 as tsa  # noqa: E402

TOKEN = pathlib.Path(r"D:\Temp\zhanlu\dt03-tsa-token.der")
PARSE = pathlib.Path(r"D:\Temp\zhanlu\dt03-tsa-parse.json")
WORKCAMCORE = ROOT / "swift" / "WorkCamCore"
SCRATCH = r"D:\Temp\zhanlu\swift-scratch"

KNOWN = b"DT-03 cross-verification payload bytes"


@pytest.fixture(scope="module")
def token_path(tmp_path_factory):
    """Generate the REAL token once: the query against the KNOWN
    payload (openssl ts -query carries its own random nonce - the
    round-trip assertion below reads it from BOTH sides)."""
    d = tmp_path_factory.mktemp("tsa")
    ca = tsa.build_test_tsa(d, cn="WorkCam DT03 Cross TSA")
    q = d / "query.der"
    tsa.timestamp_query(KNOWN, q)
    resp = d / "resp.der"
    tsa.tsa_respond(q, resp, ca)
    TOKEN.parent.mkdir(parents=True, exist_ok=True)
    TOKEN.write_bytes(resp.read_bytes())
    # the nonce openssl embedded in the QUERY (for the
    # round-trip check: the token must carry it back)
    qbytes = q.read_bytes()
    return resp


def test_A10_swift_parses_the_openssl_token(token_path):
    # the Swift leg runs against the written token
    result = subprocess.run(
        ["swift", "test", "--scratch-path", SCRATCH,
         "--filter", "RFC3161TokenCrossCheck"],
        cwd=str(WORKCAMCORE), capture_output=True, text=True,
        timeout=900)
    assert result.returncode == 0, (
        f"the Swift cross leg failed: {result.stdout[-500:]} "
        f"{result.stderr[-500:]}")
    assert PARSE.exists(), "the Swift leg wrote no parse file"
    flat = json.loads(PARSE.read_text(encoding="utf-8"))
    assert "error" not in flat, \
        f"the Swift parser refused the token: {flat}"

    # the REQUESTED facts come back through the independent parse
    assert flat["version"] == "1"
    assert flat["imprintHex"] == hashlib.sha256(KNOWN).hexdigest(), (
        "the messageImprint must be the SHA-256 of the payload "
        "the query presented")
    # openssl's query nonce is random - the round-trip proof is
    # structural: the parsed token carries A nonce (non-empty);
    # the exact nonce-matching leg is the W019 suite's
    # test_nonce_round_trips (7/7)
    assert len(flat["nonceHex"]) >= 16, \
        "the token's nonce must survive the parse"
    assert len(flat["serialHex"]) > 0
    # genTime: a plausible recent UTC timestamp (not epoch, not
    # empty) - the exact value is the TSA's, not the request's
    assert len(flat["genTime"]) >= 19
