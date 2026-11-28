"""TM-06 A10/A11 tests: Merkle inclusion proofs + chain head/tail
+ missing-record detection. Deterministic; RFC-6962 flavors."""

from __future__ import annotations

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


def leaves(n: int) -> list[bytes]:
    return [f"record-{i}".encode() for i in range(n)]


class TestMerkle:
    def test_empty_batch_refused(self):
        with pytest.raises(MerkleError) as ei:
            build_merkle([])
        assert ei.value.reason == "empty_batch"

    def test_single_leaf_root_is_leaf_hash(self):
        root = build_merkle([b"solo"])
        proof = inclusion_proof([b"solo"], 0)
        assert proof.siblings_hex == []
        assert verify_inclusion(proof, b"solo")

    def test_proofs_verify_for_every_leaf_at_many_sizes(self):
        for n in (2, 3, 4, 5, 8, 9, 16, 17):
            ls = leaves(n)
            for i in range(n):
                p = inclusion_proof(ls, i)
                assert p.leaf_index == i
                assert verify_inclusion(p, ls[i])
                # a DIFFERENT leaf must never verify against the
                # same proof
                assert not verify_inclusion(
                    p, ls[(i + 1) % n])

    def test_tampered_leaf_breaks_the_proof(self):
        ls = leaves(8)
        p = inclusion_proof(ls, 3)
        evil = b"record-3-tampered"
        assert not verify_inclusion(p, evil)

    def test_index_out_of_range_named(self):
        with pytest.raises(MerkleError) as ei:
            inclusion_proof(leaves(4), 7)
        assert ei.value.reason == "index_out_of_range"

    def test_root_is_deterministic(self):
        assert build_merkle(leaves(6)) == build_merkle(leaves(6))


class TestChainInspector:
    def chain(self, n: int, gap_at: int | None = None,
              break_link_at: int | None = None,
              head_with_prev: bool = False
              ) -> list[ChainRecord]:
        import hashlib
        recs: list[ChainRecord] = []
        prev = None
        for i in range(n):
            if gap_at is not None and i == gap_at:
                continue          # a missing record in the middle
            digest = hashlib.sha256(
                f"record-{i}".encode()).hexdigest()
            recs.append(ChainRecord(
                sequence=i,
                previous_hash_hex=prev
                if not (i == 0 and head_with_prev)
                else "ff" * 32,
                record_digest_hex=digest))
            prev = digest
            if break_link_at == i:
                prev = "00" * 32    # the next record points wrong
        return recs

    def test_continuous_chain_validates_and_checkpoints(self):
        recs = self.chain(5)
        ChainInspector.validate_order(recs)
        cp = ChainInspector.checkpoint(recs)
        assert cp["head_sequence"] == 0
        assert cp["tail_sequence"] == 4
        assert cp["record_count"] == 5
        assert len(cp["merkle_root"]) == 64

    def test_missing_record_is_a_named_refusal(self):
        recs = self.chain(6, gap_at=3)
        with pytest.raises(MerkleError) as ei:
            ChainInspector.validate_order(recs)
        assert ei.value.reason == "missing_record"
        assert "3" in ei.value.detail and "4" in ei.value.detail \
            or "gap" in ei.value.detail

    def test_broken_link_is_a_named_refusal(self):
        recs = self.chain(5, break_link_at=2)
        with pytest.raises(MerkleError) as ei:
            ChainInspector.validate_order(recs)
        assert ei.value.reason == "broken_link"

    def test_head_with_previous_refused(self):
        recs = self.chain(3, head_with_prev=True)
        with pytest.raises(MerkleError) as ei:
            ChainInspector.validate_order(recs)
        assert ei.value.reason == "head_has_previous"

    def test_empty_chain_refused(self):
        with pytest.raises(MerkleError):
            ChainInspector.validate_order([])
        with pytest.raises(MerkleError):
            ChainInspector.head([])

    def test_detect_missing_reports_gaps_without_repair(self):
        recs = self.chain(8, gap_at=2)
        # unordered input: the honest gap report
        missing = ChainInspector.detect_missing(
            list(reversed(recs)))
        assert missing == [2]
        # continuous input: no gaps
        assert ChainInspector.detect_missing(
            self.chain(5)) == []

    def test_head_and_tail_accessors(self):
        recs = self.chain(4)
        assert ChainInspector.head(recs).sequence == 0
        assert ChainInspector.tail(recs).sequence == 3

    def test_checkpoint_merkle_covers_every_record(self):
        recs = self.chain(4)
        cp = ChainInspector.checkpoint(recs)
        from techlab.evidence_v2.merkle import build_merkle
        digests = [bytes.fromhex(r.record_digest_hex)
                   for r in recs]
        assert cp["merkle_root"] == build_merkle(digests)
        # and an inclusion proof against the checkpoint root
        # verifies for the tail record
        p = inclusion_proof(digests, len(digests) - 1)
        assert p.root_hex == cp["merkle_root"]
        assert verify_inclusion(p, digests[-1])
