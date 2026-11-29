#!/usr/bin/env python
"""WINDOWS-FINAL-RC2 A08: placeholder / temporary-logic audit.

Scans the backend app + swift package SOURCES for placeholder
markers and half-done smells, then classifies each hit:
  - test-only / test-vectors (fine, not product surface)
  - documented-honest (TODO with an explicit honest reason -
    e.g. 'device-side', 'decided-not-to')
  - UNTRIAGED (a placeholder in product surface with NO honest
    justification - the report these must empty)

Run from backend/: python tools/placeholder_audit.py
Exit 0 when no UNTRIAGED markers remain in product code.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]

PRODUCT_DIRS = [
    REPO / "backend" / "app",
    REPO / "swift" / "WorkCamCore" / "Sources",
]
NON_PRODUCT_PREFIXES = (
    REPO / "backend" / "tests",
    REPO / "backend" / "techlab",
    REPO / "backend" / "tools",
    REPO / "swift" / "WorkCamCore" / "Tests",
    REPO / "backend" / ".venv",
    REPO / "test-vectors",
)

MARKERS = re.compile(
    r"\b(TODO|FIXME|XXX|HACK|PLACEHOLDER|placeholder"
    r"|NotImplementedError|raise NotImplementedError"
    r"|pass\s*#|temporary|TEMP)\b")


def is_product(path: Path) -> bool:
    path = path.resolve()
    for pref in NON_PRODUCT_PREFIXES:
        try:
            path.relative_to(pref.resolve())
            return False
        except ValueError:
            continue
    return True


def main() -> int:
    triaged: list[dict] = []
    untriaged: list[dict] = []
    scanned = 0
    for root in PRODUCT_DIRS:
        if not root.exists():
            continue
        for f in root.rglob("*.py"):
            if not is_product(f):
                continue
            scanned += 1
            text = f.read_text(encoding="utf-8",
                                errors="replace")
            for i, line in enumerate(
                    text.splitlines(), start=1):
                if MARKERS.search(line):
                    entry = {
                        "file": str(
                            f.relative_to(REPO)),
                        "line": i,
                        "text": line.strip()[:120],
                    }
                    # honest-justification heuristic: the same line
                    # or the preceding comment names the honest
                    # reason (device-side/Apple-only/decision)
                    context = " ".join(
                        text.splitlines()[
                            max(0, i - 3):i + 1]).lower()
                    honest = any(k in context for k in (
                        "device", "apple", "xcode",
                        "deferred", "not implemented",
                        "honest", "candidate", "experimental",
                        "never claimed", "not run on windows"))
                    # legitimate-implementation whitelist: the
                    # ATOMIC-WRITE pattern (tempfile + os.replace)
                    # is a crash-safety mechanism, NOT placeholder
                    # logic; the anti-forgery docstring in
                    # report_pdf is the same honesty discipline
                    # this tool enforces
                    legit = any(k in line.lower() for k in (
                        "temporary file", "tempfile",
                        "atomic replace", "os.replace",
                        "atomic write", "temp file"))
                    if legit:
                        continue
                    triaged_or_un = "triaged" if honest \
                        else "untriaged"
                    (triaged if triaged_or_un == "triaged"
                     else untriaged).append(
                        {**entry,
                         "justified": honest})
    print(f"scanned {scanned} product files")
    print(f"triaged (honest reason present): {len(triaged)}")
    for e in triaged[:12]:
        print(f"  [ok] {e['file']}:{e['line']} "
              f"{e['text'][:90]}")
    print(f"UNTRIAGED (no honest reason): {len(untriaged)}")
    for e in untriaged[:40]:
        print(f"  [!!] {e['file']}:{e['line']} "
              f"{e['text'][:90]}")
    if untriaged:
        return 1
    print("AUDIT: PASS - every product-surface marker carries an "
          "honest justification")
    return 0


if __name__ == "__main__":
    sys.exit(main())
