#!/usr/bin/env bash
#
# Offline test for scripts/check-env.sh — proves it passes a complete .env, fails a
# missing/empty key, and NEVER prints values.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../scripts/check-env.sh"
REQ="$HERE/fixtures/env/required.env.example"

pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗ %s\033[0m\n' "$1"; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. complete .env → passes (exit 0)
printf 'FOO=1\nBAR=2\nBAZ=3\n' > "$tmp/good.env"
if bash "$SCRIPT" --env "$tmp/good.env" --required "$REQ" >/dev/null; then
  pass "complete .env passes"
else
  fail "complete .env should have passed"
fi

# 2. missing key → fails (exit non-zero)
printf 'FOO=1\nBAR=2\n' > "$tmp/missing.env"
if bash "$SCRIPT" --env "$tmp/missing.env" --required "$REQ" >/dev/null 2>&1; then
  fail "missing key should have failed"
else
  pass "missing key fails"
fi

# 3. empty value → fails (BAZ= with no value)
printf 'FOO=1\nBAR=2\nBAZ=\n' > "$tmp/empty.env"
if bash "$SCRIPT" --env "$tmp/empty.env" --required "$REQ" >/dev/null 2>&1; then
  fail "empty value should have failed"
else
  pass "empty value fails"
fi

# 4. NEVER prints values (critical for CI log safety)
printf 'FOO=supersecretvalue\nBAR=2\nBAZ=3\n' > "$tmp/secret.env"
out="$(bash "$SCRIPT" --env "$tmp/secret.env" --required "$REQ")"
if printf '%s' "$out" | grep -q 'supersecretvalue'; then
  fail "LEAK: check-env printed a value"
else
  pass "never prints values (names only)"
fi

printf '\n\033[32mPASS\033[0m — check-env behaves.\n'
