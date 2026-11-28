#!/usr/bin/env bash
#
# Tier-2 smoke test for scripts/deploy.sh — a REAL deploy against an SSH target,
# then a check that the stack actually came up. Cleans up after itself.
#
# The target is host-agnostic:
#   make test-deploy                               # localhost (your own Mac)
#   DEPLOY_TEST_HOST=100.x.y.z make test-deploy    # the "vpn" version — a Tailscale box
#
# localhost needs Remote Login on (System Settings → General → Sharing → Remote Login).
# A remote host needs your SSH key/agent to reach it (e.g. over Tailscale).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST="${DEPLOY_TEST_HOST:-localhost}"
REMOTE_DIR="${DEPLOY_TEST_DIR:-/tmp/augudo-deploy-test}"
FIXTURE="$HERE/fixtures/deploy/compose.test.yml"
PORT=8099

# docker isn't on the non-interactive-ssh PATH on macOS localhost (Docker Desktop lives
# in /usr/local/bin). Point deploy.sh at it there. Override with DEPLOY_TEST_REMOTE_PATH.
REMOTE_PATH="${DEPLOY_TEST_REMOTE_PATH:-}"
if [ -z "$REMOTE_PATH" ] && [ "$HOST" = "localhost" ]; then
  REMOTE_PATH="/usr/local/bin"
fi
PATH_PREFIX=""
[ -n "$REMOTE_PATH" ] && PATH_PREFIX="export PATH=\"$REMOTE_PATH:\$PATH\"; "

pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗ %s\033[0m\n' "$1"; exit 1; }
info() { printf '\033[36m• %s\033[0m\n' "$1"; }

cleanup() {
  # fail fast (don't hang on an unreachable host), and never change the exit code
  ssh -o BatchMode=yes -o ConnectTimeout=5 "$HOST" \
    "cd '$REMOTE_DIR' 2>/dev/null && docker compose down -v >/dev/null 2>&1; rm -rf '$REMOTE_DIR'" >/dev/null 2>&1 || true
}
trap cleanup EXIT

info "Target: $HOST:$REMOTE_DIR   (fixture: nginx)"

# --- preflight: SSH reachable? --------------------------------------------
if ! ssh -o BatchMode=yes -o ConnectTimeout=5 "$HOST" true 2>/dev/null; then
  if [ "$HOST" = "localhost" ]; then
    fail "Can't SSH to localhost. Turn on System Settings → General → Sharing → Remote Login, then re-run. (Or target a box: DEPLOY_TEST_HOST=<host> make test-deploy)"
  fi
  fail "Can't SSH to $HOST — check your key/agent and that the host is reachable."
fi
pass "SSH to $HOST works"

# --- preflight: docker present on the target ------------------------------
if ssh "$HOST" "${PATH_PREFIX}command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1"; then
  pass "docker + compose present on $HOST"
else
  fail "docker/compose not found on $HOST over a non-interactive ssh shell (PATH issue?)"
fi

ssh "$HOST" "mkdir -p '$REMOTE_DIR'"

# --- the actual thing under test ------------------------------------------
DEPLOY_ARGS=(--host "$HOST" --path "$REMOTE_DIR" --compose "$FIXTURE" --tag alpine)
[ -n "$REMOTE_PATH" ] && DEPLOY_ARGS+=(--remote-path "$REMOTE_PATH")
if "$HERE/../scripts/deploy.sh" "${DEPLOY_ARGS[@]}"; then
  pass "deploy.sh ran without error"
else
  fail "deploy.sh exited non-zero"
fi

# --- assert the stack is actually serving ---------------------------------
ok=0
for _ in $(seq 1 15); do
  if curl -fsS "http://$HOST:$PORT" >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done
[ "$ok" -eq 1 ] \
  && pass "nginx responds on http://$HOST:$PORT" \
  || fail "nothing responded on http://$HOST:$PORT after deploy"

printf '\n\033[32mPASS\033[0m — deploy.sh brought the stack up on %s.\n' "$HOST"
