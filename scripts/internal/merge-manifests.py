#!/usr/bin/env python3
"""Merge several per-platform prebuilt manifests into one complete manifest.

A companion tool (LLVM, CMake) is staged in pieces on different runners:
  - stage-tool.yml  -> windows + linux-x64 (glibc) platform keys
  - build-*.yml      -> rhel8/9/10 + musl platform keys
Each piece writes its own manifest.json for the same tool+version. This deep-
merges their "platforms" maps into one manifest so fetch-artifacts.sh sees every
platform. It refuses to merge manifests for a different tool/version, and refuses
to silently overwrite a platform that two inputs define differently.

It does NOT know the full set of platforms a tool should have -- it only unions
what it is given. Coverage (did we collect every expected platform?) is the
caller's responsibility; see --require.

Usage:
    merge-manifests.py <out.json> <in1.json> <in2.json> [<in3.json> ...]
                       [--require plat1,plat2,...]

Exit: 0 merged OK; 2 conflict / mismatch / missing required platform.
"""
import json
import sys


def _die(msg: str) -> "NoReturn":
    print(f"merge-manifests: {msg}", file=sys.stderr)
    sys.exit(2)


def main(argv: list[str]) -> int:
    args = [a for a in argv if not a.startswith("--")]
    require = []
    for a in argv:
        if a.startswith("--require"):
            _, _, val = a.partition("=")
            require = [p for p in val.split(",") if p]
    if len(args) < 3:
        print(__doc__, file=sys.stderr)
        return 2

    out_path, in_paths = args[0], args[1:]
    manifests = [json.load(open(p, encoding="utf-8")) for p in in_paths]

    tools = {m.get("tool") for m in manifests}
    versions = {str(m.get("version")) for m in manifests}
    if len(tools) != 1:
        _die(f"inputs disagree on tool: {sorted(tools)}")
    if len(versions) != 1:
        _die(f"inputs disagree on version: {sorted(versions)}")

    merged = dict(manifests[0])  # seed top-level fields from the first input
    platforms: dict = {}
    for m, path in zip(manifests, in_paths):
        for key, entry in (m.get("platforms") or {}).items():
            if key in platforms and platforms[key] != entry:
                _die(f"conflicting definitions for platform '{key}' "
                     f"(second seen in {path})")
            platforms[key] = entry

    merged["platforms"] = dict(sorted(platforms.items()))

    # Union a couple of informational top-level fields rather than first-wins.
    comps = sorted({m.get("compression") for m in manifests if m.get("compression")})
    if comps:
        merged["compression"] = "+".join(dict.fromkeys("+".join(comps).split("+")))

    missing = [p for p in require if p not in platforms]
    if missing:
        _die(f"required platform(s) absent after merge: {missing} "
             f"(have: {sorted(platforms)})")

    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(merged, fh, indent=2)
        fh.write("\n")
    print(f"merged {len(in_paths)} manifest(s) -> {out_path} "
          f"[{len(platforms)} platforms: {', '.join(sorted(platforms))}]")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
