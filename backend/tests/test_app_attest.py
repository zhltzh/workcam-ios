"""TM-05 C07: App Attest server-prep contract tests.

SYNTHETIC fixtures only - the challenges/counters/environments here
are the backend's own state machines, not Apple material. The
certificate-chain step is CONTRACT-ONLY in this repo (the verifier
holding the Apple root cert runs it); nothing here claims a real
device attested anything.
"""

from __future__ import annotations

import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pytest  # noqa: E402

from app.services.app_attest import (  # noqa: E402
    AppAttestError,
    AssertionCounterStore,
    AttestationChallengeStore,
    derive_attestation_nonce,
    environment_check,
    verification_contract,
)

KEY = "aa" * 32      # synthetic sha-256 hex


class TestChallenges:
    def test_issue_and_consume_single_use(self):
        store = AttestationChallengeStore()
        ch = store.issue(KEY, "production")
        got = store.consume(KEY)
        assert got.challenge_b64 == ch.challenge_b64
        with pytest.raises(AppAttestError) as ei:
            store.consume(KEY)               # second use refused
        assert ei.value.reason == "challenge_already_used"

    def test_expired_challenge_refused_with_skew_headroom(self):
        # skew headroom: expiry is 'expires_at + 15s' so minor
        # clock differences never refuse a fresh challenge; the
        # refusal fires only BEYOND the headroom
        now = datetime(2026, 11, 28, tzinfo=timezone.utc)
        ttl = 300
        skew = 15

        class SkewedClock:
            calls = 0

            def __call__(self):
                SkewedClock.calls += 1
                return now + (timedelta(seconds=ttl + skew + 1)
                              if SkewedClock.calls > 1
                              else timedelta(0))

        store = AttestationChallengeStore(clock=SkewedClock())
        store.issue(KEY, "production")
        with pytest.raises(AppAttestError) as ei:
            store.consume(KEY)
        assert ei.value.reason == "challenge_expired"

    def test_consume_without_issue_named_refusal(self):
        with pytest.raises(AppAttestError) as ei:
            AttestationChallengeStore().consume(KEY)
        assert ei.value.reason == "no_challenge_issued"

    def test_bad_environment_refused_at_issue(self):
        store = AttestationChallengeStore()
        with pytest.raises(AppAttestError) as ei:
            store.issue(KEY, "staging")
        assert ei.value.reason == "unknown_environment"

    def test_nonce_derivation_is_deterministic_and_input_bound(
            self):
        a = derive_attestation_nonce(b"\x01" * 16, b"\x02" * 16)
        b = derive_attestation_nonce(b"\x01" * 16, b"\x02" * 16)
        c = derive_attestation_nonce(b"\x01" * 15 + b"\x03",
                                     b"\x02" * 16)
        assert a == b                      # same inputs, same nonce
        assert a != c                      # challenge-bound
        assert len(a) == 32


class TestCounters:
    def test_unknown_key_without_attestation_refused(self):
        store = AssertionCounterStore()
        with pytest.raises(AppAttestError) as ei:
            store.check_and_advance(KEY, 1)
        assert ei.value.reason == "attestation_not_validated"

    def test_counter_strictly_monotone(self):
        store = AssertionCounterStore()
        store.register_validated_attestation(KEY, "production")
        assert store.check_and_advance(KEY, 1) == 1
        assert store.check_and_advance(KEY, 2) == 2
        assert store.check_and_advance(KEY, 10) == 10

    def test_counter_replay_and_rollback_named_refusals(self):
        store = AssertionCounterStore()
        store.register_validated_attestation(KEY, "production")
        store.check_and_advance(KEY, 7)
        with pytest.raises(AppAttestError) as ei:
            store.check_and_advance(KEY, 7)      # replay
        assert ei.value.reason == "assertion_counter_replay"
        with pytest.raises(AppAttestError) as ei:
            store.check_and_advance(KEY, 3)      # rollback
        assert ei.value.reason == "assertion_counter_rollback"
        # the state was not corrupted by the refusals
        assert store.check_and_advance(KEY, 8) == 8

    def test_attestation_environment_recorded(self):
        store = AssertionCounterStore()
        with pytest.raises(AppAttestError):
            store.register_validated_attestation(KEY, "qa")
        # a clean registration works
        store.register_validated_attestation(KEY, "sandbox")
        assert store.check_and_advance(KEY, 1) == 1


class TestEnvironmentIsolation:
    def test_matching_environments_pass(self):
        environment_check("production", "production")
        environment_check("sandbox", "sandbox")

    def test_mismatch_refused_by_name(self):
        with pytest.raises(AppAttestError) as ei:
            environment_check("sandbox", "production")
        assert ei.value.reason == "environment_mismatch"
        with pytest.raises(AppAttestError) as ei:
            environment_check("production", "sandbox")
        assert ei.value.reason == "environment_mismatch"

    def test_unknown_environment_refused(self):
        with pytest.raises(AppAttestError) as ei:
            environment_check("production", "beta")
        assert ei.value.reason == "unknown_environment"


class TestContract:
    def test_the_contract_names_every_step_and_failure(self):
        c = verification_contract()
        a_steps = [s["step"] for s in c["attestation"]]
        assert a_steps == ["challenge", "cert_chain",
                           "nonce_recompute", "key_id",
                           "environment", "receipt_flags"]
        s_steps = [s["step"] for s in c["assertion"]]
        assert s_steps == ["counter", "challenge_in_request",
                           "signature", "environment"]

    def test_proof_separation_is_explicit(self):
        c = verification_contract()
        claims = c["distinct_claims"]
        # the seven concerns are named and kept distinct
        assert set(claims) == {
            "file_integrity", "signature_validity",
            "hardware_key_origin", "device_attestation",
            "time_source", "location_quality"}
        assert "Secure Enclave" in claims["hardware_key_origin"]
        assert "unrelated" in claims["file_integrity"]

    def test_synthetic_fixture_honesty_is_recorded(self):
        c = verification_contract()
        assert "SYNTHETIC" in c["synthetic_fixtures_note"]
