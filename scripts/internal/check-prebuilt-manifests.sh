#!/usr/bin/env bash
# Author: Nima Shafie
# =============================================================================
# check-prebuilt-manifests.sh
#
# Fail if any prebuilt manifest.json declares a per-platform artifact
# (platforms.<plat>.archive/.installer, or an extensions/files entry) that has
# NO resolvable SHA256 to verify it against. This catches the class of bug where
# a manifest promises an install the UI/CLI can never deliver — a missing or
# malformed checksum means fetch-artifacts.sh cannot fetch-and-verify the file,
# and the fail-closed installer aborts.
#
# SEMANTICS (Option B): the binaries themselves live OUTSIDE git — they are
#   published as release artifacts and rehydrated by fetch-artifacts.sh, which
#   verifies each file against the checksum recorded here. The repo tracks only
#   manifests. So "deliverable" is judged by checksum presence + well-formedness
#   (a whole-file sha256, or a complete part_sha256 split set), NOT by whether a
#   binary is committed. A declared artifact with no valid checksum is therefore
#   the Option-B analog of the old "missing file" and must fail.
#
# USAGE:  bash scripts/internal/check-prebuilt-manifests.sh [prebuilt-dir]
# EXIT:   0 = every declared artifact has a valid checksum; 1 = one or more do not.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PREBUILT="${1:-$REPO_ROOT/prebuilt}"

PY="$(command -v python3 || command -v python || true)"
[[ -n "$PY" ]] || { echo "[!!] python3 not found on PATH" >&2; exit 1; }

if "$PY" - "$PREBUILT" <<'EOF'
import json, os, glob, re, sys
root = sys.argv[1]
HEX64 = re.compile(r'^[0-9a-fA-F]{64}$')

def valid(sha):
    return isinstance(sha, str) and bool(HEX64.match(sha.strip()))

def has_checksum(entry):
    """True if this entry carries a verifiable SHA256 — a whole-file hash or a
    non-empty part_sha256 split set whose every part is a valid 64-hex digest."""
    parts = entry.get("part_sha256")
    if parts:
        return len(parts) > 0 and all(valid(v) for v in parts.values())
    for key in ("sha256", "installer_sha256", "portable_sha256"):
        if valid(entry.get(key)):
            return True
    return False

missing = []
for m in glob.glob(os.path.join(root, '**', 'manifest.json'), recursive=True):
    rel_m = os.path.relpath(m, root).replace(os.sep, '/')
    try:
        j = json.load(open(m))
    except Exception:
        continue

    # Platform-keyed payloads (tool archives / installers).
    for k, v in (j.get('platforms') or {}).items():
        if not isinstance(v, dict):
            continue
        name = v.get('archive') or v.get('installer') or v.get('package') or v.get('portable')
        if not name:
            continue
        if not has_checksum(v):
            missing.append((rel_m, k, name))

    # Filename-keyed payloads (vscode extensions, generic files/wheels).
    for schema in ('extensions', 'files'):
        for name, entry in (j.get(schema) or {}).items():
            if isinstance(entry, dict) and not has_checksum(entry):
                missing.append((rel_m, schema, name))

for man, k, name in sorted(missing):
    print(f'NO CHECKSUM  {k:16} {name}   (declared in {man})')
sys.exit(1 if missing else 0)
EOF
then
    echo "[OK] every manifest-declared artifact has a verifiable SHA256."
else
    echo "" >&2
    echo "[!!] Some declared artifacts have no resolvable checksum." >&2
    echo "     Under Option B the binaries live in release artifacts, not git — but" >&2
    echo "     each must still carry a whole-file 'sha256' or a complete 'part_sha256'" >&2
    echo "     set so fetch-artifacts.sh can verify it. Regenerate the manifest with" >&2
    echo "     generate-manifest.py, or drop the undeliverable platform key." >&2
    exit 1
fi
