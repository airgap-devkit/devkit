#!/usr/bin/env bash
# Author: Nima Shafie
# =============================================================================
# check-prebuilt-artifacts.sh
#
# Option B companion to check-prebuilt-manifests.sh. Where that check asserts
# every declared artifact has a resolvable SHA256 (a manifest/authoring check
# that runs in CI with no binaries present), THIS check asserts every declared
# artifact file is actually PRESENT ON DISK in the prebuilt working tree — the
# guarantee a publisher needs before uploading a release (publish-artifacts.sh)
# or building an offline bundle, so the tag/bundle is a complete, installable set.
#
# Enumerates each manifest's required files for all platforms (whole archives and
# split .part-* sets alike) via enumerate-artifacts.py, and fails if any are not
# found under the prebuilt root.
#
# USAGE:  bash scripts/internal/check-prebuilt-artifacts.sh [prebuilt-dir]
# EXIT:   0 = every declared artifact file is present on disk; 1 = one or more absent.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PREBUILT="${1:-$REPO_ROOT/prebuilt}"

command -v python3 >/dev/null 2>&1 || { echo "[!!] python3 not found on PATH" >&2; exit 1; }

missing=0
while IFS= read -r manifest; do
    reldir="$(dirname "${manifest#"$PREBUILT"/}")"
    while IFS=$'\t' read -r name _sha; do
        [[ -z "$name" ]] && continue
        if [[ ! -f "$PREBUILT/$reldir/$name" ]]; then
            echo "ABSENT  $reldir/$name   (declared in ${manifest#"$PREBUILT"/})"
            missing=$((missing + 1))
        fi
    done < <(python3 "$SCRIPT_DIR/lib/enumerate-artifacts.py" "$manifest" all | tr -d '\r')
done < <(find "$PREBUILT" -name manifest.json -type f | sort)

if [[ "$missing" -gt 0 ]]; then
    echo "" >&2
    echo "[!!] $missing declared artifact file(s) are not present on disk in prebuilt/." >&2
    echo "     This tree is manifests-only or partially staged; a release/bundle built" >&2
    echo "     from it would be incomplete. Rehydrate with fetch-artifacts.sh (from the" >&2
    echo "     previous release tag) and overlay any newly-staged tool bumps." >&2
    exit 1
fi
echo "[OK] every manifest-declared artifact file is present on disk in prebuilt/."
