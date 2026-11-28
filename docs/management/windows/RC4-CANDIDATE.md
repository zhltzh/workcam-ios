# RC4 Development Candidate — Line Definition (TM-04 J01 / was TM-03 H07)

Owner: Windows session · First declared: 2026-11-28
Status: **RC4 CANDIDATE FROZEN at `01a70c3`** (TM-04 J08, 2026-11-28)

## The three lines, frozen facts

| Line | Ref | Meaning | May it change? |
|---|---|---|---|
| **RC3 freeze** | `1f645b6` (`dev/windows-tm-geometry`) | the frozen stable candidate: 1602 passed / 3 skipped / 0 failed, gate 12/12, final TM-03 report | **NO** — read-only forever |
| **RC3 final doc point** | `a8b59ed` (same branch) | manifest frozen to the RC3 SHA (docs only) | NO |
| **RC4 development candidate** | `dev/windows-tm04` @ **`01a70c3`** | THIS freeze: stabilized core + new verified components | frozen as the CANDIDATE; later work continues above it |
| RC5 | `docs/management/windows/RC5-EXPERIMENTAL.md` | future EXPERIMENTAL candidate | definition written (J09); promotion requires product review |

## Freeze verification (performed 2026-11-28, this session)

At the freeze commit `01a70c3`:
- **Python**: 1705 passed / 3 skipped / 0 failed (full pytest)
- **Swift**: 240 tests / 0 failures (`swift test` on the REAL
  Windows Swift 6.4.3 toolchain, exit 0)
- **Gate**: 12/12 PASSED (migrations v1..v15, OpenAPI 88 ops, ZIP
  safety, isolation, sensitive scan, licenses, vectors, doc links)
- **RC3 ancestry**: `1f645b6` verified ancestor of `01a70c3`
  (`git merge-base --is-ancestor`) — the frozen tree is untouched
- **Soak ladder**: 30s / 5min / 30min all zero-error, monotone
  growth; G10 regression gate PASSED
- **Version**: WorkCamCore pinned `0.4.0-rc4-candidate.1`

## What RC4 contains (the freeze manifest)

### Stable, Windows-verified (shippable to Mac in batches)
- **WorkCamSync** (B queue): OutboxEngine, FieldDiff 3-way merge,
  ConflictResolution (4 audited decisions), SyncRecovery HTTP table,
  UUIDMappingStore, EntityLifecycle semantics, CursorStateStore,
  IntentAudit rebind, ImportPlanner, RemediationLinkSemantics,
  Repository+DI, TransactionalStore, AtomicFile, SyncScheduler,
  ChunkedUploadClient, APIClient + JSONValue contract
- **WorkCamModels** (C/D queue): BusinessRules (checklist/issues),
  Availability/FeatureGate (offline never blocks the shutter),
  Entitlements (I01/I02), StoreAdapter seam (I03), LocationModel
  (D07), DataPortability (I05), OCRReference contract (E09),
  CompareReference (E08), DesignTokens + UI references
  (canImport-gated)
- **WorkCamGeometry / WorkCamTime / WorkCamLocation / WorkCamEvidence**:
  inherited + the never-compiled defect fixes (first real compile)
- **Server**: project_restore + v15 migration (D14), D04 evidence
  gate hardening, G08 derivative-integrity fix
- **Tooling**: quality_gate v15-aware, tm04_remaining dependency
  graph, A06 XCODE_PENDING checks, J02 version lock, G10 perf gate,
  I07 glossary gate, SBOM+OSV (H01)

### Deliberately OUT of RC4 (quarantine — the RC5 pool)
| Module | Where | Holder |
|---|---|---|
| Enterprise reserve (10 items) | `WorkCamEnterprise` target (H02-H10) | RC5 definition; never the single-user product without review |
| Registration PoC (E07) | `backend/techlab/registration/` | techlab isolation + phase-2 review |
| OCR recognition accuracy | Apple Vision on device (E09 Mac side) | DEVICE acceptance, not Windows-claimed |
| Tenant/multi-tenant architecture | W028 branch (unmerged) | enterprise reserve directive |
| C2PA / TSA / long-term sig PoCs | `backend/tools/c2pa-poc/`, techlab | applicability report only |

## Known-open continuation slices (honest list, 23 IN_PROGRESS)

These are named slices on INHERITED verified work — each cites its
inherited evidence in STATUS.json; none blocks the Mac intake:
B08 withdraw/revert case pinning, B10 atomic-commit consolidation,
B14 upload-session matrix naming, C06 index/pagination unification,
C08 cancellation coverage audit, C10 canonical-serialization
consolidation, C11/C12 Swift-coverage audits, D15 ViewModel
packaging, E07 phase-2 (real-photo validation, Mac), F07 zip-bomb
matrix expansion, F10 combined trust report, G09 parser-fuzzing
expansion, A08/A09/A10 doc completeness passes, I04 storage-quota
consolidation, I08 a11y spec doc, I09 Docker (BLOCKED, no Docker
Desktop), I10 checklist assembly.

## Mac intake (unchanged + pinned)

`bash handoff/mac-ready/mac-intake-onecommand.sh` — one command,
four report lines; the manifest binds every component to
WorkCamCore `0.4.0-rc4-candidate.1` and this freeze SHA.
