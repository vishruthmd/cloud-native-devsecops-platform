# Milestone 3 — GitHub Actions CI Execution Plan

Status: **complete — validated end-to-end** (2026-12-09)

Goal: add a trustworthy GitHub Actions delivery pipeline around the validated
application. Pull requests must get meaningful validation, tests, production
builds, container builds, and security scans. A trusted merge to `main` must
build and publish immutable, traceable frontend and backend images to GHCR.

Exit criteria (PRD Milestone 3 / FR-03 / FR-04 / FR-05):

- A pull request runs backend lint/tests, PostgreSQL migration/integration
  checks, frontend lint/tests/build, Docker image builds, and Trivy scans.
- A failed check fails the workflow and can be made a required status check.
- A push to `main` publishes frontend and backend images to GHCR tagged with the
  full commit SHA.
- Images are scanned with Trivy before they are published.
- Pull requests and untrusted events cannot publish images or receive registry
  credentials.
- Workflows use pinned action versions and least-privilege permissions.
- The Trivy severity policy and any exceptions are documented.
- Repository settings needed for the pipeline (permissions, branch protection,
  package visibility) are documented.

## 1. Scope and non-goals

In scope:

- `.github/workflows/ci.yaml` for PR and `main` validation.
- `.github/workflows/security-scan.yaml` for Trivy filesystem/config scans.
- `.github/workflows/build-publish.yaml` for trusted image publishing.
- Multi-architecture image builds for Linux amd64 and macOS Apple Silicon
  (arm64), using Docker Buildx and **native GitHub arm64 runners** (no QEMU).
- Immutable `sha-<full-commit>` image tags and OCI labels.
- Trivy gates for HIGH/CRITICAL findings with a documented policy.
- A guarded GitOps image-tag update job that activates once the Helm chart
  exists in Milestone 4.
- CI/CD and security documentation, README status updates, and implementation
  plan updates.
- Local validation tooling and a remote validation checklist.

Out of scope for M3:

- Helm chart authoring, Minikube installation, Argo CD, Prometheus, and Grafana
  (M4–M6).
- Application feature changes. If a scan or build finding requires a small
  Dockerfile/configuration fix, it will be isolated and documented.
- Signing images with cosign/Sigstore, SBOM attestations, and admission policy
  (optional hardening after the core project works).
- Paid runners, paid registry features, and cloud infrastructure.
- Automatic dependency updates (Dependabot/Renovate) — optional follow-up in
  M7 unless requested.

## 1.1 Review corrections applied (2026-12-09)

- All publish/merge/update jobs require `github.ref == 'refs/heads/main'` so a
  manual dispatch from a non-default branch cannot publish images.
- The merge job uses deterministic per-platform tags
  (`sha-<sha>-amd64`, `sha-<sha>-arm64`) and does not require
  `actions/download-artifact` or any artifact handoff.
- Docker GHA cache must export with
  `cache-to: type=gha,mode=max,scope=...`; `cache-from` alone does nothing and
  would leave every run cold.
- Pin updates as of this review: `astral-sh/setup-uv` v10.4.2,
  `actions/setup-node` v7.2.0, `github/codeql-action` v4.39.6, and Trivy
  binary/container v0.77.0.
- FR-05's “deployment configuration references the published image” is only
  fully satisfied in M4 when the Helm chart exists. M3 publishes the images and
  keeps the guarded, dormant `update-gitops` job that will satisfy it.

## 2. Current state and assumptions

- Milestones 1–2 are complete and validated on `main`.
- The repository is `vishruthmd/cloud-native-devsecops-platform`. It is already
  public; no visibility flip is needed during M3. Public visibility is the
  baseline for the rest of this plan.
- The default branch is `main`; the remote is configured over SSH.
- Host tooling: Docker Engine 29.10.0, Compose v5.8.0, and Buildx v0.39.1 are
  installed locally. Buildx currently reports only `linux/amd64` platforms
  locally; arm64 is built and scanned natively on `ubuntu-24.04-arm`, so no
  QEMU emulation is required.
- Public repositories get free, unlimited standard GitHub-hosted runners,
  including 4 vCPU `ubuntu-24.04-arm` runners. This removes Actions-minute
  billing and the private-repo 2 vCPU constraint. The workflows still use
  concurrency cancellation and caches because they keep feedback fast.
- GitHub code scanning is free for public repositories. The filesystem scan can
  therefore upload SARIF to the Security tab with `security-events: write`.
  SARIF is also kept as a workflow artifact so results are inspectable from the
  run page and from fork PRs, where the token is read-only.
- GHCR packages published by a workflow with `GITHUB_TOKEN` inherit the
  visibility and permissions of the repository. Since the repository is already
  public, the `backend` and `frontend` packages will be public and anonymously
  pullable, so the M4 cluster needs no image-pull secret. Package settings will
  be verified after the first publish.
- The git history was re-checked on 2026-12-09 and contains no real
  credentials; only `.env.example` placeholders and local-only values are
  present.
