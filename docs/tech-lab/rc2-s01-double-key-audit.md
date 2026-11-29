# RC2-SPRINT-03 S01: App Attest Double-Key Architecture — Audit

Status: AUDIT COMPLETE · 2026-11-29 · verdict first, evidence below.

## 1. The verdict on the previous fixture fix (S01.03)

**CONFIRMED: the sprint-2 fixture change masked a real
production-semantic defect.** Sprint-2 changed the B10 test
fixture to enroll the ATTESTD key as the device key so that
`/assertion`'s signature verification would pass. On a REAL iOS
device that equality does not exist (see §2), so the endpoint
as shipped would have REJECTED every real assertion. This is
production-defect class (#8 in our ledger) and is fixed in this
sprint: `/assertion` now verifies under the ATTESTED key
extracted from the persisted attestation object — never the
enrolled photo-signing key.

## 2. Apple protocol facts (S01.01, checked against the official docs)

1. `DCAppAttestService.generateAppAttestKey()` creates a
   DEDICATED key. Its public key is NOT exportable through
   CryptoKit; the only way the server ever sees it is INSIDE the
   attestation object's certificate chain (leaf certificate
   public key). keyId = SHA-256 of that public key — which is
   why the leaf-key check in our chain module works.
2. The photo-evidence signing key is a SEPARATE
   `SecureEnclave.P256` key created via CryptoKit; its public
   key IS exportable and IS what `enroll_device` registers
   today (`mvp_devices.public_key_b64`).
3. Therefore on a real device: **enrolled key ≠ attested key,
   always.** Any server code that assumes they are equal is
   wrong; any test fixture that makes them equal is masking a
   bug, not proving compatibility.

## 3. The current relationship, audited (S01.02)

| Key | Where it exists today | Used for | Correct verification source |
|---|---|---|---|
| Enrolled key (`mvp_devices.public_key_b64`) | enroll/rotate lifecycle (W009) | photo-evidence ECDSA (v1.1 manifests), challenge-response possession proofs | the manifest's own public_key field + historical rows after rotation |
| Attested key (App Attest) | ONLY inside the persisted attestation object's leaf certificate (v17 `attestation_object_b64`) | Apple attestation + assertion signatures | extract from x5c[0] leaf cert, verify chain, cache (v18 candidate column) |
| keyId binding | `verify_key_id` checks the leaf's compressed-point hash == the requesting key_hash | prevents cross-key substitution | unchanged, correct |

The defect: `/assertion` read the ENROLLED key for assertion
signature verification (wrong key in production). Fixed in this
sprint to read the attested key from the stored attestation.

## 4. The double-key model going forward (S01.04/S01.05)

- **Key ID / public key / lifecycle are separate per key.**
  The enrolled key keeps the whole W009 lifecycle
  (rotate/revoke/suspend + history). The attested key gets its
  own lifecycle candidate: bound-at-attestation, rebindable via
  a fresh attestation, revocable by deleting the attestation
  state row (v18 candidate adds `attested_key_pub_b64` so the
  key is addressable without re-parsing CBOR each request).
- **A binding between the two keys is a CLAIM that must be
  proven, never assumed** (S01.06): see the candidate protocol
  in §5.

## 5. Binding candidate protocol (S01.06) — claim boundaries

The candidate: the client obtains a server challenge, then
produces an App Attest assertion over a message that INCLUDES a
commitment to the enrolled photo-signing public key:
`authenticatorData || SHA256(clientData)` where clientData
carries `{"photoPubKey": <b64>, "challenge": <server nonce>}`.
The server verifies (a) the assertion under the attested key,
(b) the enrolled key b64 matches the token's enrolled key. What
this PROVES: the holder of the App Attest key ATTESTED the
enrolled key at this moment. What it does NOT prove (stated
plainly, per the red lines):
- it does NOT prove the enrolled key lives in the Secure
  Enclave (App Attest attests the app's integrity + the
  attested key; a public key it signs over could belong to
  anything),
- it does NOT prove hardware origin of the enrolled key,
- photo-signature math validity remains an INDEPENDENT claim
  (verified per manifest, as always).

Domain separation: the binding message uses a fixed
`binding_type: "photo-pubkey"` field so a binding assertion can
never be replayed as a generic assertion (and vice versa: the
generic assertion lane ignores the field).

## 6. Structural (counter-only) assertion isolation (S01.09)

The counter-only form COULD be invoked by any client as shipped
(sprint-2), letting production traffic skip signature
verification. Fixed in this sprint: the structural form is
refused unless `WORKCAM_ATTEST_ALLOW_STRUCTURAL_ASSERTIONS` is
explicitly set (tests set it deliberately; production does
not). The refusal is a named 409.

## 7. What remains honest-pending (S01.10)

Everything above is LOGIC + synthetic proof. No claim here
changes the state vocabulary: `server_checks_passed` is the
ceiling until a real device pass with the real Apple root (a
joint review). The real-device experiment list for Mac:
1. generateAppAttestKey on-device; attest against this server
   (real root installed via WORKCAM_ATTEST_ROOT_PEM).
2. Assert with the App Attest key; confirm the double-key fix
   under REAL key separation (enrolled CryptoKit key ≠ attested
   key, exactly as §2 says).
3. Exercise the binding candidate with a real assertion over the
   enrolled public key commitment.
