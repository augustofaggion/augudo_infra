# augudo-infra

The DevOps lab for augudo. This repo is the **"how"** of deployment — the generic,
reusable CI/CD building blocks. The app repos (starting with `augudo_blog_v2`) are the
**"what"** — they import the workflows here and pass in their own specifics.

> **If you are Claude CLI reading this:** this file is the project brief. The
> "Roadmap" section below is an ordered, learn-as-you-go plan. Work one step at a time,
> smallest reversible change first. Do not jump ahead to Ansible/Terraform/staging —
> those are deliberately out of scope until the basics are solid. Confirm before any
> outward action (creating releases, pushing tags, touching the live VPS).

---

## Why this repo exists

Today, `augudo_blog_v2/.github/workflows/deploy.yml` does everything inline: a ~100-line
file with the Docker Compose file and the `.env` file written as heredocs inside a shell
`script:` block that runs over SSH. That works, but:

- The deploy logic can't be run or tested anywhere except inside GitHub Actions.
- Images are tagged `:latest` only — so there is **no rollback** and no deploy history.
- Nothing is reusable. A second project would mean copy-pasting the whole thing.

`augudo-infra` fixes this by turning deploy logic into **reusable GitHub workflows** +
**plain scripts**, versioned with git tags, that any app repo can import.

## The mental model: "what" vs "how"

| Lives **here** (augudo-infra, generic) | Lives in the **app repo** (specific) |
|---|---|
| *How* to build & push an image to GHCR | *Which* images (backend, frontend) |
| *How* to SSH over Tailscale and deploy  | *Which* compose file, which env vars  |
| *How* to run tests                      | the app source code                   |
| rollback / prune logic                  | —                                     |

The app repo answers *what*; this repo answers *how*. Add a second app later and it
reuses the same "how" with zero copy-paste.

---

## Target folder structure (where we're heading — not all built yet)

```
augudo-infra/
├── .github/workflows/
│   ├── build-push.yml        # on: workflow_call — generic build + push to GHCR
│   ├── resolve-env.yml       # on: workflow_call — read per-branch env vars → JSON
│   ├── deploy-vps.yml        # on: workflow_call — Tailscale + SSH deploy
│   └── test-django.yml       # on: workflow_call — generic Django test runner
├── actions/                  # composite actions (finer-grained, added later)
│   └── tailscale-ssh/
│       └── action.yml
├── scripts/                  # the real deploy logic — runnable locally AND in CI
│   ├── deploy.sh             # scp compose → pull → up -d → prune (runnable by hand)
│   ├── check-env.sh          # verify .env has all required keys (names only, no values)
│   └── rollback.sh           # (later) re-point to a previous image tag and redeploy
├── tests/                    # offline checks — prove a change works before tagging
│   ├── fixtures/sample-app/  # a trivial fixture image (never grows)
│   ├── build-push.test.sh    # mirrors build-push.yml against a local registry
│   └── run.sh                # actionlint + build-push test; exit 0 = safe to tag
└── README.md
```

Build this incrementally. An empty repo with just this README is the correct Step 1.

---

## Reusable workflows available

### `build-push.yml`
Builds a Docker image from the caller's repo and pushes it to GHCR, tagged
`:<git-sha>` and `:latest`. Inputs: `image-name`, `context`, `dockerfile`, `build-args`.

### `resolve-env.yml`
Reads **per-branch environment** variables and returns them as JSON. It exists because
a job that *calls* a reusable workflow can't declare `environment:` itself, so it can't
see environment-scoped vars. This job can (it sets `environment:` from an input), so it
fetches them and hands them back.

```yaml
jobs:
  resolve-env:
    uses: augustofaggion/augudo_infra/.github/workflows/resolve-env.yml@v0
    with:
      environment: ${{ github.ref_name }}   # 'main', 'develop', … auto per branch
      vars: |
        NEXT_PUBLIC_API_URL

  build-frontend:
    needs: [resolve-env]
    uses: augustofaggion/augudo_infra/.github/workflows/build-push.yml@v0
    permissions: { contents: read, packages: write }
    with:
      image-name: my-frontend
      context: ./frontend
      build-args: |
        NEXT_PUBLIC_API_URL=${{ fromJSON(needs.resolve-env.outputs.values).NEXT_PUBLIC_API_URL }}
```