- Backend: `uv` + committed `uv.lock`; 14 pytest tests; ruff lint/format.
- Frontend: Node 24 via `.nvmrc`; oxlint; 4 Vitest tests; production build.
  Node 24.22.3 is installed via nvm, but the default shell may resolve Node 20,
  so local validation must run `nvm use 24` first.
- Compose: frontend/backend/migrate/PostgreSQL with health checks; the shared
  `scripts/smoke-api.sh` validates full CRUD.
- At planning time no `.github/` directory existed; this milestone adds the
  workflows. Local tooling is mixed: `actionlint`
  1.7.12 is available at `/tmp/opencode/bin/actionlint`; Python 3 with PyYAML
  6.0.1 is available for YAML parsing; `gh`, `trivy`, and `yq` are not
  installed. Trivy runs through Docker (`aquasec/trivy:0.77.0`), and `yq`
  behavior is exercised only in CI.
- No repository secrets are required for M3. GHCR publishing uses the built-in
  `GITHUB_TOKEN`.
- The Helm chart does not exist until M4. The GitOps update job is therefore
  implemented behind a file-existence guard and will be exercised in M4.

## 3. Target CI/CD topology

```text
Pull request
    │
    ├─ ci.yaml
    │   ├─ backend: uv sync --frozen, ruff, pytest
    │   ├─ backend-postgres: PostgreSQL 17 service, alembic upgrade/check,
    │   │                    start API, scripts/smoke-api.sh
    │   ├─ frontend: npm ci, oxlint, vitest, production build
    │   ├─ docker-build-scan (matrix: backend/frontend)
    │   │   └─ build linux/amd64 image → Trivy image scan (no push)
    │   └─ compose-config: docker compose config --quiet
    │
    └─ security-scan.yaml
        └─ trivy-fs: vuln + secret + misconfig, HIGH/CRITICAL gate,
                     SARIF to code scanning + run artifact

Push to main
    │
    ├─ ci.yaml (fast jobs; image build/scan skipped on main)
    ├─ security-scan.yaml (filesystem/config scan)
    └─ build-publish.yaml
        ├─ preflight: detect helm/task-board/values.yaml
        ├─ publish (matrix: backend/frontend × amd64/arm64)
        │   ├─ amd64 job on ubuntu-24.04
        │   ├─ arm64 job on ubuntu-24.04-arm
        │   ├─ build the platform image natively
        │   ├─ Trivy image scan (HIGH/CRITICAL gate)
        │   └─ push per-platform tag sha-<full SHA>-<arch>
        ├─ merge (matrix: backend/frontend)
        │   └─ combine platform images into multi-arch sha-<full SHA>
        └─ update-gitops (guarded)
            └─ yq update Helm values → bot commit [skip ci]
```

Workflow boundaries:

| Workflow | Trigger | Can publish? | Token needs |
|---|---|---|---|
| `ci.yaml` | `pull_request`, push `main`, manual | No | `contents: read` |
| `security-scan.yaml` | `pull_request`, push `main`, weekly schedule, manual | No | `contents: read`, `security-events: write` |
| `build-publish.yaml` | push `main`, manual (main ref only) | Yes | `contents: read`, `packages: write`; `contents: write` only for the guarded GitOps job |

## 4. Workflow design

### 4.1 `ci.yaml`

Triggers:

```yaml
on:
  pull_request:
  push:
    branches: [main]
  workflow_dispatch:
```

Top-level permissions: `contents: read`.

Concurrency:

- Group per workflow + PR number/ref.
- `cancel-in-progress: true` for pull requests so superseded commits stop
  consuming runners.
- Do not cancel a `main` validation run unnecessarily.

Jobs:

1. **`backend`** — `ubuntu-24.04`
   - `actions/checkout` (pinned).
   - `astral-sh/setup-uv` v10.4.2 pinned, installing uv `0.13.7` (matches the
     Dockerfile), with caching keyed on `application/backend/uv.lock`.
   - `uv sync --frozen`.
   - `uv run ruff check .`.
   - `uv run ruff format --check .`.
   - `uv run pytest`.
   - `timeout-minutes: 15`.

2. **`backend-postgres`** — `ubuntu-24.04`
   - PostgreSQL service: `postgres:17.8-alpine3.23` with `pg_isready` health
     check, user/db `taskboard`, mapped to `localhost:5432`.
   - `DATABASE_URL=postgresql+psycopg://taskboard:taskboard@localhost:5432/taskboard`.
   - `uv sync --frozen`.
   - `uv run alembic upgrade head` — proves the migration applies to the real
     database.
   - `uv run alembic check` — detects model/migration drift.
   - Start Uvicorn on `127.0.0.1:8000`, poll `/api/health/ready` for up to 30
     seconds.
   - `./scripts/smoke-api.sh http://127.0.0.1:8000/api` — full CRUD against
     PostgreSQL through the API, reusing the M2 smoke script.
   - On failure, print the captured API log.
   - `timeout-minutes: 15`.

