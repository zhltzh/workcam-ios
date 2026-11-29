"""RC2-SPRINT-03 S02.15: Merkle/chain REORDER and SUBSTITUTION
attacks (the gap attacks were already covered; these two were the
missing increment) + the truncation boundary assertion.

  - REORDER: permuting valid records in a chain breaks the
    previous-hash linkage -> named refusal, never silently
    accepted.
  - SUBSTITUTION: replacing one record with another VALID record
    (its own digest is real) breaks the next link -> named
    refusal; the root over the ORIGINAL order never matches.
  - TRUNCATION: dropping the TAIL and re-presenting the prefix -
    locally the prefix is internally consistent (the B07 honest
    limit); what we CAN prove is that the checkpoint of the FULL
    chain does not verify over the truncated one, i.e. the
    external-anchor boundary is enforced wherever a checkpoint
    exists.
"""

from __future__ import annotations

import hashlib
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from techlab.evidence_v2.merkle import (  # noqa: E402
    ChainInspector,
    ChainRecord,
    MerkleError,
    build_merkle,
    inclusion_proof,
    verify_inclusion,
)


def chain(n: int = 6) -> list[ChainRecord]:
    recs: list[ChainRecord] = []
    prev = None
    for i in range(n):
        digest = hashlib.sha256(
            f"record-{i}".encode()).hexdigest()
        recs.append(ChainRecord(
            sequence=i, previous_hash_hex=prev,
            record_digest_hex=digest))
        prev = digest
    return recs


class TestReorderAttacks:
    def test_swapping_two_records_breaks_the_chain(self):
        recs = chain()
        reordered = list(recs)
        reordered[1], reordered[2] = reordered[2], reordered[1]
        # sequences now go 0,2,1,3.. -> gap-order refusal
        with pytest.raises(MerkleError) as ei:
            ChainInspector.validate_order(reordered)
        assert ei.value.reason in ("missing_record",
                                    "broken_link")

    def test_digest_swap_with_sequences_intact_fails_links(self):
        """The sneaky attack: every record keeps its OWN sequence
        and previous_hash (the order LOOKS intact), but two
        records' digests are swapped - the hash links no longer
        bind and validate_order refuses by name."""
        recs = chain()
        swapped = list(recs)
        d1 = swapped[1].record_digest_hex
        d3 = swapped[3].record_digest_hex
        swapped[1] = ChainRecord(
            sequence=swapped[1].sequence,
            previous_hash_hex=swapped[1].previous_hash_hex,
            record_digest_hex=d3)
        swapped[3] = ChainRecord(
            sequence=swapped[3].sequence,
            previous_hash_hex=swapped[3].previous_hash_hex,
            record_digest_hex=d1)
        with pytest.raises(MerkleError) as ei:
            ChainInspector.validate_order(swapped)
        assert ei.value.reason == "broken_link"

    def test_merkle_root_changes_on_reorder(self):
        recs = chain()
        digests = [bytes.fromhex(r.record_digest_hex)
                   for r in recs]
        original_root = build_merkle(digests)
        reordered_root = build_merkle(
            [digests[2], digests[0], digests[1]]
            + digests[3:])
        assert original_root != reordered_root


class TestSubstitutionAttacks:
    def test_valid_foreign_record_substitution_fails_links(self):
        recs = chain()
        foreign = ChainRecord(
            sequence=recs[2].sequence,
            previous_hash_hex=recs[2].previous_hash_hex,
            record_digest_hex=hashlib.sha256(
                b"a REAL digest of something else").hexdigest())
        doctored = list(recs)
        doctored[2] = foreign
        with pytest.raises(MerkleError) as ei:
            ChainInspector.validate_order(doctored)
        assert ei.value.reason == "broken_link"

    def test_inclusion_proof_catches_substitution(self):
        """An inclusion proof for the ORIGINAL record cannot be
        replayed over the substituted one - the proof verifies
        only against the exact leaf bytes."""
        leaves = [f"record-{i}".encode()
                  for i in range(6)]
        proof = inclusion_proof(leaves, 2)
        assert verify_inclusion(proof, leaves[2])
        assert not verify_inclusion(
            proof, b"substituted-but-valid-record-bytes")

    def test_substitution_breaks_the_root(self):
        recs = chain()
        digests = [bytes.fromhex(r.record_digest_hex)
                   for r in recs]
        root = build_merkle(digests)
        doctored = list(digests)
        doctored[2] = hashlib.sha256(b"substitute").digest()
        assert build_merkle(doctored) != root


class TestTruncationBoundary:
    def test_prefix_is_internally_consistent_the_honest_limit(self):
        """The B07 boundary, asserted: a tail-truncated chain
        still validates LOCALLY (internal consistency) - local
        math alone cannot see the loss."""
        recs = chain(6)
        truncated = recs[:4]
        # local order validation passes on the prefix
        ChainInspector.validate_order(truncated)

    def test_full_checkpoint_never_verifies_over_truncated(self):
        """Where a checkpoint EXISTS (external anchor), the
        truncation is caught: the checkpoint's record count and
        root are committed facts."""
        recs = chain(6)
        full_cp = ChainInspector.checkpoint(recs)
        truncated = recs[:4]
        truncated_cp = ChainInspector.checkpoint(truncated)
        assert truncated_cp["record_count"] != \
            full_cp["record_count"]
        assert truncated_cp["merkle_root"] != \
            full_cp["merkle_root"]
        # and the FULL chain's inclusion proofs do not verify
        # under the truncated root
        leaves = [bytes.fromhex(r.record_digest_hex)
                  for r in recs]
        proof_tail = inclusion_proof(leaves, 5)
        assert proof_tail.root_hex == full_cp["merkle_root"]
        assert proof_tail.root_hex != \
            truncated_cp["merkle_root"]

    def test_missing_records_still_detected_in_middle(self):
        recs = chain()
        gutted = [recs[0], recs[1], recs[3], recs[4], recs[5]]
        with pytest.raises(MerkleError) as ei:
            ChainInspector.validate_order(gutted)
        assert ei.value.reason == "missing_record"
        assert ChainInspector.detect_missing(gutted) == [2]
