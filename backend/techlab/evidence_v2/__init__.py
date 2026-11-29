"""TM-06 evidence protocol v2 candidate package (A02/A03/A06/A07)."""

from .candidate import (
    DOMAIN_SEPARATOR_V2,
    FIELD_ORDER_V2,
    CandidateV2Context,
    CandidateV2Error,
    canonical_payload_v2,
    covered_fields,
    tamper_diff,
)
from .gateway import (
    GatewayError,
    ProtocolVersion,
    assert_signable_version,
    export_stable,
    sniff_version,
    verify_candidate_v2,
    verify_stable,
)
from .signing import (
    CandidateSigningError,
    sign_v2,
    verify_v2,
)

__all__ = [
    "DOMAIN_SEPARATOR_V2",
    "FIELD_ORDER_V2",
    "CandidateV2Context",
    "CandidateV2Error",
    "canonical_payload_v2",
    "covered_fields",
    "tamper_diff",
    "GatewayError",
    "ProtocolVersion",
    "assert_signable_version",
    "export_stable",
    "sniff_version",
    "verify_candidate_v2",
    "verify_stable",
    "CandidateSigningError",
    "sign_v2",
    "verify_v2",
]