3. **`frontend`** — `ubuntu-24.04`
   - `actions/setup-node` v7.2.0 pinned, `node-version-file:
     application/frontend/.nvmrc`, npm cache keyed on
     `application/frontend/package-lock.json`.
   - `npm ci`.
   - `npm run lint`.
   - `npm test`.
   - `npm run build`.
   - `timeout-minutes: 15`.

4. **`docker-build-scan`** — matrix `backend`, `frontend`; `ubuntu-24.04`
   - Runs on pull requests and manual dispatches. On `main`, publishing covers
     the image build/scan, so this job is skipped to avoid duplicate work.
   - `docker/setup-buildx-action` pinned.
   - `docker/build-push-action` with `push: false`, `load: true`,
     `platforms: linux/amd64`, local tag
     `task-board-<component>:pr-<sha>`,
     `cache-from: type=gha,scope=<component>-pr-amd64`, and
     `cache-to: type=gha,mode=max,scope=<component>-pr-amd64`.
   - Trivy image scan with the same severity policy as publishing.
   - `fail-fast: false` so both components report.
   - `timeout-minutes: 30`.

5. **`compose-config`** — `ubuntu-24.04`
   - `docker compose -f docker/compose.yaml config --quiet`.
   - `timeout-minutes: 5`.

Required-check candidates for branch protection:

- `backend`
- `backend-postgres`
- `frontend`
- `docker-build-scan (backend)`
- `docker-build-scan (frontend)`
- `compose-config`
- `trivy-fs` (from `security-scan.yaml`)

### 4.2 `security-scan.yaml`

Triggers:

```yaml
on:
  pull_request:
  push:
    branches: [main]
  schedule:
    - cron: "17 5 * * 1"   # weekly, catches newly disclosed CVEs
  workflow_dispatch:
```

Permissions: `contents: read` and `security-events: write`. Code scanning is
free for public repositories; `security-events: write` is scoped to this
workflow only and is not granted to the PR/build workflows.

Job `trivy-fs` — `ubuntu-24.04`:

- `actions/checkout` pinned.
- Blocking table scan:
  - `scan-type: fs`
  - `scanners: vuln,secret,misconfig`
  - `severity: HIGH,CRITICAL`
  - `ignore-unfixed: true`
  - `exit-code: "1"`
  - `format: table`
  - `version: v0.77.0` (pin the Trivy binary; the action wrapper is also
    pinned by commit SHA)
  - `skip-dirs: .git,node_modules,application/frontend/node_modules,application/backend/.venv,application/frontend/dist`
- SARIF report step (`if: always()`, `exit-code: "0"`, `format: sarif`,
  `output: trivy-fs.sarif`).
- `github/codeql-action/upload-sarif` v4.39.6 pinned, uploading
  `trivy-fs.sarif` to the Security tab:
  - Guard with
    `if: always() && (github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository)`.
    Fork PRs get a read-only token, so they skip the upload instead of failing.
  - Use a fixed `category: trivy-fs` so re-runs replace rather than duplicate
    results.
- `actions/upload-artifact` pinned, uploading `trivy-fs.sarif` and the table
  output with a short retention period (for example 14 days).
  - This keeps the report attached to the run even when code scanning is
    unavailable, and gives fork PRs a downloadable result.
- `timeout-minutes: 15`.

### 4.3 `build-publish.yaml`

Triggers:

```yaml
on:
  push:
    branches: [main]
    paths-ignore:
      - "helm/**"
      - "argocd/**"
      - "docs/**"
      - "**/*.md"
  workflow_dispatch:
```

Top-level permissions: `contents: read`.

Concurrency: group per `main`, `cancel-in-progress: false`. Publishing should
not be interrupted mid-push.

All actions use the commit-SHA pins in §10 (updated 2026-12-09), Trivy is
pinned to v0.77.0, and `actions/download-artifact` is intentionally not used.

Jobs:

1. **`preflight`** — `ubuntu-24.04`
   - `if: github.ref == 'refs/heads/main'`.
   - Checkout.
   - Set output `chart_exists=true` when `helm/task-board/values.yaml` exists.
   - This keeps the GitOps update job inactive until M4.

2. **`publish`** — matrix `backend`/`frontend` × `amd64`/`arm64`
   - `if: github.ref == 'refs/heads/main'`.
   - `ubuntu-24.04` for amd64, `ubuntu-24.04-arm` for arm64. Both are native
     builds; no QEMU emulation.
   - Job permissions: `contents: read`, `packages: write`.
   - `docker/setup-buildx-action` v4.4.1 pinned.
   - Lowercase the image base:
     `ghcr.io/<owner>/<repo>/<component>`.
   - `docker/login-action` v4.8.0 to `ghcr.io` with `github.actor` and
     `GITHUB_TOKEN`.
   - `docker/metadata-action` v6.2.0 pinned for OCI labels and the
     per-platform tag:
     - per-platform tag: `sha-<40-char SHA>-<arch>`.
     - labels: standard OCI labels plus component title/description.
     - no `latest` tag.
     - the merge job creates the final `sha-<sha>` manifest tag.
   - Build the platform image with `push: false`, `load: true`, tagging it
     `ghcr.io/<owner>/<repo>/<component>:sha-<sha>-<arch>`, build args
     `GIT_SHA=<sha>`, `APP_VERSION=0.1.0`,
     `cache-from: type=gha,scope=<component>-<arch>`, and
     `cache-to: type=gha,mode=max,scope=<component>-<arch>`.
   - Trivy image scan of the loaded local image with the M3 severity policy
     (`aquasecurity/trivy-action` v0.36.0 pinned, `version: v0.77.0`). Each
     architecture is scanned natively.
   - Push the scanned per-platform tag only after the scan passes. The tag is
     deterministic from the commit SHA and matrix `arch`, so the merge job can
     reference it directly.
   - `fail-fast: false`.
   - `timeout-minutes: 30`.

