# Automated tool updates & releases (CI/CD)

Goal: upstream tool updates are detected, built, and released **on GitHub
runners** — no multi-GB downloads or builds on a developer PC.

## Pipeline

```
check-updates.yml (weekly)         detect new upstream versions → tracking issue
        │
auto-release.yml (weekly, 2h later)
   detect ─ which tools can be auto-bumped (excludes gcc, lcov)
     │
   stage ───────────────► stage-tool.yml  (windows-latest + ubuntu-latest)
     │                     apply-tool-update.sh → staged-<tool>-<os> artifacts
   build_llvm ───────────► build-llvm-linux.yml   (RHEL 8/9/10 + musl)
   build_musl ───────────► build-buildtools-musl.yml (CMake/Ninja musl)
     │
   publish ─ (simple-only sets) commit submodules → release.sh --upload
     │                            → GitHub release + ~15 GB artifacts + PyPI
   notify ─ comment the tracking issue with results / remaining steps
```

`build-sqlite-static.yml` is also `workflow_call`-ready but stays manual (SQLite
is a `manual-check` tool with no GitHub release to diff against).

## What is fully autonomous vs. assisted

| Tools | Behaviour |
|-------|-----------|
| **Simple** — conan, git, osslsigncode, zlib (single cross-platform manifest) | **End-to-end autonomous**: staged on runners → published to GitHub + PyPI with no human action. |
| **Companion** — llvm, cmake, ninja (need musl/RHEL legs) | Win+glibc staged **and** the Linux/musl builds run **on runners automatically** (PC pain gone). Auto-publish is **skipped** — merging the per-platform manifests into one is not yet scripted — and the remaining steps are posted to the tracking issue. |
| **Manual** — gcc, lcov | Never auto-bumped (hand-staging: WinLibs layout / lcov Makefile+perl shims). Reported only. |

## Safety rails (no human gate)

- `gcc`/`lcov` are hard-excluded in `detect`.
- `publish` runs only if **every** staging/build job succeeded (`!failure()`).
- `publish` auto-runs only for **simple-only** update sets; mixed/companion sets
  stop before publish.
- `release.sh` runs `check-prebuilt-artifacts.sh` and **refuses to publish an
  incomplete `prebuilt/` tree** — a bad/partial stage fails closed, never ships.
- Dispatch with `dry_run: true` to stage+build on runners without publishing.

## Required secrets / variables

| Secret | Used by | Purpose |
|--------|---------|---------|
| `DEVKIT_PAT` | auto-release, stage-tool | Classic PAT, `repo` scope on `airgap-devkit/{devkit,tools,prebuilt}`. Submodule init + push, `main` push + tag, GitHub release. |
| `PYPI_API_TOKEN` | auto-release (publish) | PyPI upload token (`twine`, user `__token__`). |
| `PREBUILT_TOKEN` | build-llvm-linux (existing) | Push LLVM manifests to `prebuilt`. |
| `CODESIGN_CERT_B64`, `CODESIGN_PASSWD`, `GPG_PRIVATE_KEY`, `GPG_KEY_PASSPHRASE`, `GPG_KEY_ID`, `VT_API_KEY` | sign-and-scan (existing) | Signing + VirusTotal (publish currently uses `--skip-sign --skip-vt`; wire these in to sign automatically). |

## Arming / disarming

Scheduled runs only fire from the **default branch**. This pipeline is therefore
**disarmed until `auto-release.yml` is merged to `main`**. To pause it later,
comment out the `schedule:` block or disable the workflow in the Actions tab.
It remains manually runnable via **Actions → Autonomous tool release → Run**.

## First-run guidance

GitHub Actions logic cannot be validated locally. Do the first run **manually and
watched**:

1. `DEVKIT_PAT` + `PYPI_API_TOKEN` added to repo secrets.
2. Dispatch `auto-release` with `dry_run: true` — confirm `detect`, `stage`, and
   any `build_*` jobs go green and produce artifacts.
3. Dispatch again without `dry_run` on a run with only simple tools pending to
   confirm the publish path end-to-end.
4. Then rely on the weekly schedule.

## Remaining work to make companion tools fully autonomous

The merge building block exists: **`scripts/internal/merge-manifests.py`** unions
a tool's per-platform manifests (windows/glibc from `stage-tool`, rhel/musl from
`build-*`) into one `manifest.json`, erroring on tool/version mismatch or
conflicting platform entries, with a `--require plat1,plat2,...` coverage gate:

```bash
python3 scripts/internal/merge-manifests.py \
  prebuilt/toolchains/llvm/<ver>/manifest.json \
  <staged-win-glibc-manifest> <built-rhel-musl-manifest> \
  --require=windows,linux-x64,linux-rhel8,linux-rhel9,linux-rhel10,linux-x64-musl
```

To close the loop, the `publish` job must, for companion sets: collect each
platform's manifest, run `merge-manifests.py --require=<expected set>`, place the
binary parts, then proceed to `release.sh`. It is deliberately **not yet wired
into auto-publish** — `check-prebuilt-artifacts.sh` only checks file *presence*,
not platform *coverage*, so an un-vetted merge could ship a tool missing a
platform. Validate the merge against a real companion bump (dispatch with
`dry_run: true`) before enabling companion auto-publish. Per-tool expected
platform sets should live in each `devkit.json` to feed `--require`.
