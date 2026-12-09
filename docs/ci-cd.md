# CI/CD Pipeline

The delivery pipeline validates every pull request, scans the repository, and
publishes immutable multi-architecture images to GHCR only from `main`. It runs
on GitHub-hosted runners. Pull-request workflows use only the built-in
`GITHUB_TOKEN`; the trusted `main` publish also uses the Actions secret
`GITOPS_DEPLOY_KEY` to push the GitOps values commit. Third-party actions are
pinned to full commit SHAs, permissions are granted per job, and an image is
never pushed before its Trivy scan passes.

Workflows live in `.github/workflows/`:

| Workflow | File | Jobs |
|---|---|---|
| CI | `ci.yaml` | `backend`, `backend-postgres`, `frontend`, `docker-build-scan`, `helm`, `compose-config` |
| Security Scan | `security-scan.yaml` | `trivy-fs` |
| Build and Publish | `build-publish.yaml` | `preflight`, `publish`, `merge`, `update-gitops` |

The CI `helm` job installs Helm v3.22.2 from the official release archive with
SHA-256 checksum verification, then runs `helm lint helm/task-board` and
`helm template task-board helm/task-board --namespace task-board`.

```text
pull_request
    ├─ ci.yaml
    │   ├─ backend              lint, format, tests
    │   ├─ backend-postgres     PostgreSQL migration + API smoke test
    │   ├─ frontend             lint, tests, production build
    │   ├─ docker-build-scan    amd64 image build + Trivy (no push)
    │   ├─ helm                 Helm v3.22.2 lint + template
    │   └─ compose-config       Compose validation
    └─ security-scan.yaml
        └─ trivy-fs             filesystem/config scan + SARIF

push to main
    ├─ ci.yaml                  tests, Compose and Helm validation; image job skipped
    ├─ security-scan.yaml       filesystem/config scan
    └─ build-publish.yaml
        ├─ preflight            detect helm/task-board/values.yaml
        ├─ publish              backend/frontend × amd64/arm64, scan, push
        ├─ merge                multi-arch manifest per component
        └─ update-gitops        values commit when GITOPS_UPDATE_ENABLED=true
```

## 1. Triggers

| Workflow | `pull_request` | Push `main` | Schedule | `workflow_dispatch` |
|---|---|---|---|---|
| `ci.yaml` | yes | yes | no | yes |
| `security-scan.yaml` | yes | yes | Mondays 05:17 UTC (`17 5 * * 1`) | yes |
| `build-publish.yaml` | no | yes, with path filters | no | yes |

`build-publish.yaml` ignores pushes that only touch `helm/**`, `argocd/**`,
`docs/**`, or any Markdown file (`**/*.md`). Manual dispatches are not subject to
`paths-ignore`.

`ci.yaml` skips its `docker-build-scan` job on a `main` push because
`build-publish.yaml` owns image building and scanning there. The job still runs
for pull requests and manual CI dispatches:

```yaml
if: github.event_name != 'push'
```

CI and security scan cancel superseded pull-request runs. `build-publish.yaml`
is serialized on `main` and is not cancelled mid-publish, so an in-flight image
push or manifest update is not interrupted.

`security-scan.yaml` runs a blocking Trivy filesystem/config scan (vuln, secret,
and misconfig; HIGH/CRITICAL; ignore-unfixed) and a SARIF-format pass.
Same-repository PRs and `main` pushes upload the SARIF to code scanning; every
run also keeps `trivy-fs-results` as a workflow artifact for 14 days. Fork PRs
skip only the upload and retain the artifact.

## 2. Permissions and trust boundary

Every workflow starts with read-only repository contents. Write access is added
only to the job that needs it. A job-level `permissions:` block is exhaustive:
scopes not listed there are set to `none` for that job.

