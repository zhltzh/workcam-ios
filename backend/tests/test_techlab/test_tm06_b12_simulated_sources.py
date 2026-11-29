"""TM-06 B12: simulated-location + external-accessory source
marking - the honest-label contract across BOTH languages.

  - the source vocabulary is CLOSED and identical in Swift
    (CaptureLocationSource) and Python (VALID_SOURCES): the two
    new labels - simulated, external_accessory - are first-class
  - a SIMULATED location can be SIGNED (honest absence of a real
    fix is better than an unlabeled one) but the label rides IN
    the signed bytes: it can never be edited to a real-looking
    source without breaking the signature
  - an invented source string is a named refusal on both sides
"""

from __future__ import annotations

import base64
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.capture.capture_context import (  # noqa: E402
    VALID_SOURCES,
    validate_for_signing,
)
from techlab.evidence_v2 import (  # noqa: E402
    CandidateV2Error,
    sign_v2,
)
from techlab.evidence_v2.candidate import (  # noqa: E402
    VALID_SOURCES as V2_SOURCES,
)
from tests.test_techlab.test_tm06_evidence_v2_candidate import (  # noqa: E402
    present_ctx,
)


class TestVocabularyClosed:
    def test_the_two_new_labels_exist(self):
        assert "simulated" in VALID_SOURCES
        assert "external_accessory" in VALID_SOURCES

    def test_python_context_and_v2_share_one_vocabulary(self):
        assert VALID_SOURCES == V2_SOURCES

    def test_invented_source_refused_in_v2(self):
        import dataclasses
        evil = dataclasses.replace(present_ctx(),
                                    location_source="gps_magic")
        from techlab.evidence_v2.candidate import canonical_payload_v2
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(evil)
        assert ei.value.reason == "unknown_location_source"


class TestSimulatedSigning:
    def test_simulated_source_is_singed_verbatim(self):
        """The B12 red line: a simulated fix CAN be captured and
        signed - the honest label is INSIDE the signed bytes."""
        import dataclasses
        ctx = dataclasses.replace(present_ctx(),
                                  location_source="simulated")
        from techlab.evidence_v2.candidate import canonical_payload_v2
        payload = canonical_payload_v2(ctx)
        assert b"location_source=simulated" in payload

        # the full sign/verify cycle carries the label
        from cryptography.hazmat.primitives import hashes
        from cryptography.hazmat.primitives.asymmetric import ec
        key = ec.generate_private_key(ec.SECP256R1())
        signed = sign_v2(ctx, key)
        der = base64.b64decode(signed["signature_der_b64"])
        from techlab.evidence_v2 import verify_v2
        assert verify_v2(ctx, der, key.public_key())

        # TAMPERING the label to a real-looking source breaks the
        # signature - the honesty is cryptographic, not editorial
        forged = dataclasses.replace(ctx,
                                     location_source="core_location_gnss")
        assert not verify_v2(forged, der, key.public_key())

    def test_external_accessory_signed_verbatim(self):
        import dataclasses
        ctx = dataclasses.replace(
            present_ctx(),
            location_source="external_accessory")
        from techlab.evidence_v2.candidate import canonical_payload_v2
        payload = canonical_payload_v2(ctx)
        assert b"location_source=external_accessory" in payload


class TestContextSide:
    def test_context_gate_accepts_the_new_sources(self):
        import json
        base = json.loads(json.dumps({
            "context_schema": "capture-context/1",
            "photo_id": "ph-b12",
            "capture_session_id": "sess-b12",
            "sample_time": 1760000000,
            "sample_time_trust": "device_claimed",
            "location": {
                "kind": "present",
                "latitude": 40.0,
                "longitude": -3.0,
                "accuracy_m": 5,
                "source": "simulated",
                "fix_time": 1759999995,
            },
            "device_model": None,
        }))
        validate_for_signing(base)       # accepted

        base["location"]["source"] = "external_accessory"
        validate_for_signing(base)       # accepted too

        base["location"]["source"] = "invented"
        with pytest.raises(Exception):
            validate_for_signing(base)   # refused