3. **`merge`** — matrix `backend`, `frontend`; `ubuntu-24.04`
   - `if: github.ref == 'refs/heads/main'`.
   - `needs: publish`.
   - Job permissions: `contents: read`, `packages: write`.
   - `docker/setup-buildx-action` v4.4.1 and `docker/login-action` v4.8.0
     pinned.
   - No artifact download and no `actions/download-artifact` dependency: the
     per-platform tags are deterministic
     (`ghcr.io/<owner>/<repo>/<component>:sha-<sha>-amd64` and
     `...:sha-<sha>-arm64`).
   - `docker buildx imagetools create` combines
     `sha-<sha>-amd64` and `sha-<sha>-arm64` into the multi-arch
     `sha-<sha>` tag.
   - Verify the result with `docker buildx imagetools inspect`.
   - `timeout-minutes: 10`.

4. **`update-gitops`** — `ubuntu-24.04`
   - `needs: [merge, preflight]`.
   - `if:` requires `github.ref == 'refs/heads/main'` and
     `needs.preflight.outputs.chart_exists == 'true'`.
   - Job permissions: `contents: write`.
   - Checkout.
   - `mikefarah/yq` v4.54.3 action pinned, running:
     ```text
     yq -i '.backend.image.tag = "sha-<sha>" |
            .frontend.image.tag = "sha-<sha>"' helm/task-board/values.yaml
     ```
   - If `git diff` is empty, exit successfully without a commit.
   - Otherwise commit as `github-actions[bot]` with a message ending in
     `[skip ci]`, and push to `main`.
   - The job is skipped in M3 because the chart does not exist yet. It is
     implemented now so M4 only needs to honor the values contract
     (`backend.image.tag`, `frontend.image.tag`).

## 5. Image publishing and tagging

- Registry: `ghcr.io/<owner>/<repo>/<component>`.
- Components: `backend`, `frontend`.
- Final tag: `sha-<full 40-character commit SHA>`.
- Per-platform tags: `sha-<full SHA>-amd64` and `sha-<full SHA>-arm64`.
  These are intermediate, immutable artifacts used to assemble the final
  multi-arch manifest. They can be kept for debugging or cleaned up later.
- `latest` is never produced and never deployed.
- `org.opencontainers.image.revision` and
  `org.opencontainers.image.version` labels carry traceability.
- Platforms: `linux/amd64` and `linux/arm64`.
- Each platform is built and scanned natively on its own runner before any
  push. The final multi-arch manifest is created only after both platform scans
  pass.
- The final `sha-<sha>` tag is a manifest list containing both platform images,
  so Docker selects the right architecture automatically on Linux and Apple
  Silicon.
- Pull requests never log in to GHCR and never push. Manual `workflow_dispatch`
  runs are main-only: every publish/merge/update job requires
  `github.ref == 'refs/heads/main'`, so dispatching from a feature branch cannot
  publish an image.
- Because the repository is public, GHCR packages published by the workflow
  inherit public visibility. `docker pull` and Minikube can pull them
  anonymously, so M4 needs no Kubernetes image-pull secret.
- After the first publish, verify the package settings show inherited access
  from the source repository and `public` visibility. If an organization policy
  disables inheritance, set both packages to public manually once.
- Fallback only if the repository ever returns to private: M4 would create a
  Kubernetes image-pull secret from a fine-grained token with `read:packages`
  (or a classic PAT with `read:packages`) and reference it in the chart. The
  token would be stored as a Kubernetes Secret and never committed.
- No repository secret is required for M3 publishing. `GITHUB_TOKEN` with
  `packages: write` is enough.

## 6. Trivy security policy

Documented in `docs/security.md`:

- Blocking threshold: `HIGH` and `CRITICAL`.
- `--ignore-unfixed` is enabled so the gate focuses on vulnerabilities that can
  actually be remediated. This is an explicit policy, not a claim that images
  are vulnerability-free.
- Secret scanning: any detected secret fails the scan. Demo placeholders in
  `.env.example` are not secrets; false positives must be handled with a scoped,
  commented ignore.
- Misconfiguration scanning: HIGH/CRITICAL findings block the pipeline. Fix
  Dockerfile/Compose findings where practical.
