#!/usr/bin/env bash
#
# The one command. Run everything that must pass before you trust a change
# to the build/push tooling:
#
#   1. actionlint  — is the workflow YAML itself still valid?
#   2. build-push  — does the build + two-tag + push behavior still work?
#
# Exit 0 = safe to commit / tag.   Run:  ./tests/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"
fail() { printf '\033[31m✗ %s\033[0m\n' "$1"; exit 1; }

# ---------------------------------------------------------------------------
# 1. actionlint — lint the workflow files.
#    Prefer a locally installed binary; otherwise use the official Docker
#    image so nothing needs installing. If neither is reachable, warn (don't
#    block) so the suite still runs offline.
# ---------------------------------------------------------------------------
printf '\033[1m[1/2] actionlint\033[0m\n'
if command -v actionlint >/dev/null 2>&1; then
  ( cd "$REPO_ROOT" && actionlint ) && echo "  ✓ workflows valid" || fail "actionlint found problems"
elif docker info >/dev/null 2>&1; then
  docker run --rm -v "$REPO_ROOT":/repo -w /repo rhysd/actionlint:latest -color \
    && echo "  ✓ workflows valid" || fail "actionlint found problems"
else
  printf '  \033[33m! actionlint unavailable (no binary, no docker) — skipped\033[0m\n'
fi

# ---------------------------------------------------------------------------
# 2. build-push behavior test
# ---------------------------------------------------------------------------
printf '\n\033[1m[2/2] build-push behavior\033[0m\n'
bash "$HERE/build-push.test.sh"

printf '\n\033[32mALL CHECKS PASSED\033[0m\n'