| Workflow / job | Permissions | Used for |
|---|---|---|
| `ci.yaml` (all jobs) | `contents: read` | Checkout and validation only |
| `security-scan.yaml` (`trivy-fs`) | `contents: read`, `security-events: write` | Checkout and SARIF upload to code scanning |
| `build-publish.yaml` (`preflight`) | `contents: read` | Check whether the Helm values file exists |
| `build-publish.yaml` (`publish`) | `contents: read`, `packages: write` | Push scanned per-platform images to GHCR |
| `build-publish.yaml` (`merge`) | `contents: read`, `packages: write` | Create and inspect the multi-arch manifest |
| `build-publish.yaml` (`update-gitops`) | `contents: write` | Commit the image-tag change to `main` when `GITOPS_UPDATE_ENABLED=true` |

Pull requests cannot publish images because of four independent boundaries:

1. **No PR trigger.** `build-publish.yaml` has no `pull_request` event. PRs run
   only `ci.yaml` and `security-scan.yaml`.
2. **No package write.** Neither PR workflow requests `packages: write` and
   neither logs in to GHCR. The PR Docker job builds with `push: false` and
   `load: true` and scans the local image.
3. **Reference guard.** Every job in `build-publish.yaml` requires
   `github.ref == 'refs/heads/main'`. A manual dispatch from a feature branch
   skips every publish job.
4. **No PR secrets.** PR workflows receive no registry, cloud, or GitOps
   credentials; they request no `packages: write`, and fork PR tokens are
   read-only regardless of the requested permissions. The only additional
   credential is `GITOPS_DEPLOY_KEY`, used by the `main`-only `update-gitops`
   job.

The filesystem scan's `security-events: write` lets it upload SARIF to the
Security tab. It cannot publish packages, change repository contents, or read
secrets. Fork PRs still run the blocking scan but skip the SARIF upload because
their token is read-only; the SARIF artifact remains available.

## 3. Images and tags

Images are published under:

```text
ghcr.io/<owner>/<repo>/<component>
```

For this repository:

```text
ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend
ghcr.io/vishruthmd/cloud-native-devsecops-platform/frontend
```

The path is lowercased before use. Components are `backend` and `frontend`;
there are no other published images.

| Tag | Written by | Role |
|---|---|---|
| `sha-<full SHA>-amd64` | `publish` (amd64) | Scanned amd64 image; intermediate |
| `sha-<full SHA>-arm64` | `publish` (arm64) | Scanned arm64 image; intermediate |
| `sha-<full SHA>` | `merge` | Final multi-arch manifest; deploy this |

- `<full SHA>` is the 40-character `github.sha`, never a short SHA or a branch
  name.
- The per-platform tags are retained as debugging inputs to the manifest. They
  are not deployment tags.
- `latest` is never built, pushed, or deployed. There are no mutable aliases.
- Deployment configuration must reference `sha-<full SHA>`. A rollback selects a
  previously published SHA; the pipeline never moves a tag between commits.
- Platform images carry OCI labels for source, revision, version, title, and
  description. `APP_VERSION=0.1.0` and `GIT_SHA=<full SHA>` are passed as build
  args.

The final tag is an OCI image index:

```text
ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend:sha-<full SHA>
  ├─ linux/amd64  → sha256:<digest>
  └─ linux/arm64  → sha256:<digest>
```

## 4. Multi-architecture build flow

Both architectures are built natively. QEMU emulation is not used.

| Component | amd64 runner | arm64 runner |
|---|---|---|
| `backend` | `ubuntu-24.04` | `ubuntu-24.04-arm` |
| `frontend` | `ubuntu-24.04` | `ubuntu-24.04-arm` |

1. **`preflight`** checks for `helm/task-board/values.yaml` and sets the
   `chart_exists` output. The chart exists, and the GitOps job is active now
   that `GITOPS_UPDATE_ENABLED` is `true`.
2. **`publish`** runs as a matrix of two components by two architectures. Each
   job checks out the repository, sets up Buildx, logs in to GHCR, and builds
   only its native platform (`linux/amd64` or `linux/arm64`) with `push: false`
   and `load: true`. The image is loaded locally under its final per-platform
   tag, `ghcr.io/<owner>/<repo>/<component>:sha-<full SHA>-<arch>`, but nothing
   is pushed yet.
