"""TM-06 evidence protocol v2 candidate package (A02/A03)."""

from .candidate import (
    DOMAIN_SEPARATOR_V2,
    FIELD_ORDER_V2,
    CandidateV2Context,
    CandidateV2Error,
    canonical_payload_v2,
    covered_fields,
    tamper_diff,
)

__all__ = [
    "DOMAIN_SEPARATOR_V2",
    "FIELD_ORDER_V2",
    "CandidateV2Context",
    "CandidateV2Error",
    "canonical_payload_v2",
    "covered_fields",
    "tamper_diff",
]
