"""TM-06 A10/A11: Merkle tree, inclusion proofs, and chain
head/tail + missing-record detection.

The evidence chain (seq/prev_hash, signed since v1) gains a batch
verification substrate:

  A10  merkle over record digests -> one root commits a whole batch
       inclusion proof: leaf index -> sibling path -> root match
  A11  chain inspection: head/tail checkpoints, and the detection
       of MISSING records (a gap between two known consecutive
       hashes is a named refusal, never silently skipped)

Candidate only (RC6): nothing here touches historical payloads.
"""

from __future__ import annotations

import hashlib
from dataclasses import dataclass


class MerkleError(Exception):
    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


def _h(a: bytes, b: bytes) -> bytes:
    return hashlib.sha256(b"\x00" + a + b).digest()


def _h_leaf(leaf: bytes) -> bytes:
    # domain-separated leaf (RFC 6962 style) so a leaf value can
    # never collide with an internal node
    return hashlib.sha256(b"\x01" + leaf).digest()


@dataclass(frozen=True)
class MerkleProof:
    leaf_index: int
    leaf_digest_hex: str
    siblings_hex: list[str]
    root_hex: str


def build_merkle(leaves: list[bytes]) -> str:
    """Root hex over the leaf digests. RFC-6962-flavored: odd nodes
    duplicate the last (no padding leaf ambiguity), leaves are
    domain-prefixed."""
    if not leaves:
        raise MerkleError("empty_batch")
    level = [_h_leaf(l) for l in leaves]
    while len(level) > 1:
        if len(level) % 2 == 1:
            level.append(level[-1])
        level = [_h(level[i], level[i + 1])
                 for i in range(0, len(level), 2)]
    return level[0].hex()


def inclusion_proof(leaves: list[bytes], index: int) -> MerkleProof:
    """Proof that leaves[index] is committed by the root. The path
    is the sibling sequence; verification recomputes upward."""
    if not leaves:
        raise MerkleError("empty_batch")
    if not (0 <= index < len(leaves)):
        raise MerkleError("index_out_of_range", str(index))

    root_hex = build_merkle(leaves)
    level = [_h_leaf(l) for l in leaves]
    siblings: list[bytes] = []
    i = index
    while len(level) > 1:
        if len(level) % 2 == 1:
            level.append(level[-1])
        if i % 2 == 0:
            sib = level[i + 1] if i + 1 < len(level) else level[i]
        else:
            sib = level[i - 1]
        siblings.append(sib)
        level = [_h(level[j], level[j + 1])
                 for j in range(0, len(level), 2)]
        i //= 2
    return MerkleProof(
        leaf_index=index,
        leaf_digest_hex=_h_leaf(leaves[index]).hex(),
        siblings_hex=[s.hex() for s in siblings],
        root_hex=root_hex)


def verify_inclusion(proof: MerkleProof, leaf: bytes) -> bool:
    """Recompute the root from the leaf + sibling path; constant
    order (left/right by index parity) - never trusts the caller's
    arrangement."""
    cur = _h_leaf(leaf)
    i = proof.leaf_index
    for sib_hex in proof.siblings_hex:
        sib = bytes.fromhex(sib_hex)
        if i % 2 == 0:
            cur = _h(cur, sib)
        else:
            cur = _h(sib, cur)
        i //= 2
    return cur.hex() == proof.root_hex


# ---------------------------------------------------------- A11 chain

@dataclass(frozen=True)
class ChainRecord:
    sequence: int
    previous_hash_hex: str | None    # None = head (first)
    record_digest_hex: str


class ChainInspector:

    @staticmethod
    def validate_order(records: list[ChainRecord]) -> None:
        """Strict continuity: sequences are consecutive from the
        head, and each previous_hash matches the prior record's
        digest. Any gap or mismatch is a NAMED refusal (A11: a
        missing record is never silently skipped)."""
        if not records:
            raise MerkleError("empty_chain")
        if records[0].previous_hash_hex is not None:
            raise MerkleError("head_has_previous",
                              f"seq {records[0].sequence} claims a "
                              f"previous hash")
        for a, b in zip(records, records[1:]):
            if b.sequence != a.sequence + 1:
                raise MerkleError(
                    "missing_record",
                    f"gap between seq {a.sequence} and "
                    f"{b.sequence}")
            if b.previous_hash_hex != a.record_digest_hex:
                raise MerkleError(
                    "broken_link",
                    f"seq {b.sequence} does not reference seq "
                    f"{a.sequence} digest")

    @staticmethod
    def head(records: list[ChainRecord]) -> ChainRecord:
        if not records:
            raise MerkleError("empty_chain")
        return records[0]

    @staticmethod
    def tail(records: list[ChainRecord]) -> ChainRecord:
        if not records:
            raise MerkleError("empty_chain")
        return records[-1]

    @staticmethod
    def checkpoint(records: list[ChainRecord]) -> dict:
        """Head + tail + merkle root over the ordered digests: the
        compact external-checkpointable statement of the batch
        (A12 substrate)."""
        ChainInspector.validate_order(records)
        return {
            "head_sequence": records[0].sequence,
            "head_digest": records[0].record_digest_hex,
            "tail_sequence": records[-1].sequence,
            "tail_digest": records[-1].record_digest_hex,
            "record_count": len(records),
            "merkle_root": build_merkle(
                [bytes.fromhex(r.record_digest_hex)
                 for r in records]),
        }

    @staticmethod
    def detect_missing(records: list[ChainRecord]) -> list[int]:
        """The honest gap report for UNORDERED input: returns the
        missing sequence numbers inside the observed span (empty
        when continuous). Order itself is NOT repaired here."""
        seqs = sorted(r.sequence for r in records)
        if not seqs:
            return []
        full = set(range(seqs[0], seqs[-1] + 1))
        missing = full - set(seqs)
        return sorted(missing)
