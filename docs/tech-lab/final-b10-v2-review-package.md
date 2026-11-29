# WorkCam-Sig-v2-CANDIDATE — Complete Review Package

**FOR MAC + LEAD REVIEW. This candidate is NOT a stable protocol.
Historical v1/v1.1 payloads are byte-untouched and remain the
only signing path in production until this review passes.**

Assembly: FINAL-OFFENSIVE-01 B10 · 2026-11-29
Everything below cites real, executable evidence in this branch.

## 1. What v2 changes and why

The executable TM-05 C01 audit proved v1.1 signs 9 fields but
leaves four capture-time claims UNSIGNED:
- **location source** (GNSS/WiFi/manual) — a freshness claim was
  unverifiable
- **fix time** (when the location fix was sampled) — snapshot age
  could not be bound
- **missing-location reason** — honest absence was indistinguishable
  from an unsigned absence
- **time-trust label + capture session** — device-claimed time and
  burst isolation were implicit, not signed

v2 adds exactly these five to the signed canonical form
(`FIELD_ORDER_V2`), changing nothing about the v1.1 grammar of the
fields they share.

## 2. The protocol surface

| Artifact | Location | Proof it is real |
|---|---|---|
| Canonical grammar + validation | `backend/techlab/evidence_v2/candidate.py` | 34 tests, every FIELD_ORDER_V2 entry tamper-proven covered (legal mutation changes bytes; illegal mutation = named refusal — both prove coverage) |
| Version gateway (v1/v1.1/v2/unknown) | `backend/techlab/evidence_v2/gateway.py` | 10 tests: domain-line sniffing precedes body interpretation; unknown versions parse-as-data but are refused for signing BY NAME; v1/v1.1 route through the EXISTING trusted verifiers; export is byte-exact |
| Signing + verification wrapper | `backend/techlab/evidence_v2/signing.py` | ECDSA-P256-SHA256 over the canonical bytes; OpenSSL BINARY verifies the same DER (independent usage path) |
| Merkle + chain substrate | `backend/techlab/evidence_v2/merkle.py` | 14 tests: RFC-6962-flavored proofs (domain-prefixed leaves), tampered/wrong leaves NEVER verify, missing-record = named refusal, checkpoint = head+tail+count+root |
| Cross-language vectors | `test-vectors/signature-v2/cross-language-signature-vectors.json` | Python signs → OpenSSL binary verifies → Swift rebuilds the canonical bytes BYTE-EXACTLY (payload b64 + SHA-256 identity); self-contained: bytes+digest+DER+r/s+pubkey |
| Serialization edge vectors | `test-vectors/serialization/canonical-vectors.json` | 24 cases: Unicode, float boundaries incl. **-0.0 sign preservation** (a Swift port collapsing it would fail verification against historical payloads — pinned BEFORE Mac writes the port), null-vs-empty, ISO-8601, field order |
| Coverage matrix (3 protocols) | `docs/tech-lab/tm06-a08-coverage-matrix.md` | per-cell citations to the executable proofs |

## 3. Compatibility contract (what review must confirm)

1. **Historical payloads are never modified** — v2 signs NEW
   captures only; the gateway routes by the payload's own domain
   separator; v1/v1.1 verification paths are untouched (the
   stable `signature.py` service remains the sole verifier for
   them).
2. **The domain separator is distinct and self-labeling** —
   `WorkCam-Sig-v2-CANDIDATE` cannot be confused with
   `WorkCam-Sig-v1.1` at the byte level.
3. **The float grammar is IDENTICAL to v1.1** — cross-version
   consistency (incl. -0.0 and 1e16 behavior) is vector-pinned.
4. **Forward compatibility** — an unknown future version parses
   as data and is refused for signing by name, never guessed.

## 4. What v2 does NOT do (honest limits for the review)

- It signs the CAPTURE context. Annotation content, measurement
  values, project bindings remain OUTSIDE the signature (they are
  verified through their own CAS/chain mechanisms — see the C01
  audit and the B08 relations record). Review may direct v2.1 to
  extend coverage; that is a new candidate.
- Both v2 timestamps remain DEVICE-CLAIMED. The signature proves
  consistency, never truth — server anchoring stays a separate
  claim (B02/C01).
- Public-key swap detection remains indirect (signed chain +
  registry) — by design, in all versions.

## 5. Review checklist (the decision points)

- [ ] Field set: is `FIELD_ORDER_V2` the right boundary?
      (photo id, session, sample time + trust, location
      present|missing-with-reason, source, fix time, chain fields,
      device id)
- [ ] Missing-reason vocabulary (4 values) closed correctly?
- [ ] The CANDIDATE label acceptable in the domain separator for
      the experimental period?
- [ ] Promotion plan: which isolation boundary is removed in which
      commit, and which stable tests land with it (RC6 rule)?
- [ ] Mac's `unsignedCaptureContext` (KEY-03) adopts the signed
      payload — wire-key compatibility check at integration.

**Promotion rule (standing)**: this candidate becomes a stable
protocol ONLY after Mac + lead sign off on the above, and the
promotion commit removes isolation in the same commit that adds
stable tests. Until then every v2 output is labeled CANDIDATE.
