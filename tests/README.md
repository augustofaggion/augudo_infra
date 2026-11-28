# tests/

Local, offline checks for the reusable workflows. **The point:** prove a change
to the tooling works on your laptop *before* it's tagged and before any app
imports it. No GitHub, no GHCR, no live VPS involved.

## Run everything

```bash
./tests/run.sh
```

Exit `0` = safe to commit and tag. Anything red = you broke a contract.

## What it checks

| Check | What it guards | How |
|---|---|---|
| **actionlint** | the workflow YAML is still valid | lints `.github/workflows/` (local binary, else the `rhysd/actionlint` Docker image) |
| **build-push** | build + two-tag (`:sha`, `:latest`) + push still works | builds a fixture image and pushes it to a throwaway local `registry:2` on `localhost:5001`, then verifies both tags landed and the image runs |

## What it does NOT test (and why)

These are environment-specific — they only exist inside GitHub Actions, so a
local test can't exercise them honestly:

- **GHCR authentication** (`GITHUB_TOKEN` login) — needs real GitHub creds.
- **GitHub Actions build cache** (`cache-from/to: gha`) — GitHub-only backend.

Everything else the workflow does — compute the image ref, lowercase the owner,
build, apply both tags, push, make the tags retrievable — is covered locally.

## The fixture

`fixtures/sample-app/` is a deliberately trivial image (Alpine + a script that
prints one line and exits 0). **Keep it boring.** It is not a real app — if you
grow it, the test starts failing for app reasons instead of infra reasons, which
defeats the purpose. The test should go red *only* when build/push behavior changes.

## Requirements

- Docker Desktop running (provides Docker + buildx; the registry and actionlint
  run as containers, so nothing else needs installing).

## Notes

- Port **5001**, not 5000: macOS AirPlay Receiver listens on 5000 and would make
  the registry look broken. Override with `REGISTRY_PORT=NNNN ./tests/run.sh` if 5001 clashes.
- The local registry container (`augudo-test-registry`) and the built images are
  removed automatically when the test exits.
