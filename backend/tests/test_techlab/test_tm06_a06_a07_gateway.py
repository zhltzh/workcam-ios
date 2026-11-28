"""TM-06 A06/A07 tests: version gateway - unknown-version refusal
and historical compatibility. Historical payloads route through
the EXISTING trusted paths untouched; candidates are labeled;
unknown versions parse-but-refuse."""

from __future__ import annotations

import base64
import hashlib
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.models.capture import SignatureManifest  # noqa: E402
from app.services.serialization import (  # noqa: E402
    canonical_payload,
)
from techlab.evidence_v2 import (  # noqa: E402
    CandidateV2Context,
    GatewayError,
    ProtocolVersion,
    assert_signable_version,
    export_stable,
    sniff_version,
    verify_candidate_v2,
    verify_stable,
)
from tests.test_techlab.test_tm06_evidence_v2_candidate import (  # noqa
    present_ctx as v2_ctx,
)


MANIFEST = SignatureManifest(
    version="1.1", record_id="rec-gw",
    sequence_number=1, previous_record_hash=None,
    photo_hash="aa" * 32,
    capture_timestamp="2026-11-29T00:00:00+00:00",
    device_reported_time="2026-11-28T23:59:59+00:00",
    device_id="dev-gw", location=None,
    signature="sig", public_key="pk")


class TestSniffing:
    def test_v1_v1_1_and_candidate_route_by_domain_line(self):
        p = canonical_payload(MANIFEST)
        assert sniff_version(p) == ProtocolVersion.V1_1
        old = MANIFEST.model_copy(update={"version": "1.0"})
        assert sniff_version(canonical_payload(old)) \
            == ProtocolVersion.V1
        # candidate v2 payload (context canonical)
        from techlab.evidence_v2.candidate import (
            FIELD_ORDER_V2, _line, DOMAIN_SEPARATOR_V2)
        raw = ("\n".join([DOMAIN_SEPARATOR_V2] + [
            _line(f, getattr(v2_ctx(), f))
            for f in FIELD_ORDER_V2]) + "\n").encode()
        assert sniff_version(raw) == ProtocolVersion.V2_CANDIDATE

    def test_unknown_future_version_sniffs_as_unknown(self):
        future = b"WorkCam-Sig-v3-EXPERIMENTAL\nphoto_hash=...\n"
        assert sniff_version(future) == ProtocolVersion.UNKNOWN

    def test_non_evidence_payload_refused_by_name(self):
        with pytest.raises(GatewayError) as ei:
            sniff_version(b"random bytes\nnot evidence\n")
        assert ei.value.reason == "not_an_evidence_payload"

    def test_empty_payload_refused(self):
        with pytest.raises(GatewayError) as ei:
            sniff_version(b"")
        assert ei.value.reason == "empty_payload"


class TestA06UnknownVersion:
    def test_unknown_version_parses_but_refuses_signing(self):
        assert_signable_version(ProtocolVersion.V1)      # stable ok
        assert_signable_version(ProtocolVersion.V2_CANDIDATE)
        with pytest.raises(GatewayError) as ei:
            assert_signable_version(ProtocolVersion.UNKNOWN)
        assert ei.value.reason == "unknown_protocol_version"
        assert "parses as data" in str(ei.value)

    def test_sniffing_a_future_payload_never_verifies(self):
        # the gateway refuses before any interpretation of the body
        future = b"WorkCam-Sig-v9\n..."
        version = sniff_version(future)
        with pytest.raises(GatewayError) as ei:
            verify_stable(future, lambda m: True,
                          lambda m: True)
        assert ei.value.reason == "not_a_stable_payload"


class TestA07HistoricalCompat:
    def test_stable_payload_routes_to_existing_paths(self):
        p = canonical_payload(MANIFEST)
        result = verify_stable(
            p, verify_v1=lambda m: True, verify_v1_1=lambda m: True)
        assert result["version"] == "1.1"
        assert "stable 1.1 verifier" in result["routed_to"]

    def test_export_is_verbatim_and_reverifiable(self):
        export = export_stable(MANIFEST)
        # the canonical bytes survive the round trip byte-exact
        payload_back = base64.b64decode(
            export["canonical_payload_b64"])
        assert payload_back == canonical_payload(MANIFEST)
        assert hashlib.sha256(payload_back).hexdigest() == \
            export["canonical_sha256"]
        # the manifest round-trips through the stable schema
        back = SignatureManifest.model_validate(
            export["manifest"])
        assert back == MANIFEST
        assert "unchanged" in export["note"]

    def test_candidate_verification_is_labeled_everywhere(self):
        result = verify_candidate_v2(v2_ctx())
        assert result["candidate"] is True
        assert "CANDIDATE" in result["note"]
        assert result["version"] == "2.0-candidate"

    def test_candidate_validation_failure_wraps_as_gateway(self):
        bad = CandidateV2Context(**{
            **v2_ctx().__dict__,
            "protocol": "3.0"})
        with pytest.raises(GatewayError) as ei:
            verify_candidate_v2(bad)
        assert ei.value.reason == "candidate_rejected"
