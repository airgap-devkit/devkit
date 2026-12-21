#!/usr/bin/env python3
"""Plan an autonomous tool-update release.

Reads the check-updates.sh --json report and emits `key=value` lines suitable
for appending to $GITHUB_OUTPUT. Decides which tools may be auto-bumped, whether
companion Linux builds are needed, and the next app version.

Usage:
    python3 plan-auto-release.py <updates.json> <version.go>

Environment:
    FORCE_VERSION   override the computed next version (PEP 440)
    DRY             "true" to suppress the publish flag
"""
import json
import os
import re
import sys

# Hand-staged tools — never auto-bumped (WinLibs layout / lcov Makefile+shims).
MANUAL = {"gcc", "lcov"}
# Tools whose musl/RHEL/static variants come from a build-*.yml companion.
COMPANION = {"llvm", "cmake", "ninja", "sqlite"}


def main() -> int:
    updates = json.load(open(sys.argv[1], encoding="utf-8"))
    version_go = open(sys.argv[2], encoding="utf-8").read()

    avail = [t for t in updates if t.get("status") == "update available"]
    manual = sorted(t["id"] for t in avail if t["id"] in MANUAL)

    # Stageable = available, not hand-staged, with a resolvable version + source.
    stageable = [
        t for t in avail
        if t["id"] not in MANUAL
        and t.get("latest_version")
        and t.get("github_repo")
    ]
    auto_tools = [{"tool_id": t["id"], "version": t["latest_version"]} for t in stageable]
    by_id = {t["id"]: t["latest_version"] for t in stageable}
    companion = any(t["id"] in COMPANION for t in stageable)

    forced = os.environ.get("FORCE_VERSION", "").strip()
    if forced:
        nextv = forced
    else:
        cur = re.search(r'AppVersion\s*=\s*"([^"]+)"', version_go).group(1)
        base = cur.split("-")[0]
        a, b, c = (base.split(".") + ["0", "0", "0"])[:3]
        nextv = f"{a}.{b}.{int(c) + 1}"

    has_auto = bool(auto_tools)
    dry = os.environ.get("DRY", "") == "true"
    publish = has_auto and not companion and not dry

    print(f"has_auto={str(has_auto).lower()}")
    print(f"auto_tools={json.dumps(auto_tools)}")
    print(f"companion={str(companion).lower()}")
    print(f"llvm_version={by_id.get('llvm', '')}")
    print(f"cmake_version={by_id.get('cmake', '')}")
    print(f"ninja_version={by_id.get('ninja', '')}")
    print(f"manual_list={','.join(manual)}")
    print(f"next_version={nextv}")
    print(f"publish={str(publish).lower()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