**Vars only, never secrets** — job outputs aren't a safe channel for secrets. Read
environment secrets directly inside a normal job (`steps:` + `environment:`), or pass
them to a reusable workflow through its own `secrets:` block.

### `deploy-vps.yml`
Deploys a compose stack to a host over Tailscale by running `scripts/deploy.sh`. The job
runs **inside the caller's GitHub Environment** (from the `environment` input), so it can
read that environment's **per-branch** secrets — a plain `uses:` caller job can't. It then
joins the tailnet, configures SSH, logs the host into GHCR, validates & writes the `.env`,
and pulls & restarts on the pinned tag. Inputs: `path`, `tag`, `compose-file`,
`environment`, `env-required` (optional). The caller passes `secrets: inherit`; connection
values come from these **conventional** secret names in that environment: `VPS_HOST`,
`VPS_USER`, `VPS_SSH_KEY`, `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET`, `GHCR_TOKEN` (optional),
`ENV_FILE` (optional — full `.env` contents).

```yaml
  deploy:
    needs: [build-backend, build-frontend]
    uses: augustofaggion/augudo_infra/.github/workflows/deploy-vps.yml@v0
    with:
      path: /opt/augudo-blog
      tag: v${{ github.run_number }}        # visible, auto-incrementing version
      compose-file: deploy/compose.prod.yml
      environment: ${{ github.ref_name }}   # per-branch GitHub Environment
      env-required: deploy/.env.example
    secrets: inherit
```

The deploy pins `--tag`, so the compose uses `image: …:${IMAGE_TAG}`. Using
`v${{ github.run_number }}` gives an **auto-incrementing version** you can see in Portainer
(`:v7`, next deploy `:v8`), and a **rollback** is the same workflow run with an older tag.

**`.env` validation (catch a forgotten key):** pass `env-required: deploy/.env.example`
(a committed keys-only file). Before deploying, `deploy-vps.yml` runs `check-env.sh` to
confirm the `ENV_FILE` secret has every required key with a non-empty value — printing
**key names only, never values** — and fails the deploy if any are missing. So a typo or a
forgotten line in the pasted `ENV_FILE` is caught in CI instead of crashing the app on the box.

---

## Roadmap (do these in order — one concept per step)

Each step teaches one idea and is small enough to finish in a sitting. Nothing touches
the live blog until Step 7.

### Step 1 — Repo basics
- Create the empty `augudo-infra` repo (private), add this README, push to `main`.
- **Learn:** repo init, first commit, `main` branch.

### Step 2 — git tags
- Tag the current commit by hand: `git tag v0.1.0 && git push origin v0.1.0`.
- Inspect it: `git show v0.1.0`, `git tag`, compare with a branch.
- **Learn:** a *tag* is a frozen, named pointer at one commit (it never moves);
  a *branch* moves as you commit. This is why we'll pin workflow imports to a tag.

### Step 3 — GitHub Releases
- On github.com, turn tag `v0.1.0` into a Release with short notes.
- **Learn:** a Release is GitHub wrapping a tag with notes/artifacts. Tag = the git
  object; Release = the GitHub presentation layer on top of it.

### Step 4 — a reusable workflow (no consumer yet)
- Add `.github/workflows/build-push.yml` with `on: workflow_call` and inputs like
  `image-name`, `context`, `dockerfile`. It builds and pushes to GHCR.
- **Learn:** `workflow_call` makes a workflow importable; `inputs:` and `secrets:` are
  its parameters.

### Step 5 — call it from a throwaway test
- In a scratch workflow (or a test repo), call:
  `uses: augustofaggion/augudo-infra/.github/workflows/build-push.yml@v0.1.0`.
- **Learn:** how one repo invokes another's workflow, and `secrets: inherit`.

### Step 6 — version bump discipline
- Change the reusable workflow, commit, tag `v0.2.0`, cut a Release.
- **Learn:** why consumers pin to `@v0.1.0` / `@v1` instead of `@main` — a bad push to
  `main` would instantly break every consumer; a tag freezes a known-good version.

### Step 7 — wire the real blog repo
- Extract the current heredoc from the blog's `deploy.yml` into `scripts/deploy.sh` here,
  commit a `deploy/compose.prod.yml` in the blog repo, and switch the blog's workflow to
  **call** `build-push.yml` + `deploy-vps.yml` from this repo, pinned to a tag.
