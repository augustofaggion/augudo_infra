#!/usr/bin/env bash
#
# Local mirror of .github/workflows/build-push.yml
# -------------------------------------------------
# Proves, entirely on your laptop with no GitHub and no GHCR, that the
# build + two-tag + push behavior the workflow relies on still works.
#
# It pushes to a THROWAWAY local registry (registry:2 on localhost), so the
# mechanics are identical to the real workflow; only GHCR auth and GitHub's
# build cache are left untested (both are environment-specific).
#
# Exit 0 = the contract holds. Any assertion failure exits non-zero.
#
# Run:  ./tests/build-push.test.sh
set -euo pipefail

# --- config -----------------------------------------------------------------
REGISTRY_PORT="${REGISTRY_PORT:-5001}"          # 5001, not 5000: macOS AirPlay uses 5000
REGISTRY="localhost:${REGISTRY_PORT}"
REGISTRY_NAME="augudo-test-registry"
IMAGE_NAME="${IMAGE_NAME:-sample-app}"
# Mixed-case on purpose: the workflow lowercases the owner, so we assert we do too.
RAW_OWNER="${RAW_OWNER:-Augustofaggion}"
SHA="${SHA:-$(git rev-parse --short HEAD 2>/dev/null || echo testsha)}"
FIXTURE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/fixtures/sample-app"

# --- tiny test harness ------------------------------------------------------
pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗ %s\033[0m\n' "$1"; exit 1; }
info() { printf '\033[36m• %s\033[0m\n' "$1"; }

cleanup() {
  docker rm -f "$REGISTRY_NAME" >/dev/null 2>&1 || true
  docker rmi "${REF}:${SHA}" "${REF}:latest" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# --- 0. preconditions -------------------------------------------------------
docker info >/dev/null 2>&1 || fail "Docker daemon is not running — start Docker Desktop."

# --- 1. mirror the workflow's 'meta' step (lowercasing) ---------------------
OWNER="$(echo "$RAW_OWNER" | tr '[:upper:]' '[:lower:]')"
REF="${REGISTRY}/${OWNER}/${IMAGE_NAME}"
REPO_PATH="${OWNER}/${IMAGE_NAME}"
info "Image ref: ${REF}  (tags: ${SHA}, latest)"

# ASSERT: the computed ref is fully lowercase (GHCR rejects uppercase).
[ "$REF" = "$(echo "$REF" | tr '[:upper:]' '[:lower:]')" ] \
  && pass "owner is lowercased ('$RAW_OWNER' -> '$OWNER')" \
  || fail "ref contains uppercase: $REF"

# --- 2. throwaway local registry -------------------------------------------
docker rm -f "$REGISTRY_NAME" >/dev/null 2>&1 || true
docker run -d --name "$REGISTRY_NAME" -p "${REGISTRY_PORT}:5000" registry:2 >/dev/null
# wait for it to answer
for _ in $(seq 1 20); do
  curl -fsS "http://${REGISTRY}/v2/" >/dev/null 2>&1 && break
  sleep 0.5
done
curl -fsS "http://${REGISTRY}/v2/" >/dev/null 2>&1 \
  && pass "local registry is up on ${REGISTRY}" \
  || fail "local registry never became ready on ${REGISTRY}"

# --- 3. build with BOTH tags (same as the workflow) ------------------------
docker build -q -t "${REF}:${SHA}" -t "${REF}:latest" "$FIXTURE_DIR" >/dev/null \
  && pass "image builds (both tags applied)" \
  || fail "docker build failed"

# --- 4. push both tags ------------------------------------------------------
docker push -q "${REF}:${SHA}" >/dev/null   && \
docker push -q "${REF}:latest" >/dev/null   \
  && pass "both tags pushed to registry" \
  || fail "docker push failed"

# --- 5. ASSERT the registry really has both tags ---------------------------
TAGS_JSON="$(curl -fsS "http://${REGISTRY}/v2/${REPO_PATH}/tags/list")"
echo "$TAGS_JSON" | grep -q "\"${SHA}\"" \
  && pass "registry lists the :${SHA} tag" \
  || fail "sha tag missing from registry. Got: $TAGS_JSON"
echo "$TAGS_JSON" | grep -q '"latest"' \
  && pass "registry lists the :latest tag" \
  || fail "latest tag missing from registry. Got: $TAGS_JSON"

# --- 6. smoke test: the image actually runs and exits 0 --------------------
OUT="$(docker run --rm "${REF}:latest")"
[ "$OUT" = "augudo-infra sample-app ok" ] \
  && pass "container runs and prints expected output" \
  || fail "unexpected container output: '$OUT'"

printf '\n\033[32mPASS\033[0m — build/push contract holds.\n'
