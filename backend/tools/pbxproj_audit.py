#!/usr/bin/env python
"""DAY-MARATHON-01 I12: pbxproj mounting audit (v3 - correct IDs).

ID facts (measured): this project's object IDs are 23-24 hex/word
chars (Mac legacy 00000000000000000000000A = 24; Windows product
AAAAPROD010000000000001 = 23).

Builds the ID graph:
  buildfile(id) -> fileref(id) -> path
  sources-phase  -> [buildfile ids] -> resolved paths
  groups        -> [fileref ids]   -> resolved paths

A product .swift on disk must have: a fileref, a Sources-phase
membership, and a group mention. Orphan check: filerefs with a
path but never in any group are flagged (they exist but are
invisible in Xcode's navigator and may be silently dead).
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
PBXPROJ = REPO / "WorkCam.xcodeproj" / "project.pbxproj"

ID = r"[0-9A-F]{23,24}|AAAAPROD\w+"


def main() -> int:
    text = PBXPROJ.read_text(encoding="utf-8")

    # PBXFileReference: <ID> [/* comment */] = {isa = PBXFileReference; ...swift... path = X; ...}
    fileref_to_path: dict[str, str] = {}
    for m in re.finditer(
            rf"({ID})(?: /\*[^*]*\*/)? = \{{"
            rf"isa = PBXFileReference;[^}}]*?"
            rf"sourcecode\.swift; path = ([^;]+);", text):
        fileref_to_path[m.group(1)] = m.group(2)

    # PBXBuildFile: <ID> [/* comment */] = {isa = PBXBuildFile; fileRef = <ID>; };
    buildfile_to_ref: dict[str, str] = {}
    for m in re.finditer(
            rf"({ID})(?: /\*[^*]*\*/)? = \{{isa = PBXBuildFile; "
            rf"fileRef = ({ID})"
            rf"(?: /\*[^*]*\*/)?;?\s*\}};", text):
        buildfile_to_ref[m.group(1)] = m.group(2)

    # Sources phases: two targets (app + UITests)
    src_section = text.split("Begin PBXSourcesBuildPhase section", 1)
    sources_ids: set[str] = set()
    if len(src_section) > 1:
        body = src_section[1].split("End PBXSourcesBuildPhase", 1)[0]
        for m in re.finditer(rf"files = \(([^)]*)\)", body):
            for tok in re.findall(
                    rf"({ID})(?: /\*[^*]*\*/)?", m.group(1)):
                sources_ids.add(tok)

    # Groups
    grp_section = text.split("Begin PBXGroup section", 1)
    group_ids: set[str] = set()
    if len(grp_section) > 1:
        body = grp_section[1].split("End PBXGroup section", 1)[0]
        for tok in re.findall(rf"({ID})(?: /\*[^*]*\*/)?,", body):
            group_ids.add(tok)

    # resolve
    sources_paths: set[str] = set()
    unresolved_sources: list[str] = []
    for bf in sources_ids:
        ref = buildfile_to_ref.get(bf)
        if ref and ref in fileref_to_path:
            sources_paths.add(fileref_to_path[ref])
        elif ref:
            unresolved_sources.append(bf)

    group_paths: set[str] = set()
    for ref in group_ids:
        if ref in fileref_to_path:
            group_paths.add(fileref_to_path[ref])

    all_paths = set(fileref_to_path.values())

    # disk files
    disk: list[str] = []
    for d in ["App", "Core", "Features", "Tests/UI"]:
        base = REPO / d
        if base.is_dir():
            for f in base.rglob("*.swift"):
                disk.append(f.relative_to(REPO).as_posix())
    disk.sort()

    def mounted(paths: set[str], rel: str) -> bool:
        name = rel.split("/")[-1]
        return any(p == rel or p == name
                   or p.endswith("/" + name) for p in paths)

    problems: list[str] = []
    for rel in disk:
        missing = []
        if not mounted(all_paths, rel):
            missing.append("PBXFileReference")
        if not mounted(sources_paths, rel):
            missing.append("Sources-phase")
        if not mounted(group_paths, rel):
            missing.append("Group-children")
        if missing:
            problems.append(f"{rel}: missing {', '.join(missing)}")

    # orphan check: filerefs never in any group
    for rid, path in sorted(fileref_to_path.items(),
                            key=lambda kv: kv[1]):
        if rid not in group_ids and mounted(all_paths, path):
            problems.append(f"ORPHAN (no group): {path}")

    print(f"disk .swift files:            {len(disk)}")
    print(f"swift PBXFileReference:       {len(fileref_to_path)}")
    print(f"PBXBuildFile records:         {len(buildfile_to_ref)}")
    print(f"Sources-phase memberships:   {len(sources_ids)} ids"
          f" ({len(sources_paths)} resolved, "
          f"{len(unresolved_sources)} unresolved)")
    print(f"Group-children swift paths:  {len(group_paths)}")
    print()
    if problems:
        print(f"PROBLEMS ({len(problems)}):")
        for p in problems:
            print(f"  - {p}")
        return 1
    print("PBXPROJ AUDIT: PASS - every product .swift mounted "
          "in fileref+sources+group; no orphans")
    return 0


if __name__ == "__main__":
    sys.exit(main())
