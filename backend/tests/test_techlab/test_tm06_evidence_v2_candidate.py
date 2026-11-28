"""TM-06 A02/A03: evidence protocol CANDIDATE v2 tests.

Proves, by bytes:
  1. every FIELD_ORDER_V2 entry is signature-covered (tamper test
     per field - the executable coverage matrix)
  2. the C01 audit gaps are CLOSED: location_source, fix_time,
     missing_reason, sample_time_trust, capture_session_id all
     change the canonical bytes when tampered
  3. the float grammar matches v1.1 EXACTLY (cross-version
     consistency: 40.5 -> "40.5", -0.0 edge, 1e-05 notation)
  4. the domain separator is distinct from v1/v1.1 (a v2 payload
     can never be mistaken for a stable one)
  5. honest-absence semantics: missing-with-reason is signable;
     present-without-source/fix-time and missing-without-reason
     are NAMED refusals
  6. newline injection refused in every text field
"""

from __future__ import annotations

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.services.serialization import (  # noqa: E402
    canonical_payload as canonical_v1,
)
from techlab.evidence_v2 import (  # noqa: E402
    DOMAIN_SEPARATOR_V2,
    FIELD_ORDER_V2,
    CandidateV2Context,
    CandidateV2Error,
    canonical_payload_v2,
    covered_fields,
    tamper_diff,
)


def present_ctx(**over) -> CandidateV2Context:
    base = dict(
        protocol="2.0-candidate",
        record_id="rec-1",
        sequence_number=1,
        previous_record_hash=None,
        photo_hash="aa" * 32,
        capture_session_id="sess-1",
        sample_time="2026-11-29T00:00:00+00:00",
        sample_time_trust="device_claimed",
        location_state="present",
        latitude=40.5,
        longitude=-3.5,
        accuracy_m=7.5,
        altitude_m=None,
        location_source="core_location_gnss",
        fix_time="2026-11-28T23:59:55+00:00",
        missing_reason=None,
        capture_timestamp="2026-11-29T00:00:00+00:00",
        device_reported_time="2026-11-28T23:59:58+00:00",
        device_id="dev-1",
    )
    base.update(over)
    return CandidateV2Context(**base)


def missing_ctx(**over) -> CandidateV2Context:
    base = dict(
        location_state="missing",
        latitude=None, longitude=None, accuracy_m=None,
        altitude_m=None, location_source=None, fix_time=None,
        missing_reason="no_fix_yet")
    base.update(over)
    return present_ctx(**base)


class TestCoverageByBytes:
    @pytest.mark.parametrize("field", FIELD_ORDER_V2)
    def test_every_field_is_signature_covered(self, field):
        ctx = present_ctx()
        mutations = {
            "protocol": {"protocol": "1.1"},
            "record_id": {"record_id": "EVIL"},
            "sequence_number": {"sequence_number": 2},
            "previous_record_hash": {"previous_record_hash":
                                      "bb" * 32},
            "photo_hash": {"photo_hash": "cc" * 32},
            "capture_session_id": {"capture_session_id": "EVIL"},
            "sample_time": {"sample_time":
                            "2027-01-01T00:00:00+00:00"},
            "sample_time_trust": {"sample_time_trust":
                                  "server_verified"},
            "location_state": {"location_state": "missing",
                               "latitude": None,
                               "longitude": None,
                               "accuracy_m": None,
                               "location_source": None,
                               "fix_time": None,
                               "missing_reason": "no_fix_yet"},
            "latitude": {"latitude": 0.0},
            "longitude": {"longitude": 0.0},
            "accuracy_m": {"accuracy_m": 99.5},
            "altitude_m": {"altitude_m": 12.0},
            "location_source": {"location_source": "manual"},
            "fix_time": {"fix_time":
                         "2020-01-01T00:00:00+00:00"},
            "missing_reason": {"missing_reason": "EVIL"},
            "capture_timestamp": {"capture_timestamp":
                                  "2027-01-01T00:00:00+00:00"},
            "device_reported_time": {"device_reported_time":
                                     "2019-01-01T00:00:00+00:00"},
            "device_id": {"device_id": "EVIL"},
        }
        assert tamper_diff(ctx, mutations[field]), (
            f"tampering {field} did NOT change the v2 canonical "
            f"bytes - it would be signed-over-undetected")

    def test_coverage_matrix_lists_the_c01_gaps(self):
        matrix = covered_fields()
        gaps = matrix["v2_closes_c01_gaps"]
        assert set(gaps) == {"gps_source", "fix_time",
                             "missing_reason",
                             "time_trust_label",
                             "burst_isolation"}
        assert "v1.1: UNSIGNED" in gaps["gps_source"]


