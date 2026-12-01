# BREAKTHROUGH-02 A-queue — the independent audit (A01..A10)

The audit ran BEFORE any new work; every verdict cites a real
grep/parse executed on this tree at `1cf2c63`.

## A01 — the 80-item matrix's real state

All five first-phase problems hold their evidence (journal 7/7,
guard 4/4+2/2, tamper 5/5 + L7 45/45, D10 live-HTTP, ZIP64 3/3
+ independent reader). Nothing was announced on a component
test alone; the deliverables name the environmental gates.

## A02 — MARATHON-02's remainder

69 closed + 8 in-progress + 123 NS. The NS mass sits in D
(camera hardware), E (SE/attest), H (LiDAR), K (UI polish) —
predominantly XCODE_PENDING/DEVICE_PENDING-class work by
design; the Windows-doable residuals (B08-B10 OCR-depth,
C01 verify, F12/F15) carry into THIS round's queues rather
than being double-counted.

## A03 — the 32 defects classified

Production: #12 (engine CAS), #27 (V1.1 drift — the round's
critical find), #28 (ZIP64 EOCD layout), #17 (Status vocab
fork), #18 (issues revision column), #19 (lying create),
#9-#11 (never-compiled files). Test-side: #14/#16/#20/#26
(expectation slips), #21 (EOCD assertion), #30-#32 (D10
fixture drift). Toolchain: #25 (Windows PATH casing),
replaceItemAt's unimplementation, the StackOverflow runner
flake. Fixture drift: #13 (STATUS quotes), #15 (SyncReceipt
default), #23-#24 (harness packaging). Every class has a
regression pinning it.

## A04 — the journal in the REAL pipeline: VERIFIED

CaptureSavePipeline calls journal.begin before the file store;
ProductAssembly's commitCapture deletes the row IN the
transaction; the boot recovery runs before any UI claim.

## A05 — CrashHarness vs the product core: VERIFIED with a caveat

The harness speaks the same v7 journal SQL verbatim and the
same schema; its photos/journal tables match the product's
migrations. The caveat (honest): the harness re-implements
the C API inline (a standalone exe cannot import the app
target) — the SQL and the ordering mirror CaptureSavePipeline,
they are not a shared call. Recorded; the risk stays in the
register.

## A06 — the V1.1 fix in the signing path: VERIFIED

canonicalV11Payload in the pipeline now emits the exact
10-line form (`location=none`); the 13-line drift is gone;
the coverage test pins the form byte-for-byte.

## A07 — historical signed evidence

No historical record is rewritten or re-signed: the payload
fix only affects FUTURE captures; the verifier's per-version
canonical rebuild (the Python reference + W018) validates old
records against the OLD form — no silent migration anywhere.

## A08 — the D10 clients on the product network core: VERIFIED

Both clients construct URLSessionTransportCore — the same
public type the app's SyncStatus drain uses; the live-endpoint
setter is the only test-specific addition (public, documented).

## A09 — ZIP64's app wiring: THE REAL GAP (closed by I08)

Zero references outside the package. The writer was verified
as a format; it never reached an export surface. This round
wires it (I08) — that is the difference between "the format
works" and "the product can produce it".

## A10 — the risk register refresh

The register now carries R-A-05 (the harness's mirror-not-share
caveat) and the A09 finding's closure plan; the single
first-release blocker stays ENVIRONMENTAL (R-X-01) — no
"zero code blockers" claim extends past the audit's own words:
the A09 gap WAS a code-level product gap, found precisely
because the audit looked.