- Switch image tags from `:latest` to **git-SHA tags** so rollback becomes real.
- **Learn:** the full cross-repo CI/CD loop, and how rollback works once images are
  uniquely tagged.

### Out of scope for now (later stages — don't start these yet)
- Staging environment (`compose.staging.yml`, a `staging` GitHub environment)
- Infrastructure as code (Ansible for the VPS, Terraform for the droplet + DNS)
- Observability (healthchecks, post-deploy smoke tests, uptime monitoring)
- A local `Makefile` command surface (`make deploy/logs/rollback`)

---

## Current blog deploy setup (context for Step 7)

The existing pipeline in `augudo_blog_v2/.github/workflows/deploy.yml`:

- **Stages:** `test` (Django tests) → `build-and-push` (backend + frontend images to
  `ghcr.io/augustofaggion/augudo-blog-*:latest`) → `deploy` (Tailscale + SSH to the VPS).
- **Access:** the runner joins the Tailscale tailnet (`tailscale/github-action`) and then
  SSHes to the VPS (`appleboy/ssh-action`) — SSH is not exposed publicly.
- **On the box:** `/opt/augudo-blog/` holds a generated `docker-compose.yml` and `.env`;
  deploy does `docker compose pull && up -d && image prune`.
- **Secrets/vars:** stored in a GitHub `main` environment (VPS_HOST, VPS_USER,
  VPS_SSH_KEY, DJANGO_SECRET_KEY, DATABASE_URL, Cloudinary, Resend, etc.).

Known clean-ups to fold into Step 7:
- Drop the `Debug secrets` step.
- Stop passing the GHCR token on the `docker login` command line (it can leak via the
  process list); use `--password-stdin`.
- Commit the compose file instead of generating it from a heredoc.

---

## Testing locally

The whole point of this repo being a "lab" is that you can prove a change works on
your laptop **before** tagging it and before any app imports it — no GitHub, no
GHCR, no live VPS.

```bash
make test
```

(or `./tests/run.sh` directly). Run `make` on its own to see all commands.
Exit `0` = safe to commit and tag. It runs two checks:

- **actionlint** — the workflow YAML is still valid (via the `rhysd/actionlint`
  Docker image, so nothing needs installing).
- **build-push behavior** — builds a trivial fixture image and pushes it to a
  throwaway local `registry:2` on `localhost:5001`, then verifies both tags
  (`:<sha>` and `:latest`) landed and the image runs. This mirrors
  `build-push.yml` exactly; only GHCR auth and GitHub's build cache are left
  untested (both are environment-specific). See [`tests/README.md`](tests/README.md).

Requires Docker Desktop running. The registry and images are cleaned up automatically.

## Releasing a version

Consumers pin to a tag (`@v0.2.0`), so cutting a new version = creating and pushing
a git tag. Do it with one command:

```bash
make release VERSION=v0.2.0
```

Before it tags anything, `make release` runs four safety checks and **stops if any fail**:

1. `VERSION` is set and looks like `vX.Y.Z`.
2. The working tree is clean — a tag must point at committed code.
3. That tag doesn't already exist (won't clobber an existing release).
4. `make test` passes — **a tag must point at green code.**

Only then does it create an annotated tag and `git push origin <tag>`. That push is
the one outward action, and you run it deliberately.

**Typical flow:**

```bash
git add -A && git commit -m "describe the change"
```

```bash
make release VERSION=v0.2.0
```

List what's already released:

```bash
make tags
```

Optionally turn the tag into a GitHub Release (notes/artifacts on top of the tag):

```bash
gh release create v0.2.0 --generate-notes
```

**Version bumps:** patch (`v0.1.0 → v0.1.1`) for fixes, minor (`v0.2.0`) for new
inputs/features, major for breaking changes to a workflow's inputs. Consumers stay on
their pinned tag until they choose to bump — so a release can never break them by surprise.

> Note: `v0.1.0` predates this test harness (it points at the first commit). `v0.2.0`
> will be the first tag that includes `tests/` and the `Makefile`.

## Conventions

- **Version everything that's imported.** Consumers pin to a tag (`@v0.1.0`), never `@main`.
- **Secrets never live in this repo.** They live in GitHub Actions secrets/environments.
  This repo only references them by name.
- **Scripts must be runnable by hand**, not only inside Actions — that's the whole point.
- **Smallest reversible step first.** The live site stays deployable at every step.