- Exceptions:
  - Prefer fixing the finding.
  - If an exception is unavoidable, add a scoped `.trivyignore` entry with a
    comment explaining the reason, owner, and review date.
  - Do not add blanket ignores.
- Scans do not guarantee an artifact is vulnerability-free. Documentation will
  say so explicitly.
- Scan scope in M3:
  - `trivy fs`: source, lockfiles, Dockerfiles, Compose, and config.
  - `trivy image`: final runtime images for both `linux/amd64` and
    `linux/arm64` before push.
- SARIF from the filesystem scan is uploaded to GitHub code scanning
  (Security → Code scanning) and also kept as a workflow artifact. Code
  scanning is free for public repositories. The blocking table output remains
  the release gate; SARIF is for triage and history.
- Fork PRs skip the SARIF upload because their token is read-only, but they
  still run the blocking table scan and produce the artifact.

## 7. GitOps update and loop prevention

The image-tag update is part of M3's design but cannot run until M4 creates the
Helm chart. Three independent loop-prevention measures are used:

1. `build-publish.yaml` ignores commits that only touch `helm/**`, `argocd/**`,
   `docs/**`, or Markdown files.
2. The bot commit message ends in `[skip ci]`.
3. The commit is pushed with `GITHUB_TOKEN`, and GitHub does not trigger new
   workflow runs for pushes made with that token.

The `update-gitops` job also exits without a commit when the values already
contain the target tag.

Branch protection can block bot pushes to `main`. M3 does not require the bot
push because the chart is absent. In M4, choose one of:

- allow `github-actions[bot]` to bypass the required-PR rule for this path, or
- have the bot open a pull request, or
- use a fine-grained `GITOPS_TOKEN` with `contents: write`.

The first option is preferred for a solo course project; it will be documented
and reviewed in M4.

## 8. Repository settings and secrets

Document in `docs/ci-cd.md` and apply in GitHub settings:

- **Repository visibility**
  - The repository is already public; no visibility change is required in M3.
  - The git history was re-checked on 2026-12-09 and contains no real
    credentials.
  - Public visibility is what makes runners, code scanning, and anonymous GHCR
    pulls free.
- **Actions → General**
  - Workflow permissions: read repository contents by default.
  - The workflows grant write permissions only where needed.
  - Allow GitHub Actions to run the pinned actions used here.
- **Billing**
  - Standard GitHub-hosted runners are free and unlimited for public
    repositories, including 4 vCPU `ubuntu-24.04-arm` runners. No Actions
    spending limit is needed once the repository is public.
  - The workflow still uses concurrency cancellation, dependency caches, and
    GHA Docker layer caches to keep runs fast.
- **Branch protection for `main`**
  - Require a pull request before merging.
  - Require the M3 status checks listed in §4.1.
  - Require branches to be up to date before merging.
  - Disallow force pushes and deletions.
  - Applied on 2026-12-09: `main` is protected and the seven required checks are
    registered with enforcement level `everyone`.
- **Packages**
  - GHCR packages published by the workflow inherit the public repository's
    visibility, so they are anonymously pullable.
  - Verify inherited access and public visibility in each package's settings
    after the first publish.
  - Link each package to the repository so its source and README are visible.
- **Secrets**
  - None required for M3.
  - Do not add Docker Hub, GHCR, or cloud credentials.
  - No image-pull secret is planned for M4 because the packages are public.
    Add one only if the repository returns to private.
  - Optional `GITOPS_TOKEN` only if M4 branch protection blocks the bot push.

## 9. File map

| Path | Action | Purpose |
|---|---|---|
| `.github/workflows/ci.yaml` | add | PR/main lint, tests, PostgreSQL integration, frontend build, Docker build/scan, Compose validation |
| `.github/workflows/security-scan.yaml` | add | Trivy filesystem/config scan, weekly schedule, SARIF artifact |
| `.github/workflows/build-publish.yaml` | add | main-only multi-arch build, Trivy image gate, GHCR publish, guarded Helm values update |
| `docs/ci-cd.md` | add | Workflow map, permissions, branch protection, GHCR, local validation, troubleshooting |
| `docs/security.md` | add | Trivy scope, severity policy, exception process, secret handling |
| `README.md` | update | Status table, workflow badges, CI/CD section, docs links |
| `docs/architecture.md` | update | Delivery design, workflow names, image tags, multi-arch, scan gates |
| `docs/implementation-plan.md` | update | M3 status, decisions D21+, validation record |
| `docs/setup-linux.md` | update | Note that CI is GitHub-hosted; local CI/scan validation commands |
| `docs/setup-macos.md` | update | Same; multi-arch image note |
| `application/backend/Dockerfile` | update | Apply Debian security updates in the runtime stage; re-scan |
| `application/frontend/Dockerfile` | update | Apply Alpine security updates in the runtime stage; re-scan |
| `Makefile` | update | `ci-lint` and `scan-fs` local parity targets |
| `.trivyignore` | add only if justified | Scoped, commented exceptions |
| `.github/dependabot.yml` | defer to M7 | Keep pinned actions/base images current |

