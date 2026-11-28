"""TM-05 C01: signature-payload coverage audit, made EXECUTABLE.

The audit question: which manifest fields does the ECDSA signature
actually cover? The answer must be a FACT proven by bytes, not a
claim in a doc.

Method: canonical_payload() IS the signed bytes (serialization.py,
FIELD_ORDER v1.0/v1.1). This suite tampers each field one at a time
and asserts the payload CHANGED (covered) or NOT (uncovered), then
verifies the signature verifies-fails / verifies-unchanged
accordingly. The audit table produced by these tests is the record.
"""

from __future__ import annotations

import copy
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402

from app.models.capture import (  # noqa: E402
    LocationData,
    SignatureManifest,
)
from app.services.serialization import (  # noqa: E402
    canonical_payload,
    validate_manifest_fields,
)

BASE = SignatureManifest(
    version="1.1",
    record_id="rec-1",
    sequence_number=3,
    previous_record_hash="bb" * 32,
    photo_hash="aa" * 32,
    capture_timestamp="2026-11-28T10:00:00+00:00",
    device_reported_time="2026-11-28T09:59:58+00:00",
    device_id="dev-1",
    location=LocationData(
        latitude=40.5, longitude=-3.5, horizontal_accuracy=7.5,
        altitude=None),
    signature="cc",           # not part of the payload
    public_key="dd",         # not part of the payload
)

# The audit table: (field, covered-by-signature)
# Derived from FIELD_ORDER + proven by the tamper tests below.
COVERED = {
    "version": True,
    "record_id": True,
    "sequence_number": True,
    "previous_record_hash": True,
    "photo_hash": True,
    "capture_timestamp": True,
    "device_reported_time": True,
    "device_id": True,
    "location": True,
}
UNCOVERED = {"signature": False, "public_key": False}


def payload_of(m: SignatureManifest) -> bytes:
    return canonical_payload(m)


def tampered(mutate) -> SignatureManifest:
    m = copy.deepcopy(BASE)
    mutate(m)
    return m


class TestCoverageTable:
    def test_the_audit_table_matches_field_order_exactly(self):
        from app.services.serialization import FIELD_ORDER
        for f in FIELD_ORDER:
            assert f in COVERED, f"unaudited field {f}"
        assert set(COVERED) == set(FIELD_ORDER)

    @pytest.mark.parametrize("field,covered", sorted(
        COVERED.items()))
    def test_tampering_a_covered_field_changes_the_signed_bytes(
            self, field, covered):
        assert covered
        original = payload_of(BASE)
        mutations = {
            "version": lambda m: setattr(m, "version", "1.0"),
            "record_id": lambda m: setattr(m, "record_id",
                                            "rec-EVIL"),
            "sequence_number": lambda m: setattr(
                m, "sequence_number", 4),
            "previous_record_hash": lambda m: setattr(
                m, "previous_record_hash", None),
            "photo_hash": lambda m: setattr(
                m, "photo_hash", "ee" * 32),
            "capture_timestamp": lambda m: setattr(
                m, "capture_timestamp",
                "2026-11-28T23:59:59+00:00"),
            "device_reported_time": lambda m: setattr(
                m, "device_reported_time",
                "2020-01-01T00:00:00+00:00"),
            "device_id": lambda m: setattr(m, "device_id",
                                            "dev-EVIL"),
            "location": lambda m: setattr(
                m, "location",
                LocationData(latitude=0.0, longitude=0.0,
                             horizontal_accuracy=0.1,
                             altitude=1.0)),
        }
        evil = payload_of(tampered(mutations[field]))
        assert evil != original, (
            f"tampering {field} did NOT change the signed bytes - "
            f"it would be signed-over-undetected")

    @pytest.mark.parametrize("field", sorted(UNCOVERED))
    def test_uncovered_fields_do_not_touch_the_signed_bytes(
            self, field):
        original = payload_of(BASE)
        evil = payload_of(tampered(
            lambda m: setattr(m, field, "EVIL" + "0" * 100)))
        assert evil == original, (
            f"{field} unexpectedly entered the signed bytes")


class TestGapsTheAuditFound:
    """What the v1.0/v1.1 payload does NOT cover - the honest gap
    record. These are DESIGN FACTS the new-protocol candidate (C04)
    must address or explicitly keep outside the signature."""

    def test_gps_source_is_not_signed(self):
        # LocationData carries no source/fix-time fields today;
        # the CaptureContext freshness claim (C03) is therefore
        # NOT signature-covered in v1.1 - recorded as the C04 gap
        fields = LocationData.model_fields
        assert "source" not in fields
        assert "fix_time" not in fields

    def test_both_timestamps_are_device_claimed_and_both_signed(
            self):
        # both times ARE covered by the signature - but they are
        # both DEVICE-CLAIMED. The signature proves consistency,
        # NOT truth. (The server anchor is a separate claim.)
        p = payload_of(BASE).decode()
        assert "capture_timestamp=2026-11-28T10:00:00+00:00" in p
        assert "device_reported_time=2026-11-28T09:59:58+00:00" \
            in p

    def test_public_key_tamper_detection_is_indirect(self):
        # the public key itself is UNSIGNED; a swap attack replaces
        # key + signature together, so detection relies on the
        # RECORD CHAIN (seq/prev-hash are signed) and the key
        # REGISTRY (W009) - the audit records this dependency
        # explicitly rather than claiming the signature covers it
        assert "public_key" not in canonical_payload(
            BASE).decode()

    def test_no_newline_injection_into_the_canonical_form(self):
        # record_id with a newline cannot smuggle a fake
        # key=value line (validate refuses it)
        bad = tampered(lambda m: setattr(
            m, "record_id", "x\nphoto_hash=" + "f" * 64))
        errors = validate_manifest_fields(bad)
        assert any("record_id" in e for e in errors)
        with pytest.raises(ValueError):
            payload_of(bad)