3. Each loaded image is scanned by Trivy with the HIGH/CRITICAL policy. A
   finding that meets the policy fails the job before anything is pushed for
   that platform.
4. Only after the scan passes does the job push that same per-platform tag. The
   GHCR login is inside the guarded publish job; PR workflows never log in.
5. **`merge`** runs per component after the full `publish` matrix succeeds. It
   logs in to GHCR and creates the final manifest:

   ```bash
   docker buildx imagetools create \
     -t ghcr.io/<owner>/<repo>/<component>:sha-<full SHA> \
     ghcr.io/<owner>/<repo>/<component>:sha-<full SHA>-amd64 \
     ghcr.io/<owner>/<repo>/<component>:sha-<full SHA>-arm64
   ```

6. The merge job verifies the result with `docker buildx imagetools inspect`.
   The merge runs only after both platform jobs succeed, and
   `imagetools create` fails if either platform tag is missing.
7. **`update-gitops`** runs only after `merge` and `preflight`, only on `main`,
   only when the chart exists, and only when
   `vars.GITOPS_UPDATE_ENABLED == 'true'`. It rewrites the two image tags and
   commits the change. The job is active: Build and Publish run
   [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
   passed `Update GitOps values`, and bot commit `5f59a7e` changed only
   `helm/task-board/values.yaml`, setting both tags to `sha-29d01e4…`.

A component's final `sha-<full SHA>` tag exists only after both of its platform
scans pass and its merge job succeeds. `fail-fast: false` lets both components
and both architectures report their own results; the merge still waits for all
of them.

## 5. Docker layer cache scopes

All Docker caching uses GitHub Actions cache (`type=gha`). `cache-to` is
required; `cache-from` alone does not populate anything. `mode=max` caches
intermediate build stages, which matters for the frontend Node build and the
backend `uv` builder.

| Workflow / job | Scope | Writes |
|---|---|---|
| `ci.yaml` `docker-build-scan` (backend) | `backend-pr-amd64` | `mode=max` |
| `ci.yaml` `docker-build-scan` (frontend) | `frontend-pr-amd64` | `mode=max` |
| `build-publish.yaml` backend amd64 | `backend-amd64` | `mode=max` |
| `build-publish.yaml` backend arm64 | `backend-arm64` | `mode=max` |
| `build-publish.yaml` frontend amd64 | `frontend-amd64` | `mode=max` |
| `build-publish.yaml` frontend arm64 | `frontend-arm64` | `mode=max` |

For example:

```yaml
cache-from: type=gha,scope=backend-amd64
cache-to: type=gha,mode=max,scope=backend-amd64
```

Scopes are separated by component, architecture, and trust boundary. PR builds
cannot reuse or overwrite a publish cache by accident, and amd64 layers are not
mixed with arm64 layers. The first arm64 publish is expected to be cold because
PRs only build amd64. GitHub evicts old cache entries as the repository's cache
budget (about 10 GB) is used, so occasional cold builds are normal.

## 6. Required checks and branch protection

Branch protection was applied to `main` on 2026-12-09. The eight checks below
are registered as required with enforcement level `everyone`; `helm` was added
after the M4 PR passed.

The applied configuration requires these status checks on `main`:

| Required check | Workflow | Proves |
|---|---|---|
| `backend` | `ci.yaml` | `ruff` lint/format and backend tests |
| `backend-postgres` | `ci.yaml` | PostgreSQL 17 migration, drift check, readiness, and CRUD smoke test |
| `frontend` | `ci.yaml` | `npm ci`, oxlint, Vitest, and production build |
| `docker-build-scan (backend)` | `ci.yaml` | Backend image builds and passes the Trivy image gate |
| `docker-build-scan (frontend)` | `ci.yaml` | Frontend image builds and passes the Trivy image gate |
| `compose-config` | `ci.yaml` | `docker compose -f docker/compose.yaml config --quiet` |
| `trivy-fs` | `security-scan.yaml` | Filesystem, secret, and misconfiguration scan |
| `helm` | `ci.yaml` | Helm lint/template validation |

The `helm` job was added to the required set after the M4 PR passed. It runs on
every pull request and `main` push, so chart lint or template failures now block
a merge. The M4 merge commit `b46175f` passed all eight checks.

Applied branch protection settings:

- Require a pull request before merging. For a solo project, zero required
  approvals is acceptable; the PR is the audit and validation boundary.
- Require the eight checks above to pass.
- Require branches to be up to date before merging, so the checks run against
  the commit that will land on `main`.
- Disallow force pushes and deletions.
- Apply the rule to `main`; include administrators if the rule should bind the
  owner's own pushes too.
- Do not require `build-publish` jobs. They do not run on pull requests, so a
  PR could never satisfy them.

GitHub matches the check names shown in the PR's **Checks** list. Matrix jobs
append the matrix value (for example, `docker-build-scan (backend)`). The
security job ID is `trivy-fs` and has no overriding display name, so its check
is `trivy-fs`. On the first PR, confirm the exact labels in the list and use
those if they differ from the table. The CI and security workflows have no path
filters, so every PR produces all eight required checks.

The weekly security scan can turn the default branch red when a newly disclosed
fixable CVE affects the repository. It does not attach a status to an open PR,
so triage or fix it separately; do not silence the job to unblock a merge.

## 7. Repository settings

### Actions

- **Actions → General → Workflow permissions:** select **Read repository
  contents and packages permissions** as the default. Workflows request
  `packages: write` or `contents: write` only in the narrow jobs listed above.
- Allow the pinned GitHub-owned and verified third-party actions used by the
  workflows. Every action reference is a full commit SHA with a version comment;
  do not allow an unpinned `@vN` reference to replace one.
- Leave **Allow GitHub Actions to create and approve pull requests** disabled;
  the active M5 deploy-key path does not use bot pull requests.
- Public repositories get free standard GitHub-hosted runners, including
  `ubuntu-24.04-arm`, and free code scanning. This is why the pipeline can build
  and scan both architectures natively on every publish.

### Repository visibility

The repository must be **public**. Public visibility is the M3 baseline and
provides the free runners, code scanning, and anonymously pullable GHCR packages
used by this design. Before changing visibility, re-check the git history for
credentials and personal data; `.env.example` files contain placeholders only.
If the repository ever returns to private, revisit the runner, code scanning,
and image-pull assumptions before relying on the pipeline.

### GHCR package visibility

Packages published with `GITHUB_TOKEN` are expected to inherit the repository's
visibility and access. Because the repository is public, the `backend` and
`frontend` packages should be public and anonymously pullable, so the M4
Kubernetes cluster needs no image-pull secret.

After the first publish, verify both packages:

1. Open the package page → **Package settings**.
2. Confirm visibility is **Public** and access is inherited from the source
   repository.
3. Link the package to the repository if it is not already linked.
4. From a machine logged out of GHCR, inspect the manifest:

   ```bash
   docker logout ghcr.io
   docker buildx imagetools inspect \
     ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend:sha-<full SHA>
   ```

If an organization policy disables inheritance, set both packages to public
manually once and record the change. Do not add an image-pull secret while the
packages remain public.

### Secrets

M3 and M4 required **no repository secrets**. `GITHUB_TOKEN` is issued per job
and is sufficient for checkout, code-scanning upload, and GHCR publishing.

M5 adds one secret, `GITOPS_DEPLOY_KEY`, containing the private half of a
repository-scoped write deploy key. `update-gitops` uses it only to push the
`helm/task-board/values.yaml` commit to `main`; it grants no registry, cloud, or
account-wide access. Rotate it by generating a new key pair, replacing the
repository deploy key, updating the secret, and deleting the old deploy key. The
ruleset bypass applies to all write deploy keys, so keep the deploy-key list
minimal. Do not add Docker Hub, GHCR, cloud, or account-wide credentials. A
fine-grained `GITOPS_TOKEN` is not used with the deploy-key path.

## 8. GitOps update and loop prevention

`update-gitops` is active. Its condition is:

```yaml
if: needs.preflight.outputs.chart_exists == 'true' && github.ref == 'refs/heads/main' && vars.GITOPS_UPDATE_ENABLED == 'true'
```

The repository variable `GITOPS_UPDATE_ENABLED` is `true`. `main` is
branch-protected (section 6), so the job does not push with `GITHUB_TOKEN`; the
checkout authenticates with the `GITOPS_DEPLOY_KEY` write deploy key, and
**Deploy keys** is a bypass actor on the `main` ruleset with mode **Always**.
The old classic branch-protection rule was removed so it cannot block the push.

It updates:

```text
.backend.image.tag  = "sha-<full SHA>"
.frontend.image.tag = "sha-<full SHA>"
```

If the file already contains the target tags, the job exits successfully without
committing. Otherwise it commits as `github-actions[bot]` with a message ending
in `[skip ci]` and pushes to `main`.

Four independent measures prevent a rebuild loop:

1. **`paths-ignore`:** `build-publish.yaml` ignores `helm/**`, `argocd/**`,
   `docs/**`, and `**/*.md`. The bot commit only touches
   `helm/task-board/values.yaml`, so it does not start another publish.
2. **`[skip ci]`:** the commit message tells GitHub to skip push-triggered
   workflows.
3. **Deploy-key push behavior:** a deploy-key push is an external SSH push and
   can trigger workflows. The `[skip ci]` suffix and the `helm/**` paths-ignore
   are therefore required guards, not optional shortcuts.
4. **No-op diff guard:** a diff check exits before creating an empty commit when
   the values already match.

The M5 push mechanism is a **write deploy key** added to the ruleset bypass
list. The built-in GitHub Actions app is not offered as a bypass actor on this
personal repository, so the default `GITHUB_TOKEN` cannot push to protected
`main`.

### Configured M5 path: write deploy key + ruleset bypass

1. Generate a dedicated key pair:

   ```bash
   ssh-keygen -t ed25519 -C "task-board-gitops" \
     -f ~/.ssh/task-board-gitops -N ""
   ```

2. Add `~/.ssh/task-board-gitops.pub` as a repository deploy key with
   **Allow write access**.
3. In the `main` ruleset, add **Deploy keys** to the bypass list with mode
   **Always**. Keep only trusted write deploy keys.
4. Remove or disable the old classic branch-protection rule. If both apply, the
   classic rule can still block the push.
5. Store the private key as the Actions secret `GITOPS_DEPLOY_KEY`.
6. The `update-gitops` checkout uses
   `ssh-key: ${{ secrets.GITOPS_DEPLOY_KEY }}`; the existing commit and push
   steps then authenticate with the bypassing deploy key.
7. Set the repository variable `GITOPS_UPDATE_ENABLED=true` only after steps
   1–6 are complete.
8. Run **Build and Publish** on `main` and confirm `update-gitops` pushes the
   values commit.

This path is now configured and tested. Build and Publish run
[48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
passed `Update GitOps values`; bot commit
`5f59a7e82445df2336eb446d504fb6f334778493` changed only
`helm/task-board/values.yaml`, setting `.backend.image.tag` and
`.frontend.image.tag` to `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40`, and
triggered zero workflow runs.

The deploy-key bypass applies to write deploy keys, not a single named key.
Keep the repository's deploy-key list small and rotate the key if it is exposed.

Alternatives if the deploy-key path is not used:

| Option | Implementation | Trade-off |
|---|---|---|
| Bot pull request | Use a GitHub App or fine-grained token that triggers workflows; grant `contents: write` and `pull-requests: write`; open a PR and let checks run | Most auditable; adds a PR and a manual merge per release. A PR opened with `GITHUB_TOKEN` does not trigger workflows |
| Fine-grained token | Store `GITOPS_TOKEN` with `contents: write` and add its owner as a repository-admin bypass actor, or use it to open a PR | Adds a long-lived account credential to protect and rotate |

M4 did not exercise the push: at M4 time the variable was unset, so the M4
publish run skipped `update-gitops`. It was activated later in M5 after the
deploy key, secret, ruleset bypass, and workflow checkout were all in place.

## 9. Manual dispatch behavior

All three workflows support **Actions → workflow → Run workflow**. Select the
branch in the UI, or use `gh`:

```bash
gh workflow run ci.yaml --ref main
gh workflow run security-scan.yaml --ref main
gh workflow run build-publish.yaml --ref main
```

- `build-publish.yaml` guards every job with
  `github.ref == 'refs/heads/main'`. Dispatching it from a feature branch skips
  `preflight`, `publish`, `merge`, and `update-gitops`; no checkout, GHCR login,
  or push occurs. The run can finish green with every job skipped, so inspect
  the job list rather than the overall conclusion.
- Dispatch `build-publish.yaml` from `main` to recover a publish after fixing a
  transient failure or to publish a commit that only changed ignored paths.
  Manual dispatch bypasses `paths-ignore`, but the main-ref guard still applies.
- `update-gitops` runs on a `main` manual dispatch when
  `helm/task-board/values.yaml` exists and the repository variable
  `GITOPS_UPDATE_ENABLED` is `true`. The variable is `true` in M5. Historical
  M3/M4 runs skipped the job because the chart was absent or the variable was
  still unset.
- Prefer **Re-run failed jobs** for a transient failure. It preserves the
  original event and commit and reuses caches; a manual dispatch creates a new
  run.
- A manual CI run on `main` runs `docker-build-scan` because the event is
  `workflow_dispatch`, not `push`. This is useful for an on-demand image scan
  without publishing.
- A manual security scan is useful after a CVE disclosure or a Trivy database
  update.

## 10. Local parity

Run the same static checks before opening a PR:

```bash
make ci-lint
make scan-fs
make helm-lint
make helm-template
docker compose -f docker/compose.yaml config --quiet
```

`make ci-lint` runs the pinned `actionlint` over the workflow files. It catches
syntax, expression, and action-input mistakes, but it does not execute jobs;
GitHub remains the final validator. `make scan-fs` runs the Trivy filesystem
scan in the pinned `aquasec/trivy:0.77.0` container with the same scanners,
severity, `ignore-unfixed`, and skip directories as CI. `make helm-lint` and
`make helm-template` mirror the CI `helm` job; use Helm v3.22.2 locally to match
the pinned CI version.

| CI job | Local equivalent |
|---|---|
| `backend` | Backend commands below |
| `backend-postgres` | `make compose-up && make smoke` |
| `frontend` | Frontend commands below |
| `docker-build-scan` | Build and scan both images below |
| `helm` | `make helm-lint` / `make helm-template` |
| `compose-config` | `docker compose -f docker/compose.yaml config --quiet` |
| `trivy-fs` | `make scan-fs` |

Backend:

```bash
cd application/backend
uv sync --frozen
uv run ruff check .
uv run ruff format --check .
uv run pytest
```

Frontend (Node 24 is required):

```bash
cd application/frontend
nvm use 24
npm ci
npm run lint
npm test
npm run build
```

The PostgreSQL CI job uses a service container, starts Uvicorn, waits for
`/api/health/ready`, and runs `scripts/smoke-api.sh`. The closest local
equivalent is the Compose stack: the one-shot `migrate` service runs
`alembic upgrade head`, then the same smoke script validates CRUD through the
frontend proxy. CI additionally runs `alembic check` to detect model/migration
drift.

Build and scan the images locally on an amd64 host:

```bash
docker buildx build --platform linux/amd64 --load \
  -t task-board-backend:local application/backend
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0 image \
  --severity HIGH,CRITICAL --ignore-unfixed task-board-backend:local

docker buildx build --platform linux/amd64 --load \
  -t task-board-frontend:local application/frontend
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0 image \
  --severity HIGH,CRITICAL --ignore-unfixed task-board-frontend:local
```

Local validation covers amd64 only on an amd64 host. The arm64 image is built
and scanned natively on `ubuntu-24.04-arm` during `build-publish.yaml`. With
rootless Docker, adjust the socket path in the Trivy `-v` mount.

## 11. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `actionlint` reports an unknown label such as `ubuntu-24.04-arm` | The local `actionlint` is older than the arm64 hosted-runner labels | Use the pinned version via `make ci-lint` or upgrade `actionlint`. Confirm the GitHub runner label; do not replace the runner with `ubuntu-latest` or QEMU |
| Trivy fails to download or open its vulnerability database, or reports `TOOMANYREQUESTS` | Database download rate limit, network failure, or stale local cache | Re-run the job; GitHub-hosted runners start with a fresh cache. Locally, remove the old Trivy cache and re-download; do not add `--skip-db-update` to CI |
| GHCR push fails with `denied: permission_denied`, `unauthorized`, or `write_package` | The job lacks `packages: write`, did not log in, or uses a package path the token cannot write | Confirm the job runs on `main`, has `packages: write`, logs in with `${{ github.actor }}` and `${{ secrets.GITHUB_TOKEN }}`, and uses the lowercase `ghcr.io/<owner>/<repo>/<component>` path |
| Build logs say `Cache not found for input keys` | Scope mismatch, missing `cache-to`, first arm64 build, branch scoping, or cache eviction | Match `cache-from` and `cache-to` scopes exactly; keep `mode=max`; expect the first arm64 publish to be cold; check the repository cache usage and evict old entries |
| A fork PR shows the SARIF upload as skipped or `Resource not accessible by integration` | Fork PRs get a read-only token, so the upload is intentionally guarded off | Expected. Use the `trivy-fs-results` artifact; the blocking scan still runs. Do not grant write permissions to fork PRs |
| The arm64 publish job queues indefinitely or finds no matching runner | The repository is private, the organization restricts arm64 runners, the label is wrong, or GitHub is having an incident | Confirm the repository is public, use the exact `ubuntu-24.04-arm` label, check GitHub status, and re-run. If the policy changes, fall back to amd64-only and document it |
| `build-publish` does not run after a push to `main` | The push only touched `helm/**`, `argocd/**`, `docs/**`, or Markdown files | Expected. Use **Run workflow** on `main` if a publish is genuinely needed for that commit |
| `helm lint` or `helm template` fails | Chart templates or values are invalid, or the local Helm major version differs from CI | Run `make helm-lint` and `make helm-template` with Helm v3.22.2; fix the reported template or values error. CI installs that pinned version after checksum verification |
| `helm install --wait` times out | Images are not pullable, a probe never becomes Ready, the PVC is not schedulable, or the node lacks CPU/memory | Inspect `kubectl get pods,pvc -n task-board`, `kubectl describe pod`, and `kubectl logs`; confirm the GHCR image tags and public package access, then fix the probe, resource, or PVC issue. Migration init containers can consume the 10-minute timeout |
| `update-gitops` is skipped although the chart exists | Repository variable `GITOPS_UPDATE_ENABLED` is not `true`, the deploy key or ruleset bypass is missing, or the chart/`main`-ref guard failed | Confirm the variable is `true`, `GITOPS_DEPLOY_KEY` matches the write deploy key, **Deploy keys** is still on the `main` ruleset bypass with mode **Always**, and the job ran on `main` with the values file present (section 8) |
| The Trivy image gate fails before the per-platform push | A fixable HIGH or CRITICAL finding in the base image or application dependency | Fix the image or dependency; if an exception is unavoidable, add a scoped, commented ignore with an owner and review date. Do not blanket-ignore |

## 12. Validation checklist

### First pull request

Validated on PR #1 (2026-12-09) at commit `b2614b3` (the final PR head; an
earlier `534e9dc` also passed):

- CI: <https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48324052469>
- Security Scan: <https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48324052573>

- [x] `make ci-lint`, `make scan-fs`, and the Compose config check pass locally.
- [x] Backend and frontend lint, tests, and builds pass locally.
- [x] Opening the PR shows the then-seven required checks and no `build-publish`
      run.
- [x] `backend`, `backend-postgres`, `frontend`, both
      `docker-build-scan` matrix jobs, `compose-config`, and `trivy-fs` pass.
- [x] The CI and security logs contain no GHCR login and no image push.
- [x] A same-repository PR uploads SARIF to **Security → Code scanning**; a fork
      PR produces the `trivy-fs-results` artifact instead.
- [x] Branch protection blocks merging until the checks pass and the branch is
      up to date. (Applied on 2026-12-09; seven checks were required at the
      time, and `helm` was added after M4.)

### First `main` publish

Validated on 2026-12-09 at commit `3b6ba4b`; full evidence is in
[m3-validation.md](m3-validation.md).

- [x] Merge the validated PR (or push `main` if protection is not yet enabled).
- [x] `build-publish` starts for a non-ignored change; CI's
      `docker-build-scan` is skipped on the push; the security scan runs.
      Build and Publish:
      <https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48331014817>
- [x] `preflight` reports `chart_exists=false`, and `update-gitops` is skipped.
- [x] All four `publish` jobs run on the expected runners; arm64 uses
      `ubuntu-24.04-arm`; every Trivy image scan passes before its push.
- [x] Both `merge` jobs succeed.
- [x] Both components have `sha-<full SHA>` tags, where the SHA is the full
      `main` HEAD SHA. No `latest` tag exists.
- [x] Each final manifest contains `linux/amd64` and `linux/arm64`:

      ```bash
      SHA="$(git rev-parse HEAD)"
      docker buildx imagetools inspect \
        "ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend:sha-${SHA}"
      docker buildx imagetools inspect \
        "ghcr.io/vishruthmd/cloud-native-devsecops-platform/frontend:sha-${SHA}"
      ```

- [x] After `docker logout ghcr.io`, an anonymous manifest inspect or pull of
      each image succeeds.
- [x] Both GHCR packages are public and anonymously pullable; the OCI labels
      record the source repository and full revision.
- [x] No repository secrets were added for M3, and no credentials appear in the
      logs. (M5 later added only `GITOPS_DEPLOY_KEY`.)
- [x] `update-gitops` made no commit because the chart is absent.
- [x] Record the run URLs, image digests, and platform lists in
      [m3-validation.md](m3-validation.md) and
      [implementation-plan.md](implementation-plan.md).

### M4 Minikube deploy and merge

Local Minikube results are recorded in [m4-validation.md](m4-validation.md).
PR #3 merged at `b46175f`; `helm` is now the eighth required check.

- [x] `make helm-lint` and `make helm-template` pass with Helm v3.22.2.
- [x] `helm install task-board helm/task-board -n task-board
      --create-namespace --wait --timeout 10m` completes and the frontend,
      backend, and PostgreSQL pods become Ready.
- [x] The PostgreSQL PVC is Bound at 1 GiB and survives deleting
      `task-board-postgresql-0`; the replacement pod reads the previously
      created task.
- [x] `scripts/smoke-api.sh http://127.0.0.1:18080/api` passes full CRUD through
      `kubectl port-forward`.
- [x] `helm uninstall` removes the workloads but retains the PVC; deleting the
      PVC and namespace is a separate, intentional cleanup step.
- [x] PR #3 passed CI and Security Scan, including `helm`.
- [x] `helm` was added to branch protection as the eighth required check.
- [x] The M4 `main` publish passed:
      <https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48350274134>;
      at M4 time `update-gitops` was skipped because `GITOPS_UPDATE_ENABLED` was
      unset. It was activated later in M5: run
      [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
      passed `Update GitOps values` and pushed bot commit `5f59a7e`.
- [x] Evidence is recorded in [m4-validation.md](m4-validation.md).

Related: [Milestone 3 execution plan](milestone-3-plan.md),
[M3 validation record](m3-validation.md), and [architecture](architecture.md).
The Trivy severity policy and exception process are documented in
[security.md](security.md).