Application source and Compose behavior are unchanged. The backend and frontend
Dockerfiles receive one small hardening change: distro security updates are
applied in the runtime stage so the image scans do not fail on fixable base
image CVEs. Trivy re-scans every built image; no finding is suppressed by the
change.

## 10. Action and tool pinning

All actions are pinned by full commit SHA with a version comment. Versions were
re-checked against GitHub releases on 2026-12-09.

| Action / tool | Version | Pinned commit |
|---|---|---|
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `astral-sh/setup-uv` | v10.4.2 | `36300bab3f61b84e19f32b6bd26b7897f3c7e951` |
| `actions/setup-node` | v7.2.0 | `8fccf151e3ba8038c300f83b40c8fd1e94f9c5ce` |
| `docker/setup-buildx-action` | v4.4.1 | `f87e5991a6d7451dcb8d9637bfbc97413f497069` |
| `docker/login-action` | v4.8.0 | `8aa5831fb8d48d8f76594c7ddde61ae58019f550` |
| `docker/build-push-action` | v7.4.0 | `c3c9e263c25d99ce0380d002d59b67737d91b0dc` |
| `docker/metadata-action` | v6.2.0 | `dc802804100637a589fabce1cb79ff13a1411302` |
| `aquasecurity/trivy-action` | v0.36.0 | `ed142fd0673e97e23eac54620cfb913e5ce36c25` |
| `actions/upload-artifact` | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |
| `github/codeql-action/upload-sarif` | v4.39.6 | `819595899d1cfe1cc8699600736abce75d59edb3` |
| `mikefarah/yq` | v4.54.3 | `f2944b823f84906a127dbd29e4c2a3e60c4e550e` |
| Trivy binary (via action) | v0.77.0 | `version: v0.77.0` |
| Trivy container (local scans) | v0.77.0 | `aquasec/trivy:0.77.0` |
| `actionlint` (local validation) | v1.7.12 | available at `/tmp/opencode/bin/actionlint` |

Runtime pins:

- `uv` 0.13.7 in CI, matching `application/backend/Dockerfile`.
- Node 24 from `application/frontend/.nvmrc`.
- Python 3.12 from `application/backend/.python-version`.
- PostgreSQL `17.8-alpine3.23`, matching Compose.
- Runner images `ubuntu-24.04` (amd64) and `ubuntu-24.04-arm` (arm64) for
  reproducible, native builds.

## 11. Work breakdown and order

### M3.0 — Preflight and decisions

- Re-check action releases/SHAs and GHCR naming.
- Confirm the owner decisions in §14.
- Confirm the repository is public and that the 2026-12-09 history check found
  no real credentials.
- Confirm GitHub repository access for pushing a validation branch/PR.

### M3.1 — `ci.yaml`

- Add backend, backend-postgres, frontend, docker-build-scan, and
  compose-config jobs.
- Pin actions, set permissions, concurrency, and timeouts.
- Validate with `actionlint`.

### M3.2 — `security-scan.yaml`

- Add the blocking Trivy filesystem/config scan and SARIF upload.
- Run the scan locally and triage findings.
- Fix real findings or add scoped, documented exceptions.
- Write `docs/security.md`.

### M3.3 — `build-publish.yaml`

- Add preflight, native amd64/arm64 publish matrix, GHCR login, metadata
  labels, per-platform scans, manifest merge, and the guarded GitOps update.
- Add loop-prevention measures.
- Write `docs/ci-cd.md`.

### M3.4 — Documentation and repository settings

- Update README status/badges, architecture, setup docs, and
  `docs/implementation-plan.md`.
- Document and, where the owner permits, apply branch protection and package
  visibility settings.
- Add `make ci-lint` and `make scan-fs` local parity targets.

### M3.5 — Local validation

- Run `actionlint` and YAML parsing on all workflows.
- Run `docker compose config --quiet`.
- Run the Trivy filesystem scan and triage findings.
- Build both images locally and run Trivy image scans.
- Re-run the existing backend/frontend lint, tests, and builds.
- Record exact commands and results.

### M3.6 — Remote validation

- Push a `m3/github-actions-ci` branch.
- Open a pull request and observe every check.
- Verify that `build-publish` does **not** run on the PR and that no GHCR
  credentials are used.
- Merge (or fast-forward `main`) and observe `build-publish`.
- Verify:
  - both images exist in GHCR with `sha-<full SHA>` tags;
  - `docker manifest inspect` (or the anonymous GHCR manifest API) shows
    `linux/amd64` and `linux/arm64`;
  - the packages are publicly pullable with `docker logout ghcr.io` first;
  - the Trivy SARIF results appear under Security → Code scanning;
  - the image scan passed before the push;
  - `update-gitops` is skipped while the chart is absent.
- Optionally demonstrate a failing check on a throwaway PR (Demo A).
- Record evidence in `docs/implementation-plan.md`.

### M3.7 — Close M3