class TestC01GapsClosed:
    def test_gps_source_and_fix_time_are_now_signed(self):
        ctx = present_ctx()
        payload = canonical_payload_v2(ctx).decode()
        assert "location_source=core_location_gnss" in payload
        assert "fix_time=2026-11-28T23:59:55+00:00" in payload

    def test_missing_reason_is_signed_honest_absence(self):
        ctx = missing_ctx()
        payload = canonical_payload_v2(ctx).decode()
        assert "location_state=missing" in payload
        assert "missing_reason=no_fix_yet" in payload
        assert "latitude=none" in payload

    def test_time_trust_label_is_explicit_in_the_payload(self):
        payload = canonical_payload_v2(present_ctx()).decode()
        assert "sample_time_trust=device_claimed" in payload

    def test_present_without_source_or_fix_time_refused(self):
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(present_ctx(location_source=None))
        assert ei.value.reason == "present_location_requires_source"
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(present_ctx(fix_time=None))
        assert ei.value.reason == \
            "present_location_requires_fix_time"

    def test_missing_without_reason_refused(self):
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(missing_ctx(missing_reason=None))
        assert ei.value.reason == \
            "missing_location_requires_reason"


class TestSerializationConsistency:
    def test_float_grammar_matches_v1_exactly(self):
        from app.services.serialization import _format_float
        for v in (40.5, -3.5, 0.0, -0.0, 7.5, 1e-05, 123456789.0,
                  0.1, 100.0):
            assert _format_float(v) == canonical_v2_format(v)

    def test_domain_separator_is_distinct_from_stable(self):
        assert DOMAIN_SEPARATOR_V2 == "WorkCam-Sig-v2-CANDIDATE"
        assert "v2-CANDIDATE" in DOMAIN_SEPARATOR_V2
        from app.services.serialization import (
            DOMAIN_SEPARATOR_V1_0, DOMAIN_SEPARATOR_V1_1)
        assert DOMAIN_SEPARATOR_V2 != DOMAIN_SEPARATOR_V1_0
        assert DOMAIN_SEPARATOR_V2 != DOMAIN_SEPARATOR_V1_1

    def test_v2_payload_is_never_a_valid_v1_shape(self):
        """The domain line differs, so canonical v1 of a manifest
        and canonical v2 of a context can never collide."""
        v2 = canonical_payload_v2(present_ctx()).split(b"\n")[0]
        assert v2 == b"WorkCam-Sig-v2-CANDIDATE"

    def test_newline_injection_refused_everywhere(self):
        for field in ("record_id", "capture_session_id",
                      "device_id", "photo_hash",
                      "location_source", "missing_reason"):
            with pytest.raises(CandidateV2Error):
                canonical_payload_v2(
                    present_ctx(**{field: "x\nEVIL=1"}))


class TestValidationRefusals:
    def test_unknown_protocol_refused(self):
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(present_ctx(protocol="3.0"))
        assert ei.value.reason == "unknown_protocol"

    def test_out_of_range_and_negative_refused(self):
        with pytest.raises(CandidateV2Error):
            canonical_payload_v2(present_ctx(latitude=91.0))
        with pytest.raises(CandidateV2Error):
            canonical_payload_v2(present_ctx(longitude=181.0))
        with pytest.raises(CandidateV2Error):
            canonical_payload_v2(present_ctx(accuracy_m=-1.0))

    def test_presence_state_consistency(self):
        # present + missing_reason is contradictory
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(
                present_ctx(missing_reason="no_fix_yet"))
        assert ei.value.reason == \
            "present_location_with_missing_reason"
        # missing + a presence field is contradictory
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(missing_ctx(altitude_m=5.0))
        assert ei.value.reason == \
            "missing_location_with_presence_field"

    def test_non_finite_floats_refused(self):
        with pytest.raises(CandidateV2Error):
            canonical_payload_v2(
                present_ctx(accuracy_m=float("nan")))
        with pytest.raises(CandidateV2Error):
            canonical_payload_v2(
                present_ctx(altitude_m=float("inf")))

    def test_gaps_refused_at_canonicalization(self):
        # present without source / fix-time: named refusals when
        # the payload is built (the C01-gap gates)
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(present_ctx(location_source=None))
        assert ei.value.reason == \
            "present_location_requires_source"
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(present_ctx(fix_time=None))
        assert ei.value.reason == \
            "present_location_requires_fix_time"
        with pytest.raises(CandidateV2Error) as ei:
            canonical_payload_v2(missing_ctx(missing_reason=None))
        assert ei.value.reason == \
            "missing_location_requires_reason"


def canonical_v2_format(v: float) -> str:
    from techlab.evidence_v2.candidate import _format_float
    return _format_float(v)
