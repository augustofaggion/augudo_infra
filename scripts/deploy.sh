#!/usr/bin/env bash
#
# deploy.sh — push a compose stack to a host and bring it up on a pinned image tag.
# ---------------------------------------------------------------------------------
# Runnable BY HAND from your laptop (over Tailscale) and from CI — identical either
# way. The caller owns the SSH connection (your ssh-agent locally, an injected key
# in CI); this script only calls `ssh`/`scp`, it never manages keys or secrets.
#
# What it does:
#   1. copies the compose file to  <host>:<path>/docker-compose.yml
#   2. on the host: IMAGE_TAG=<tag> docker compose pull && up -d && image prune -f
#
# The compose file must reference the tag, e.g.:
#   image: ghcr.io/you/app-backend:${IMAGE_TAG:-latest}
# so a deploy pins an exact build and a ROLLBACK is just this script with an older
# --tag. Secrets/.env are NOT handled here — they live on the box (rendered
# separately). This script is pure "pull the pinned image and restart".
#
# Usage:
#   ./scripts/deploy.sh --host <host> --path <dir> [--compose <file>] [--tag <sha>]
#                       [--remote-path <dir>] [--dry-run]
#
# --remote-path prepends a dir to PATH on the host, for targets where docker isn't on
# the default non-interactive-ssh PATH (e.g. testing against macOS localhost, where
# Docker Desktop lives in /usr/local/bin). Real Linux hosts don't need it.
#
# Examples:
#   # from your laptop, over Tailscale:
#   ./scripts/deploy.sh --host 100.x.y.z --path /opt/augudo-blog --tag "$(git rev-parse HEAD)"
#   # rollback to a previous build:
#   ./scripts/deploy.sh --host 100.x.y.z --path /opt/augudo-blog --tag <older-sha>
#   # see exactly what it would run, touching nothing:
#   ./scripts/deploy.sh --host box --path /opt/app --tag abc123 --dry-run
set -euo pipefail

HOST=""
DEPLOY_PATH=""
COMPOSE_FILE="deploy/compose.prod.yml"
TAG="latest"
REMOTE_PATH=""
DRY_RUN=0

usage() {
  # print the header comment block (skip the shebang, stop at the first code line)
  awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --host)    HOST="$2"; shift 2 ;;
    --path)    DEPLOY_PATH="$2"; shift 2 ;;
    --compose) COMPOSE_FILE="$2"; shift 2 ;;
    --tag)         TAG="$2"; shift 2 ;;
    --remote-path) REMOTE_PATH="$2"; shift 2 ;;
    --dry-run)     DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "✗ Unknown argument: $1" >&2; echo "Run with --help for usage." >&2; exit 1 ;;
  esac
done

[ -n "$HOST" ]        || { echo "✗ --host is required" >&2; exit 1; }
[ -n "$DEPLOY_PATH" ] || { echo "✗ --path is required" >&2; exit 1; }
[ -f "$COMPOSE_FILE" ] || { echo "✗ compose file not found: $COMPOSE_FILE" >&2; exit 1; }

# Optional PATH prefix for the host (expanded locally now; remote $PATH stays literal).
PATH_LINE=""
[ -n "$REMOTE_PATH" ] && PATH_LINE="export PATH=\"$REMOTE_PATH:\$PATH\""

# The commands that run ON the host. $DEPLOY_PATH and $TAG are expanded locally now,
# so the box receives literal, already-quoted values.
REMOTE_SCRIPT="$(cat <<REMOTE
set -euo pipefail
$PATH_LINE
cd "$DEPLOY_PATH"
export IMAGE_TAG="$TAG"
docker compose pull
docker compose up -d
docker image prune -f
REMOTE
)"

echo "→ Deploy: $HOST:$DEPLOY_PATH   compose=$COMPOSE_FILE   tag=$TAG"

if [ "$DRY_RUN" -eq 1 ]; then
  echo "DRY-RUN> scp \"$COMPOSE_FILE\" \"$HOST:$DEPLOY_PATH/docker-compose.yml\""
  echo "DRY-RUN> ssh \"$HOST\" bash -s <<'REMOTE'"
  # shellcheck disable=SC2001  # multiline per-line prefix is clearest with sed
  echo "$REMOTE_SCRIPT" | sed 's/^/DRY-RUN>   /'
  echo "DRY-RUN> REMOTE"
  echo "✓ dry-run only — nothing was changed"
  exit 0
fi

scp "$COMPOSE_FILE" "$HOST:$DEPLOY_PATH/docker-compose.yml"
echo "$REMOTE_SCRIPT" | ssh "$HOST" bash -s
echo "✓ Deployed tag '$TAG' to $HOST:$DEPLOY_PATH"
