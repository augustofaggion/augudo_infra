#!/usr/bin/env bash
#
# check-env.sh — verify a .env file has every required key, each with a non-empty value.
# ------------------------------------------------------------------------------------
# Prints KEY NAMES and present/missing only — NEVER values — so it's safe to run in CI
# logs. Exits non-zero if any required key is missing or empty, which fails the deploy
# BEFORE it touches the host. This is the safety net for the "pasted one big ENV_FILE
# and forgot a line" mistake.
#
# Required keys come from a reference file (e.g. a committed deploy/.env.example):
# every line like `KEY=...` or a bare `KEY` contributes KEY; blank lines and #comments
# are ignored. The reference file holds keys only, no real values — safe to commit.
#
# Usage:
#   ./scripts/check-env.sh --env <.env file> --required <reference file>
set -euo pipefail

ENV_FILE=""
REQ_FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --env)      ENV_FILE="$2"; shift 2 ;;
    --required) REQ_FILE="$2"; shift 2 ;;
    -h|--help)  awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"; exit 0 ;;
    *) echo "✗ Unknown argument: $1" >&2; exit 1 ;;
  esac
done
[ -f "$ENV_FILE" ] || { echo "✗ env file not found: $ENV_FILE" >&2; exit 1; }
[ -f "$REQ_FILE" ] || { echo "✗ required-keys file not found: $REQ_FILE" >&2; exit 1; }

# Keys that have a NON-EMPTY value in the env file (KEY=something).
have="$(grep -E '^[A-Za-z_][A-Za-z0-9_]*=.+' "$ENV_FILE" | sed -E 's/=.*//' | sort -u)"
# Required key names from the reference file (strip at first '=' or whitespace).
required="$(grep -E '^[A-Za-z_]' "$REQ_FILE" | sed -E 's/[=[:space:]].*//' | sort -u)"

echo "Checking .env against $(basename "$REQ_FILE") …"
missing=0
while IFS= read -r key; do
  [ -z "$key" ] && continue
  if printf '%s\n' "$have" | grep -qx "$key"; then
    printf '  \033[32m✓\033[0m %s\n' "$key"
  else
    printf '  \033[31m✗ MISSING\033[0m %s\n' "$key"
    missing=$((missing + 1))
  fi
done <<EOF
$required
EOF

if [ "$missing" -gt 0 ]; then
  printf '\n\033[31m✗ %d required key(s) missing or empty — fix ENV_FILE before deploying.\033[0m\n' "$missing"
  exit 1
fi
printf '\n\033[32m✓ all required keys present.\033[0m\n'