- Mark the M3 checklist complete.
- Update the status snapshot and decisions.
- Note what remains for M4: activate the GitOps update and decide bot-push
  branch protection.

## 12. Validation plan

### 12.1 Local static checks

```bash
# actionlint 1.7.12 is already available locally; no download needed.
/tmp/opencode/bin/actionlint

# PyYAML 6.0.1 is available in the local Python 3 environment.
python3 - <<'PY'
import glob
import yaml

for path in sorted(glob.glob(".github/workflows/*.yaml")):
    with open(path, encoding="utf-8") as handle:
        yaml.safe_load(handle)
    print("ok", path)
PY

docker compose -f docker/compose.yaml config --quiet
```

### 12.2 Local security scans

```bash
docker run --rm -v "$PWD":/src -w /src aquasec/trivy:0.77.0 \
  fs --scanners vuln,secret,misconfig --severity HIGH,CRITICAL \
  --ignore-unfixed \
  --skip-dirs .git \
  --skip-dirs node_modules \
  --skip-dirs application/frontend/node_modules \
  --skip-dirs application/backend/.venv \
  --skip-dirs application/frontend/dist \
  .

docker buildx build --platform linux/amd64 --load \
  -t task-board-backend:ci application/backend
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0 image \
  --severity HIGH,CRITICAL --ignore-unfixed task-board-backend:ci

docker buildx build --platform linux/amd64 --load \
  -t task-board-frontend:ci application/frontend
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0 image \
  --severity HIGH,CRITICAL --ignore-unfixed task-board-frontend:ci
```

Local validation covers amd64 only because the development host is amd64.
The arm64 build and scan run natively on `ubuntu-24.04-arm` during the main
publish workflow.

### 12.3 Local application regression

```bash
make lint
make test
nvm use 24
cd application/frontend && npm run build
```

### 12.4 Remote checks

```bash
# Public repository: Actions API needs no auth.
curl -sS \
  "https://api.github.com/repos/vishruthmd/cloud-native-devsecops-platform/actions/runs?per_page=10"

# After a main publish, verify the multi-arch manifest anonymously.
TOKEN="$(curl -sS \
  'https://ghcr.io/token?scope=repository:vishruthmd/cloud-native-devsecops-platform/backend:pull' \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')"
curl -sS -H "Authorization: Bearer $TOKEN" \
  -H 'Accept: application/vnd.oci.image.index.v1+json' \
  "https://ghcr.io/v2/vishruthmd/cloud-native-devsecops-platform/backend/manifests/sha-<full-sha>"

# Or, after logging out of GHCR locally:
docker logout ghcr.io
docker manifest inspect \
  ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend:sha-<full-sha>
```

### 12.5 Evidence to record

- Workflow run URLs and conclusions.
- `actionlint` output.
- Trivy summary counts and any documented exceptions.
- Image digests and manifest platform lists.
- Confirmation that PR runs did not push.
- Confirmation that no secrets are present in logs.
- Any deviations from this plan and why.

## 13. Risks and mitigations

| Risk | Mitigation |
|---|---|
| arm64 runner is unavailable or slower than expected | Public repositories get standard 4 vCPU `ubuntu-24.04-arm` runners; keep per-platform caches, `timeout-minutes: 30`, and a documented amd64-only fallback if the runner policy changes |
| Trivy HIGH/CRITICAL findings block the first CI run | Triage locally first, fix real findings, use `--ignore-unfixed`, and document scoped exceptions only when unavoidable |
| GHCR package visibility is not inherited | Verify package settings after the first publish and set both packages public manually if an organization policy disables inheritance |
| Fork PRs cannot upload SARIF | Guard the upload to pushes and same-repo PRs; keep the blocking table scan and the SARIF artifact |
| Bot commit triggers another build | `paths-ignore`, `[skip ci]`, and `GITHUB_TOKEN` push behavior; verify in M4 |
| Branch protection blocks bot push | Decide in M4: bot bypass, bot PR, or fine-grained `GITOPS_TOKEN` |
| Helm values shape differs from the yq expression | Define and test the `backend.image.tag` / `frontend.image.tag` contract in M4 |
| Action pinning drifts or a pinned SHA is wrong | Re-check releases immediately before writing; `actionlint`; record versions in docs |
| Workflow YAML syntax errors | `actionlint` plus GitHub's own validation on the validation PR |
| Public history exposes any committed secret | History was re-checked on 2026-12-09: no real credentials, only `.env.example` placeholders |
| `uv.lock` or `package-lock.json` drift | `uv sync --frozen` and `npm ci` fail the job on drift |
| Docker Hub rate limits | Base images are pinned and cached; no anonymous bulk pulls in workflows |
| Secrets leak into logs | No secrets are used in M3; Trivy secret scan; review workflow logs |

## 14. Decisions requiring owner approval

1. **Multi-architecture images — resolved: multi-arch now**
   - Build `linux/amd64` on `ubuntu-24.04` and `linux/arm64` on
     `ubuntu-24.04-arm`, scan each natively, then merge them into one
     `sha-<sha>` manifest.
   - This fits the owner's workflow: develop on x64 Linux, demo on an Apple
     Silicon Mac, and pull the same published tag on both.
   - No QEMU is needed, so the usual multi-arch slowdown does not apply.
   - Alternative if GitHub changes its public arm64 runner policy: amd64-only
     with a documented local arm64 build for the macOS demo.

2. **GitOps image-tag update in M3 — resolved: implement guarded now**
   - The guarded `update-gitops` job is included now and activates in M4 when
     `helm/task-board/values.yaml` exists.

3. **Trivy gate policy — resolved: fixable HIGH/CRITICAL**
   - Block fixable HIGH/CRITICAL findings with `--ignore-unfixed`; document the
     policy and require scoped exceptions.

4. **SARIF / GitHub code scanning — resolved: yes**
   - Upload the filesystem scan as SARIF to GitHub code scanning for pushes and
     same-repo PRs, in addition to the readable table output and a run artifact.
     Fork PRs skip the upload but still run the blocking scan.

5. **Branch protection and remote validation — complete**
   - `m3/github-actions-ci` was pushed over the SSH remote and monitored through
     the public Actions API.
   - The owner opened and merged PR #1 after all seven checks passed.
   - Branch protection was applied to `main` on 2026-12-09; the required checks
     are registered. The settings are documented in `docs/ci-cd.md`.
   - `gh` was not required for this flow.

6. **Local-parity Makefile targets — resolved: yes**
   - Add `make ci-lint` (pinned actionlint) and `make scan-fs` (Trivy via
     Docker) so the CI checks can be reproduced locally.

7. **Repository visibility — resolved: public (already done)**
   - The repository is already public. This gives free unlimited standard
     runners (including 4 vCPU arm64), free code scanning, and anonymously
     pullable GHCR packages.
   - Git history was re-checked on 2026-12-09 and contains no real credentials.
   - If the repository ever returns to private, the fallbacks are documented in
     §2, §5, and §8: SARIF stays an artifact only, and GHCR needs an image-pull
     secret in M4.

## 15. Definition of done

- [x] All three workflows exist, are pinned, and pass `actionlint`.
- [x] A pull request runs and passes backend, PostgreSQL, frontend, Docker
      build/scan, Compose, and Trivy filesystem checks (PR #1, 2026-12-09).
- [ ] A failed check is demonstrated to fail the workflow.
- [x] A trusted `main` push publishes both images to GHCR with
      `sha-<full SHA>` tags.
- [x] Published images are multi-arch, with both amd64 and arm64 built and
      scanned natively before the manifest merge.
- [x] Trivy scans run before publish and their severity policy is documented.
- [x] Trivy SARIF results are uploaded to code scanning by the first PR run.
- [x] PR workflows never log in to GHCR or push images.
- [x] `preflight`, `publish`, `merge`, and `update-gitops` all require
      `github.ref == 'refs/heads/main'`, so manual dispatch cannot publish from
      a non-default branch.
- [x] GHCR packages are public and anonymously pullable.
- [x] The repository is public and its history was re-checked on 2026-12-09;
      no real credentials are present.
- [x] The guarded GitOps update job is present and was skipped on the first
      `main` publish because the Helm chart does not exist yet; the FR-05
      “deployment configuration references the published image” outcome is
      completed in M4 when the chart lands.
- [x] `docs/ci-cd.md`, `docs/security.md`, README, architecture, setup docs, and
      the implementation plan are updated.
- [x] Repository settings and required checks are documented in
      [ci-cd.md](ci-cd.md#6-required-checks-and-branch-protection).
- [x] Branch protection has been applied to `main` by the repository owner on
      2026-12-09; the seven required checks are registered.
- [x] Local and remote validation evidence is recorded in
      [m3-validation.md](m3-validation.md).
- [x] No secrets, paid resources, or `latest` deployment tags are introduced.

Completion evidence is recorded in [m3-validation.md](m3-validation.md):
PR [#1](https://github.com/vishruthmd/cloud-native-devsecops-platform/pull/1)
merged as `3b6ba4b`; the PR and main workflows passed; both multi-arch images
are published at `sha-3b6ba4b…`; `update-gitops` was skipped until M4.

## 16. Execution sequence and commit map

Implementation proceeds in small, independently reviewable commits so each
artifact is validated once before the next layer depends on it:

1. Finalize/approve this plan.
2. Add `.github/workflows/ci.yaml`.
3. Add `.github/workflows/security-scan.yaml`.
4. Add `docs/security.md`.
5. Add `.github/workflows/build-publish.yaml`.
6. Add `docs/ci-cd.md`.
7. Add `ci-lint` and `scan-fs` Makefile targets.
8. Run local validation. Apply distro security updates in the runtime
   Dockerfiles if image scans find fixable HIGH/CRITICAL CVEs; rebuild and
   re-scan.
9. Update README, architecture, setup guides, and implementation plan with
   validated M3 status/evidence.
10. Push the branch, open a PR, and record remote validation evidence (owner may
    need to open the PR UI).
