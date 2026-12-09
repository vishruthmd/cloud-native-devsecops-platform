# Implementation Plan

This is the working plan for the Cloud-Native DevSecOps Delivery Platform. It
mirrors the PRD milestones, records decisions, and states what has actually been
validated. Update it whenever a milestone changes.

## Current status snapshot (2026-12-10)

- Milestones 1–5 are complete and merged; M6 is implemented and locally
  validated on `m6/observability` with its PR pending. M4 merged as PR #3 at
  `b46175fa4493ffb0f56ea9460216051fc65e758c`; the `main` CI, Security Scan, and
  Build and Publish runs passed, including the required `helm` check. The
  deploy-key GitOps path is active: `GITOPS_UPDATE_ENABLED=true`, Build and
  Publish run
  [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
  passed `Update GitOps values`, and bot commit
  `5f59a7e82445df2336eb446d504fb6f334778493` set both image tags to
  `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40`.
- M5 merged as [PR #6](https://github.com/vishruthmd/cloud-native-devsecops-platform/pull/6)
  at `2026-12-09T19:09:01Z`, merge commit
  `ac589686fc59ccfa1cbd1dbcde8e06a8acee7a35`; all nine check runs on head
  `fe053f5` passed, including the eight required checks. Post-merge CI run
  48382408956, Security Scan run 48382408970, and Build and Publish run
  48382409383 all succeeded. The publish created bot commit `7bbcf94`, which
  changed only `helm/task-board/values.yaml`, set both tags to
  `sha-ac589686…`, and triggered zero workflow runs. Argo CD history ID 4
  synced `main (7bbcf94)` at `19:10:54Z`; the Application is
  `Synced`/`Healthy` at `7bbcf94`, both deployments are `1/1` on
  `sha-ac589686…`, the PVC is `Bound` at 1Gi, and the final CRUD smoke passed at
  `19:12:19Z`. Argo CD v3.6.4 (non-HA) is installed in namespace `argocd`; its
  `task-board` Application adopted the existing Helm release, and the pre-merge
  Git sync, drift self-heal, and Git rollback demos passed. Evidence:
  [m5-validation.md](m5-validation.md), [argocd-gitops.md](argocd-gitops.md),
  and [milestone-5-plan.md](milestone-5-plan.md). The repository is public at
  <https://github.com/vishruthmd/cloud-native-devsecops-platform>.
- M6 is implemented and locally validated on `m6/observability` (2026-12-09);
  the PR is pending and M7 is next. The backend exposes root `/metrics` through
  `prometheus-fastapi-instrumentator` 8.1.1 with `handler`, `method`, and
  `status` labels, excluding `/metrics`, `/api/health/live`, and
  `/api/health/ready`; four metrics tests cover the endpoint and exclusions, and
  all 18 backend tests pass. The split observability stack runs in namespace
  `observability`: `prometheus` chart 31.0.2 (Prometheus v3.16.0,
  kube-state-metrics 9.1.1/v2.20.0, node-exporter 6.0.0/v1.13.1) and `grafana`
  chart 14.8.0 (Grafana 13.4.0), with no Alertmanager, Pushgateway, or PVC and
  all pods Ready with 0 restarts. The static `task-board-backend` job scrapes
  `task-board-backend.task-board.svc.cluster.local:8000/metrics`; the target was
  UP during local-image validation. Dashboard UID `task-board` has eight panels
  on datasource UID `prometheus` and returned real data. A bounded traffic run
  completed 86 iterations (86 created, 86 deleted, 0 errors, 0 leftovers);
  PromQL showed about 1.7 req/s, p95 0.095s, 4xx about 0.284/s, 0 restarts,
  backend pod memory about 181MB, and observability memory about 545MB. The
  final local pre-merge Argo state, observed at `2026-12-09T20:26:30Z`, is
  `Synced`/`Healthy` at `7bbcf94`, with backend/frontend 1/1 on
  `sha-ac58968…` and the 1Gi PVC `Bound`. After the local image was restored,
  the pre-merge app metrics target is DOWN until the M6 image is published.
  Evidence: [m6-validation.md](m6-validation.md),
  [monitoring.md](monitoring.md), and
  [milestone-6-plan.md](milestone-6-plan.md).
- M3 was merged as PR #1 at `3b6ba4b`. PR checks, the trusted `main` publish, the
  multi-arch GHCR manifests, anonymous pulls, and both public package pages are
  verified. Full evidence is in [m3-validation.md](m3-validation.md).
- Local M3 validation covers all three workflows, backend/frontend lint, 14
  backend and 4 frontend tests, the production build, the Trivy filesystem
  scan, amd64 image builds and scans, and full CRUD through Compose. Details are
  in the M3 local validation record below.
- Docker Engine 29.10.0, Compose v5.8.0, and Buildx v0.39.1 are installed. The
  `downforce` user was added to the `docker` group; existing shells need
  `newgrp docker` or a re-login (validation here used `sg docker`). Minikube
  v1.39.0, Kubernetes v1.37.0, kubectl v1.37.4, and Helm v3.22.2 are installed.
- The local Minikube profile is `minikube`: Docker driver, containerd 2.3.4,
  2 CPUs, 4 GiB memory, and a 20 GB disk. The node is Ready and the default
  StorageClass is `standard` (minikube-hostpath).
- Host: Linux Mint 22.3, Node 24.22.3 via nvm, uv 0.7.3.
- Compose is the supported local runtime: `make compose-up`, `make smoke`,
  `make compose-down`. SQLite remains a test/smoke-only Docker-free fallback.
- M4 evidence is in [m4-validation.md](m4-validation.md): `helm lint` and
  `helm template` passed, Helm deployed three Ready pods, the PVC bound at
  1 GiB, CRUD smoke passed through port-forward, and data survived PostgreSQL
  pod deletion and pod/namespace cleanup. The M4 images also published from
  `main` with amd64/arm64 indexes and anonymous pulls verified.
- Next: M7 hardening and presentation after the M6 PR is merged and its
  post-merge publish is verified. M6 local validation is complete; the pending
  sequence is build-publish of the metrics image, bot commit, Argo CD sync, and
  the `task-board-backend` target returning UP with dashboard data. The M5
  merge and post-merge publish-to-Argo sync are complete and verified, and the
  deploy-key GitOps push path remains active.

## 1. Repository state and assumptions

- The repository started empty apart from the PRD and is now a Git repository
  on `main` with Milestones 1–5 complete and merged and M6 implemented and
  locally validated (PR pending).
- Application code and deployment configuration live in **one repository**
  under separate directories (allowed by PRD §7.2).
- Host used for implementation: Linux Mint 22.3, 15 GiB RAM, Python 3.12, uv
  0.7.3, Node 24.22.3 (installed via nvm), Git 2.43, Docker Engine 29.10.0,
  Compose v5.8.0, Buildx v0.39.1, Minikube v1.39.0, Kubernetes v1.37.0,
  kubectl v1.37.4, Helm v3.22.2.
- The Minikube profile uses the Docker driver with 2 CPUs, 4 GiB memory, and a
  20 GB disk; the default StorageClass is `standard`. The pinned toolchain and
  host steps are documented in `docs/setup-linux.md` and `docs/setup-macos.md`.
- The public GitHub remote exists. M3 workflows are implemented and validated
  locally and remotely; the first trusted GHCR publish succeeded. Branch
  protection was applied to `main` on 2026-12-09 and now requires eight status
  checks, including `helm` (D35).

## 2. Target architecture

```text
GitHub Actions
  ├─ ci: uv sync --frozen, ruff, pytest, npm ci, oxlint, vitest, build
  ├─ security-scan: Trivy fs/config (+ image scans in build)
  └─ build-publish (main only): Docker build → Trivy image → push GHCR
                                       │
                                       └─ bot commit: Helm values image tag (SHA)

Argo CD (Minikube) watches helm/task-board → applies Helm release
  ├─ frontend Deployment/Service (Nginx, non-root)
  ├─ backend Deployment/Service (uv, non-root, probes, /metrics)
  ├─ PostgreSQL StatefulSet/Deployment + PVC + Service
  ├─ ConfigMap, Secret references, NetworkPolicies (optional)
  └─ Prometheus static scrape of the backend Service

Prometheus + Grafana (split charts, Helm bootstrap; D41–D42)
```

### Decisions

| ID | Decision | Rationale |
|---|---|---|
| D1 | One repo, separated `application/` and deployment directories | PRD allows it; simpler for a course project |
| D2 | FastAPI + SQLAlchemy 2.x (sync) + psycopg 3 + Alembic | Simple, mainstream, testable; avoids async complexity |
| D3 | `uv` only; committed `uv.lock`; `uv sync --frozen` everywhere | PRD §5.1 |
| D4 | Tests use in-memory SQLite; runtime uses PostgreSQL | Fast, Docker-free unit tests; CI adds a PostgreSQL migration/test job |
| D5 | React + Vite + TS with plain CSS, Vitest + Testing Library | Small UI without extra framework weight |
| D6 | Node.js 24 pinned via `.nvmrc` | Vite 8, Vitest 5, jsdom 31 require Node 24+ |
| D7 | camelCase JSON (`createdAt`, `updatedAt`), snake_case Python | Matches PRD field names without Python naming compromises |
| D8 | Sync endpoints run in FastAPI's threadpool | Adequate for demo load; simpler DB sessions |
| D9 | `/api/health` always 200 with details; `/api/health/ready` returns 503 when dependencies fail; `/api/health/live` never touches the DB | Matches PRD §6.4 and avoids restart loops |
| D10 | SQLite allowed only for tests/smoke runs | Keeps PostgreSQL as the supported runtime |
| D11 | Deployment uses immutable commit-SHA tags; `latest` never used | PRD §7.1 |
| D12 | Terraform stays optional unless a genuine cost-free resource appears | PRD §5.3 |
| D13 | PostgreSQL runs in-cluster with a PVC for the demo | No paid managed database |
| D14 | Argo CD syncs `helm/task-board`; CI only changes values, never runs `helm upgrade` | Preserves Git as the deployment source of truth |
| D15 | Compose publishes only the frontend on port `8080`; backend and PostgreSQL stay internal | Single browser origin, fewer exposed ports, mirrors Kubernetes |
| D16 | A one-shot `migrate` service runs `alembic upgrade head`; the API never auto-migrates | One migration owner; maps to a Kubernetes Job/initContainer in M4 |
| D17 | Compose uses `postgres:17-alpine` with a named volume; SQLite stays test/smoke-only | Consistent with the target database and D10 |
| D18 | Frontend runs unprivileged Nginx on `8080` with an envsubst upstream | Non-root runtime and reusable config for Compose and Helm |
| D19 | Base images are pinned to exact tags (digests where practical) and documented | Reproducible builds; avoids floating `latest` |
| D20 | A shared `scripts/smoke-api.sh` validates CRUD through the public entry point | Reused by M2 Compose, M3 CI, and M4 cluster checks |
| D21 | Three workflows split by trust boundary: `ci.yaml`, `security-scan.yaml`, and `build-publish.yaml`; PR workflows request no package write | Pull requests validate without registry credentials or push capability |
| D22 | Native amd64/arm64 builds on `ubuntu-24.04` / `ubuntu-24.04-arm`, a Trivy scan per platform, then `docker buildx imagetools create` merges the `sha-<full SHA>` index | No QEMU; each platform is built and scanned natively before the index is published |
| D23 | The Trivy gate blocks fixable HIGH/CRITICAL findings with `--ignore-unfixed`; exceptions are scoped and documented, never blanket | Keeps the gate actionable and the exception process auditable |
| D24 | Every `build-publish.yaml` job requires `github.ref == 'refs/heads/main'` | A manual dispatch from a feature branch cannot publish images |
| D25 | Deployment images use only the full-commit-SHA manifest tag; per-platform tags are intermediate and no `latest` is produced | Immutable, traceable deploys and rollbacks |
| D26 | Runtime Dockerfiles apply distro security updates (`apt-get upgrade` / `apk upgrade`) at build time because pinned base images still had fixable HIGH CVEs | Trade-off is package drift; images are re-scanned and base images must be refreshed |
| D27 | The GitOps image-tag update is implemented behind a `helm/task-board/values.yaml` existence guard and is active in M5 through the deploy-key path (`GITOPS_UPDATE_ENABLED=true`) | FR-05's deployment-configuration reference is completed in M4 without a no-op M3 job |
| D28 | `make ci-lint` and `make scan-fs` provide local parity for actionlint and Trivy | Workflow and scan failures are caught before pushing |
| D29 | SARIF is uploaded to GitHub code scanning for pushes and same-repo PRs; fork PRs run the blocking scan and keep the artifact but skip the upload | Avoids read-only-token upload failures while retaining fork coverage |
| D30 | The `helm/task-board` chart owns the frontend, backend, and PostgreSQL resources; images use immutable `sha-<full SHA>` tags, and the GitOps values contract is only `.backend.image.tag` / `.frontend.image.tag` | One chart for the app with a narrow, stable surface for automated tag updates |
| D31 | PostgreSQL is a single-replica StatefulSet with a 1 GiB PVC, UID/GID/fsGroup 999, and a read-only root filesystem with writable database/runtime mounts | Persistent, non-root database that fits the local cluster without an operator |
| D32 | Migrations run in backend initContainers (`pg_isready` wait, then `alembic upgrade head`), not a Helm hook Job; M4 uses one backend replica | Avoids the `helm install --wait` ordering deadlock between post-install hooks and backend readiness, with one migration owner |
| D33 | Host access uses `kubectl port-forward`; ingress/TLS and paid load balancers are deferred | Zero-cost local access on Linux and macOS; no cloud dependency |
| D34 | `update-gitops` is gated by repository variable `GITOPS_UPDATE_ENABLED` because `main` is branch-protected; the implemented M5 path is a write deploy key in the ruleset bypass (**Deploy keys**, mode **Always**), with checkout using `GITOPS_DEPLOY_KEY`; the variable is `true` and the push path is tested | Activates the chart-presence path without using an account-wide token or bypassing protection for human pushes |
| D35 | CI has a `helm` job using Helm v3.22.2 with SHA-256 checksum verification; it is the eighth required check, added to branch protection after the M4 PR passed | Blocks chart lint/render regressions on every PR and `main` push |
| D36 | Argo CD is pinned to v3.6.4, installed non-HA in namespace `argocd` with a server-side Kustomize apply, and tested on Kubernetes v1.37 | The official support matrix covers v1.37; non-HA fits single-node Minikube; server-side apply avoids the CRD size limit |
| D37 | M5 adopted the existing `task-board` Helm release instead of running `helm uninstall`; the live resources already carry the matching `app.kubernetes.io/instance=task-board` tracking label, and the 1 GiB PVC was preserved | Avoids an outage and any risk to PostgreSQL data; Helm history stays as an audit record while Argo CD becomes the operational owner |
| D38 | The Application tracks `main` with automated prune and self-heal; pre-merge demos use a temporary `m5/gitops-demo` branch and a live-only `targetRevision`/`selfHeal` patch | `main` is protected, and the live patch is never committed; the committed manifest stays on `main` |
| D39 | Argo CD is reached through `kubectl port-forward` on host port 8081; the public repository is cloned anonymously over HTTPS with no Argo credential, and Argo CD does not manage its own installation | No public UI, ingress, or extra secret; 8081 avoids the frontend's 8080; no app-of-apps keeps bootstrap ownership explicit |
| D40 | Use `prometheus-fastapi-instrumentator` 8.1.1 to expose root `/metrics` with `handler`, `method`, and `status` labels; exclude `/metrics`, `/api/health/live`, and `/api/health/ready`; cover the endpoint and exclusions with four tests | Standard FastAPI instrumentation without a sidecar; exclusions avoid self-counting and probe noise; all 18 backend tests pass |
| D41 | Use the split `prometheus-community/prometheus` 31.0.2 chart (Prometheus v3.16.0, kube-state-metrics 9.1.1, node-exporter 6.0.0) and `grafana-community/grafana` 14.8.0 (Grafana 13.4.0), bootstrapped with Helm; no Prometheus Operator/CRDs, Alertmanager, or Pushgateway | Fits the 2 CPU/4 GiB single node, avoids operator/CRD overhead, and omits alerting components with no M6 use; both are maintained charts |
| D42 | Tune resources and use no PVCs: Prometheus emptyDir 1Gi with 24h retention, Grafana without persistence, dashboard ConfigMap via the Grafana sidecar, and fixed datasource UID `prometheus` | Keeps the stack within the measured memory and storage budget and makes the dashboard reproducible; history is intentionally ephemeral |
| D43 | Pre-merge validation temporarily used local backend image `task-board-backend:m6-local` with a live-only backend patch and Argo self-heal paused, then restored the pre-M6 image and self-heal; the published M6 image will replace it after merge | The branch image is not published and `main` is protected; the temporary tag is never committed, and the post-merge build-publish, bot commit, and Argo sync should then make the app target UP |

## 3. Milestones

### Milestone 0 — Inspection and plan ✅

- [x] Inspect repository and host toolchain.
- [x] Confirm empty baseline; no destructive changes.
- [x] Propose structure, stack versions, and decisions.
- [x] Record Linux/macOS prerequisites.

### Milestone 1 — Application baseline ✅

Deliverables:

- [x] FastAPI app: config, DB session, task model, schemas, CRUD, health.
- [x] Consistent error responses; no stack traces/secrets to clients.
- [x] Alembic migration `0001_create_tasks`.
- [x] 14 backend tests (CRUD, validation, 404s, health/readiness).
- [x] React/Vite/TS UI: create, list, filter, edit, status change, delete,
      loading/error/empty states, API health badge, responsive styling.
- [x] 4 frontend tests; oxlint; production build.
- [x] `.env.example` placeholders; `.gitignore`; docs; Makefile.

Validated:

```bash
cd application/backend && uv run ruff check . && uv run ruff format --check . && uv run pytest
cd application/frontend && npm run lint && npm test && npm run build
curl http://localhost:8000/api/health        # via Vite proxy too
# create → list → patch → delete verified with curl (HTTP 201/200/204/404)
```

### Milestone 2 — Docker and Compose ✅

Execution plan and validation record:
[milestone-2-plan.md](milestone-2-plan.md) (topology, file map, image design,
and work order).

- [x] Install Docker Engine 29.9.3 + Compose v5.7.1 (owner approved).
- [x] Backend Dockerfile: multi-stage, `uv sync --frozen --no-dev`, non-root
      UID 10001.
- [x] Frontend Dockerfile: Node build stage + unprivileged Nginx runtime,
      UID 101, `/api` proxy and `/healthz`.
- [x] `docker/compose.yaml`: frontend, backend, one-shot migrate service,
      PostgreSQL 17, health checks, internal networks, named volume, ordering.
- [x] `.dockerignore` files; OCI labels; no `.env`, `dev.db`, tests, or dev
      dependencies in the backend image.
- [x] `scripts/smoke-api.sh`, Makefile Compose targets, validation evidence.
- [x] Full CRUD through Compose; Compose is the primary local path; SQLite is a
      documented fallback.

Validated on 2026-11-12:

```bash
docker compose -f docker/compose.yaml config --quiet
docker compose -f docker/compose.yaml build --pull
docker compose -f docker/compose.yaml up -d --wait --wait-timeout 180
./scripts/smoke-api.sh http://localhost:8080/api
# migration 0001_create_tasks applied before backend start
# CRUD headers: 201 / 200 / 204 / 404; camelCase timestamps present
# data survives postgres restart and plain down/up
# clean-volume startup applies the migration and serves an empty list
# backend UID 10001, frontend UID 101, runtime deps resolve from /app/.venv
```

Exit criteria met: `docker compose up` yields a working app; FR-01/FR-02 met.

### Milestone 3 — GitHub Actions CI ✅ complete

- [x] `ci.yaml`: PR + `main`; backend lint/tests; PostgreSQL service + migration
      checks + API smoke; frontend lint/tests/build; pinned actions; least
      privilege.
- [x] `security-scan.yaml`: Trivy filesystem/config scan with a documented
      HIGH/CRITICAL policy, SARIF upload, and artifact retention.
- [x] `build-publish.yaml`: main-only; native amd64/arm64 builds; Trivy scan per
      platform; GHCR publish with `sha-<full SHA>` tags and a merged multi-arch
      index; guarded GitOps values update.
- [x] Trivy policy documented in `docs/security.md`; GHCR publishing implemented
      with SHA tags; GitOps update guarded; repository settings documented in
      `docs/ci-cd.md`.
- [x] Remote PR validation: PR #1 passed all seven checks; no PR workflow logged
      in to GHCR or pushed an image.
- [x] First trusted `main` publish: both GHCR images, multi-arch manifests,
      anonymous pulls, and code-scanning uploads are verified.

#### M3 local validation (2026-12-09)

All local checks ran on the amd64 Linux host. arm64 builds and scans are
remote-only because the local Buildx driver exposes `linux/amd64`.

```bash
make ci-lint
python3 - <<'PY'   # PyYAML safe_load over .github/workflows/*.yaml
import glob
import yaml

for path in sorted(glob.glob(".github/workflows/*.yaml")):
    with open(path, encoding="utf-8") as handle:
        yaml.safe_load(handle)
    print("ok", path)
PY
make lint
make test
make frontend-build
docker compose -f docker/compose.yaml config --quiet

# PostgreSQL 17.8 container:
#   alembic upgrade head
#   alembic check
#   Uvicorn readiness poll
#   scripts/smoke-api.sh <api-base>

make scan-fs

# Per image (backend and frontend):
docker buildx build --platform linux/amd64 --load \
  -t task-board-<component>:ci application/<component>
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0 image \
  --severity HIGH,CRITICAL --ignore-unfixed task-board-<component>:ci

make compose-up
make smoke
make compose-down
```

- `make ci-lint` passed for all three workflows; PyYAML parsed all three.
- `make lint` passed; backend 14 pytest tests passed; frontend oxlint passed.
- `make test` passed; 4 Vitest tests passed.
- `make frontend-build` passed.
- `docker compose -f docker/compose.yaml config --quiet` passed.
- PostgreSQL 17.8 container: `alembic upgrade head`, `alembic check`, Uvicorn
  readiness, and `scripts/smoke-api.sh` full CRUD passed.
- `make scan-fs` (Trivy v0.77.0): 0 HIGH/CRITICAL vulnerabilities, 0 secrets,
  0 misconfigurations.
- Docker builds for `linux/amd64` passed for both images. Initial Trivy image
  scans found fixable HIGH CVEs in the Debian/Alpine runtime layers; after
  adding distro security updates to both runtime Dockerfiles, both scans report
  0 fixable HIGH/CRITICAL.
- `make compose-up`, `make smoke`, and `make compose-down` passed with the
  rebuilt images.
- Action pins were re-checked against upstream tags on 2026-12-09; CodeQL is
  pinned at v4.39.6.

**Remote validation (2026-12-09): complete.** PR #1 merged at
`3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58`; the full evidence record is
[m3-validation.md](m3-validation.md).

- PR checks: CI run
  [48323307319](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48323307319)
  and Security Scan run
  [48323307350](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48323307350)
  passed. `build-publish.yaml` did not run and no PR workflow logged in to GHCR
  or pushed an image.
- Main checks: CI run
  [48331015674](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48331015674)
  and Security Scan run
  [48331014869](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48331014869)
  passed. CI's `docker-build-scan` was skipped on `main` as designed.
- First publish: Build and Publish run
  [48331014817](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48331014817)
  passed. All four native platform jobs, both Trivy gates, and both manifest
  merges succeeded. `update-gitops` was skipped in this M3 run because the Helm
  chart was not present yet; it was activated after M4, in M5 (run 48364284636,
  bot commit `5f59a7e`).
- Published tags: `sha-3b6ba4b…` for both components, with intermediate
  `-amd64` and `-arm64` tags and no `latest`. Backend index digest
  `sha256:74744ef65bd6c69490bc7464f3958ddefa8a28783bcf64b5725e14381b32acf3`;
  frontend index digest
  `sha256:3506520cd123495c6f1a6708324eaefcefb46a80cd6fad2dfadbf636872f55a6`.
  Both manifests contain `linux/amd64` and `linux/arm64`.
- Anonymous GHCR pulls succeeded with an empty Docker configuration; both
  package pages are public.

Exit criteria met: meaningful PR checks; trusted merge published traceable
multi-arch images. M3 is complete.

### Milestone 4 — Minikube and Helm ✅ complete

- [x] Host setup docs for Docker + Minikube (Linux/macOS) with pinned Minikube
      v1.39.0, Kubernetes v1.37.0, kubectl v1.37.4, and Helm v3.22.2.
- [x] Helm chart `helm/task-board`: frontend/backend/PostgreSQL Deployments and
      StatefulSet, Services, ConfigMap, Secret references, PVC, probes,
      resources, security contexts, non-root, read-only FS where possible.
- [x] PostgreSQL in-cluster as a single-replica StatefulSet with a 1 GiB PVC;
      data survives pod deletion.
- [x] Minikube deploy: `helm install --wait` reached 3 Ready pods with the PVC
      Bound at 1 GiB.
- [x] Full CRUD smoke through `kubectl port-forward`.
- [x] `helm upgrade` reached revision 2; a backend rollout restart re-ran the
      migration init container.
- [x] Cleanup/uninstall retained the PVC; PVC and namespace deletion followed
      by a clean reinstall succeeded.
- [x] M4 deployment, setup, architecture, and validation docs updated.
- [x] M4 docs and PR reviewed and merged.
- [x] `helm` CI check added to branch-protection required checks (eighth check).

#### M4 local validation (2026-12-09)

Environment: Minikube v1.39.0, Kubernetes v1.37.0, kubectl v1.37.4, Helm
v3.22.2; profile `minikube` with the Docker driver, 2 CPUs, 4096 MiB memory,
20 GB disk, and default StorageClass `standard`.

```bash
helm lint helm/task-board
helm template task-board helm/task-board --namespace task-board
helm install task-board helm/task-board -n task-board --create-namespace --wait --timeout 10m
kubectl port-forward svc/task-board-frontend 18080:8080 -n task-board
./scripts/smoke-api.sh http://127.0.0.1:18080/api
kubectl delete pod task-board-postgresql-0 -n task-board
kubectl rollout restart deployment/task-board-backend -n task-board
helm upgrade task-board helm/task-board -n task-board --wait
helm uninstall task-board -n task-board
```

- `helm lint` passed (1 chart, 0 failed; only the informational `icon is
  recommended` message) and `helm template` passed with 8 resources rendered.
- `helm install --wait` succeeded; all 3 pods were Ready; the PVC was Bound at
  1 GiB; the init container applied migration `0001_create_tasks`.
- Full CRUD smoke passed through `kubectl port-forward`.
- Deleting `task-board-postgresql-0` preserved data and the PVC stayed Bound;
  a backend rollout restart re-ran the migration init container and became
  Ready; `helm upgrade` succeeded at revision 2.
- `helm uninstall` retained the PVC; deleting the PVC and namespace completed
  cleanup; a clean reinstall succeeded.
- Runtime UIDs were 10001 (backend), 101 (frontend), and 999 (PostgreSQL); all
  three root filesystems were read-only and `/tmp` was writable.
- Full detail: [m4-validation.md](m4-validation.md).

**Remote validation (2026-12-09): complete.** PR #3 merged at
`b46175fa4493ffb0f56ea9460216051fc65e758c`.

- Main CI run
  [48350274249](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48350274249)
  passed `backend`, `backend-postgres`, `frontend`, `compose-config`, and
  `helm`; `docker-build-scan` was skipped on `main` as designed. Security Scan
  run
  [48350276339](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48350276339)
  passed `trivy-fs`.
- Build and Publish run
  [48350274134](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48350274134)
  passed `Preflight`, all four publish jobs (backend/frontend × amd64/arm64),
  and both manifest merges. At M4 time `update-gitops` was skipped because
  `GITOPS_UPDATE_ENABLED` was unset; it was activated after M4, in M5 (run
  48364284636, bot commit `5f59a7e`).
- New tags for both components: `sha-b46175fa4493ffb0f56ea9460216051fc65e758c`,
  plus `-amd64` and `-arm64`; no `latest`. Backend index digest
  `sha256:a182d52c047eee09351c4d6b6bbe88d3d298442ee2755b13ea12fe019d754ced`;
  frontend index digest
  `sha256:bfe76bb6cbf6cd02f4f0d9490a7b51cdf8967d5c65682047c14326404312d7e3`.
  Both indexes contain `linux/amd64` and `linux/arm64`, and anonymous
  `docker buildx imagetools inspect` succeeded.
- Immediately after M4 the chart still defaulted to the M3 image SHA; the later
  M5 activation run updated both tags to `sha-29d01e4…`.

Exit criteria met: app Ready in Minikube via Helm; FR-06. M4 is complete.

### Milestone 5 — Argo CD GitOps ✅ complete and merged (post-merge verified)

- [x] Install Argo CD in Minikube; document admin access safely (no public UI).
- [x] `argocd/applications`: Application pointing at `helm/task-board`.
- [x] Demonstrate sync, drift detection, reconciliation, and Git rollback.
- [x] Document the active image-tag update flow and loop prevention.
- [x] Merge PR #6 after all nine check runs on head `fe053f5` passed, including
      the eight required checks; merge commit `ac58968` at
      `2026-12-09T19:09:01Z`.
- [x] Verify the post-merge loop: runs 48382408956, 48382408970, and 48382409383
      succeeded; bot commit `7bbcf94` touched only the values file, set both tags
      to `sha-ac589686…`, and triggered zero runs; Argo CD synced
      `main (7bbcf94)` (`Synced`/`Healthy`) with both deployments `1/1` and the
      PVC `Bound`.

Exit criteria met: a Git change produced the expected cluster state; FR-07. M5
is merged and post-merge verified on 2026-12-09.

#### M5 local validation (2026-12-09)

- Argo CD v3.6.4 is installed non-HA in namespace `argocd`; seven pods were
  Running with 0 restarts, the server and CLI report v3.6.4, and Kubernetes
  v1.37 compatibility is confirmed.
- Application `argocd/task-board` adopted the existing Helm release and tracks
  eight resources; PVC `data-task-board-postgresql-0` is Bound at 1 GiB. Helm
  history revision 4 is retained, but Helm is no longer the operational owner.
- Final state at 2026-12-09T18:41:27Z: `Synced`/`Healthy` at
  `5f59a7e82445df2336eb446d504fb6f334778493`; backend and frontend are 1/1 on
  `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40`.
- Git sync demo: commit `d993379` was detected with
  `argocd app get --refresh` and moved the Application through
  `OutOfSync`/`Synced`, setting `LOG_LEVEL=debug`; revert `c48f53c` restored
  `info`.
- Drift/self-heal demo: scaling the frontend to 2 replicas self-healed to 1. A
  temporary live `selfHeal=false` patch captured `OutOfSync`, then the policy
  was restored.
- Git rollback demo: revert `292d41a` moved both images to the M3 tags
  (`sha-3b6ba4b…`) and the smoke test passed; restore `cc56b7e` returned both
  images to the current `sha-29d01e4…` tags.
- `update-gitops` is active: Build and Publish run
  [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
  passed, and bot commit `5f59a7e` changed only `helm/task-board/values.yaml`,
  setting both tags to `sha-29d01e4…`, with zero workflow runs for that commit.
  Argo CD consumed that commit.
- Local checks passed: `helm lint`/`helm template` (8 resources), actionlint,
  Trivy filesystem scan (0 findings), the Argo Application server dry-run, and
  the final CRUD smoke.
- Full evidence: [m5-validation.md](m5-validation.md). Operations guide:
  [argocd-gitops.md](argocd-gitops.md). Plan:
  [milestone-5-plan.md](milestone-5-plan.md).

Post-merge verification (2026-12-09):

- [x] PR #6 merged by the owner at `19:09:01Z`; all nine check runs on head
      `fe053f5` passed, including the eight required checks.
- [x] Post-merge CI run 48382408956, Security Scan run 48382408970, and Build
      and Publish run 48382409383 succeeded on `ac58968`; all Build and Publish
      jobs passed, including `Update GitOps values`.
- [x] Bot commit `7bbcf94` changed only `helm/task-board/values.yaml`, set both
      tags to `sha-ac589686…`, and triggered zero workflow runs.
- [x] Argo CD history ID 4 is `main (7bbcf94)` at `19:10:54Z`; the Application
      is `Synced`/`Healthy` at `7bbcf94` with both deployments `1/1` on
      `sha-ac589686…` and PVC `data-task-board-postgresql-0` `Bound` at 1Gi.
- [x] CRUD smoke passed after the rollout against `http://127.0.0.1:18080/api`;
      final status observed at `19:12:19Z`. No direct push to `main` was made by
      us; the owner performed the merge in GitHub.

### Milestone 6 — Prometheus and Grafana ⏳ locally validated, PR pending

- [x] Backend `/metrics` with request count/latency/error rate
      (`prometheus-fastapi-instrumentator` 8.1.1): root endpoint,
      `handler`/`method`/`status` labels, probes and `/metrics` excluded, four
      metrics tests, and 18 backend tests passing.
- [x] Install Prometheus/Grafana with maintained charts and scrape the app and
      cluster: `prometheus` 31.0.2 (Prometheus v3.16.0, KSM 9.1.1, node-exporter
      6.0.0) and `grafana` 14.8.0 (Grafana 13.4.0) in `observability`; no
      Alertmanager, Pushgateway, or PVC; all pods Ready with 0 restarts.
- [x] Dashboard panels for readiness/restarts, CPU/memory, request rate,
      latency, errors, and target health; dashboard UID `task-board` has eight
      panels on datasource UID `prometheus` and returned real data.
- [x] Generate bounded CRUD traffic and verify cleanup: 86 iterations, 86
      created, 86 deleted, 0 errors, and 0 leftovers.
- [x] Document access and cleanup and measure the resource footprint:
      [monitoring.md](monitoring.md); traffic and PromQL evidence are in the
      local validation subsection and [m6-validation.md](m6-validation.md).
- [ ] M6 PR open/merge and post-merge verification (pending): publish the
      metrics image, confirm the bot commit, Argo CD sync, target UP, and
      dashboard data.
- [ ] Delete the `m6/observability` branch after merge (pending).

Exit criteria: Grafana shows real metrics; FR-08 met locally. M6 is implemented
and locally validated on 2026-12-09; merge and post-merge verification remain
pending.

#### M6 local validation (2026-12-09)

Observed on the existing Minikube v1.39.0/Kubernetes v1.37.0 cluster:

- Backend: `uv lock` and ruff passed; 18 pytest tests passed, including four
  metrics tests. Root `/metrics` exposes
  `http_requests_total`, `http_request_duration_seconds`, and
  `http_requests_inprogress` with `handler`/`method`/`status` labels and omits
  the excluded probes and `/metrics`.
- Stack: Helm `prometheus` chart 31.0.2 (Prometheus v3.16.0; KSM 9.1.1/v2.20.0;
  node-exporter 6.0.0/v1.13.1) and `grafana` chart 14.8.0 (Grafana 13.4.0). No
  Alertmanager, Pushgateway, or observability PVC; all pods Ready with 0
  restarts.
- Scrape and dashboard: the static `task-board-backend` job targets
  `task-board-backend.task-board.svc.cluster.local:8000/metrics`; it was UP
  during local-image validation. Grafana API queries returned real data for
  datasource UID `prometheus` and dashboard UID `task-board` (8 panels).
- Traffic: 86 iterations / 86 created / 86 deleted / 0 errors / 0 leftovers;
  PromQL showed about 1.7 req/s, p95 0.095s, 4xx about 0.284/s, 0 restarts,
  backend pod memory about 181MB, and observability memory about 545MB.
- Resources and final state: the Minikube container measured 2.712GiB/4GiB
  during validation and 2.186GiB/4GiB final; node requests 1290m/1244Mi and
  limits 2200m/2332Mi; no OOM and no observability PVCs. The final status at
  `2026-12-09T20:26:30Z` was Argo CD `Synced`/`Healthy` at `7bbcf94`,
  backend/frontend 1/1 on `sha-ac58968…`, and the 1Gi PVC `Bound`.
- Checks: Helm template/lint with `--kube-version 1.37.0`, dashboard server
  dry-run, actionlint, Trivy filesystem scan (0), Trivy image scan (0), and the
  final CRUD smoke passed.
- Image caveat: validation used `task-board-backend:m6-local` with a temporary
  live-only backend patch and Argo self-heal paused, then restored the pre-M6
  image and self-heal. The local tag was never committed. The app metrics
  target is therefore DOWN until the M6 image is published after merge.
- Evidence: [m6-validation.md](m6-validation.md), [monitoring.md](monitoring.md),
  and [milestone-6-plan.md](milestone-6-plan.md).

### Milestone 7 — Hardening and presentation ⏳

- [ ] Review permissions, secrets, image tags, scan thresholds, probes/resources.
- [ ] Test clean checkout + clean teardown.
- [ ] Complete architecture diagrams, troubleshooting, demo script (A–F).
- [ ] Final acceptance checklist review.

## 4. Validation matrix

| Area | Command | When |
|---|---|---|
| Backend lint/format | `uv run ruff check . && uv run ruff format --check .` | every change |
| Backend tests | `uv run pytest` | every change |
| Migration | `uv run alembic upgrade head`; Compose `migrate` service | M1+ |
| Frontend lint | `npm run lint` (Node 24) | every change |
| Frontend tests | `npm test` (Node 24) | every change |
| Frontend build | `npm run build` (Node 24) | every change |
| Workflow lint | `make ci-lint` (actionlint 1.7.12) | every workflow change |
| Security scan | `make scan-fs` (Trivy v0.77.0; vuln/secret/misconfig, HIGH/CRITICAL) | every change |
| Image build/scan | `docker buildx build --platform linux/amd64 --load`, then `aquasec/trivy:0.77.0 image --severity HIGH,CRITICAL --ignore-unfixed` | Dockerfile/base-image or workflow change, M3+ |
| Published images | GHCR `sha-<full SHA>` manifest lists amd64+arm64; anonymous pull succeeds | verified 2026-12-09 |
| Compose config/build | `docker compose -f docker/compose.yaml config --quiet && ... build --pull` | every Compose change |
| Compose runtime | `make compose-up && make smoke` | every Compose change |
| Persistence | restart postgres and plain `down`/`up`, then fetch a task | M2+ |
| Helm render | `helm lint helm/task-board && helm template task-board helm/task-board --namespace task-board` | every chart change, M4+ |
| Minikube deploy | `helm upgrade --install task-board helm/task-board -n task-board --create-namespace --wait`; `kubectl get pods,pvc -n task-board` | every chart/image change, M4+ |
| Cluster smoke | `scripts/smoke-api.sh` through `kubectl port-forward` | every helm deploy, M4+ |
| PVC persistence | delete `task-board-postgresql-0`, wait Ready, fetch the task; `helm uninstall` retains the PVC | M4+ |
| GitOps | `argocd app get task-board`; Git demo commit/revert, scale drift, self-heal, Git rollback; `./scripts/smoke-api.sh` | verified 2026-12-09: pre-merge demos and final smoke passed, PR #6 merged at `ac58968`, post-merge bot commit `7bbcf94` auto-synced with zero runs, final state `Synced`/`Healthy` at `7bbcf94` |
| Monitoring | Prometheus `task-board-backend` target UP during local-image validation; Grafana datasource `prometheus` and dashboard `task-board` (8 panels) showed real data after an 86-iteration traffic run | verified 2026-12-09; app target DOWN pre-merge until the M6 image is published |

## 5. Risks

| Risk | Mitigation |
|---|---|
| Minikube memory pressure (2 CPU/4 GiB profile on a 15 GiB host) | M6 measured the Minikube container at 2.712GiB/4GiB during validation and 2.186GiB/4GiB final; observability used about 545MB. The tuned split stack fits but headroom is limited: keep the profile, rebuild images sequentially, watch OOM events, and do not add Alertmanager, Pushgateway, or a PVC without measuring |
| App metrics target DOWN until the M6 image is published | The target was UP only with local image `task-board-backend:m6-local` and a temporary live-only patch; after restoring the pre-M6 image it is DOWN. After merge, verify build-publish publishes the metrics image, the bot commit updates `helm/task-board/values.yaml`, Argo CD syncs it, and the target returns UP before closing M6 |
| Ephemeral metrics history | Prometheus uses emptyDir 1Gi with 24h retention and Grafana has no persistence; scrape config and dashboard are in Git, but history is lost on restart and no long-term retention is claimed |
| Grafana chart deprecation | Use `grafana-community/grafana` 14.8.0 (Grafana 13.4.0), not the deprecated `grafana/grafana` 10.5.15; recheck the pin and Kubernetes v1.37 compatibility before upgrades |
| No `kubectl top`/Metrics API | The addon is unavailable, so resource evidence uses `docker stats` and cAdvisor PromQL; do not claim `kubectl top` output |
| No ingress/TLS for observability | Prometheus and Grafana are ClusterIP-only and reached through `kubectl port-forward` (9090/3000, fallbacks 19090/13000); no ingress, LoadBalancer, TLS, or public exposure |
| Minikube/Helm install requires sudo or new packages | explicit approval before host changes; document manual steps |
| PVC/hostPath permissions | StatefulSet uses fsGroup 999; non-root writes validated on the PVC; document cleanup and reinstall |
| Migration ordering | init containers wait for `pg_isready`, then run `alembic upgrade head` before the API starts; one backend replica in M4 |
| GHCR pull failures | public images/packages for demo; document pull secrets |
| GitOps publish loop | deployment-only commits excluded from build triggers; the bot commit triggered zero workflow runs |
| Fast self-heal masks `OutOfSync` | automated reconciliation can finish before a status query lands; a temporary live `selfHeal=false` patch captured `OutOfSync`, then was restored; record commands and timestamps rather than an uncaptured transition |
| Protected `main` blocks pre-merge Git demos | use a temporary `m5/gitops-demo` branch and patch only the live Application `targetRevision`; the committed manifest stays on `main`; restore and verify `main` afterwards |
| Local LoadBalancer absent | `kubectl port-forward` for M4; ingress deferred |
| Tool drift | pin versions; validate against official docs before M5/M6 |
| Scanner findings | severity policy + documented exceptions, no silent ignores |
| Base-image CVE drift | rebuild on a schedule; runtime images apply distro security updates; re-scan every build; refresh pinned base images |
| arm64 runner availability | use native `ubuntu-24.04-arm`; keep a documented amd64 fallback; per-platform caches and timeouts |
| GHCR package visibility not inherited | verify package settings after the first publish; set both packages public manually if needed |
| Branch-protection GitOps push | Active M5 path: `GITOPS_DEPLOY_KEY` is a repository-scoped write deploy key, and **Deploy keys** is on the `main` ruleset bypass with mode **Always**; the old classic rule was removed. Residual risk: any write deploy key can bypass the ruleset, so keep the deploy-key list small and rotate on exposure |
| Helm/Argo CD compatibility | still verified 2026-12-09 for M6: Argo CD v3.6.4 on Kubernetes v1.37 rendered and adopted the chart with eight resources and no diff or immutable-field errors; both M6 charts also linted/templated with `--kube-version 1.37.0`; re-validate before chart or Argo CD upgrades |
| Workflow pin drift | re-check action/tool tags and SHAs before workflow changes; `actionlint`; Dependabot deferred to M7 |

## 6. Decisions requiring owner approval

1. ~~**Docker Engine installation** on this Linux host.~~ Approved and complete
   on 2026-11-12 (Engine 29.9.3, Compose v5.7.1); since upgraded to Engine
   29.10.0, Compose v5.8.0, and Buildx v0.39.1.
2. **GitHub remote and repository settings.** The remote exists and is public.
   M3 implementation decisions are recorded as D21–D29; no further approval is
   needed for those. Branch protection was applied on 2026-12-09 with the
   required checks documented in `docs/ci-cd.md`.
3. **Minikube driver and cluster resource profile.** The Docker driver with
   2 CPUs, 4 GiB memory, a 20 GB disk, and the `standard` StorageClass was used
   for M4 local validation; no further M4 approval is needed.
4. **GitOps bot-push strategy (complete).** The write deploy key is a repository
   deploy key, **Deploy keys** is selected in the `main` ruleset bypass with
   mode **Always**, the private key is stored as `GITOPS_DEPLOY_KEY`, and the
   old classic branch-protection rule is removed. The workflow checkout uses
   that key, and `GITOPS_UPDATE_ENABLED=true`. Run 48364284636 and bot commit
   `5f59a7e` validated the path; the job is active.
5. **`helm` required check (complete).** The CI job exists and was added to
   branch protection after the M4 PR passed; `helm` is the eighth required
   check.
6. **M5 PR merge and post-merge verification (complete).** PR #6 merged at
   `2026-12-09T19:09:01Z` (merge commit `ac58968`) after all nine check runs on
   head `fe053f5` passed. The post-merge publish created bot commit `7bbcf94`,
   which changed only `helm/task-board/values.yaml`, triggered no rebuild, and
   auto-synced in Argo CD as `main (7bbcf94)` at `19:10:54Z`; the Application is
   `Synced`/`Healthy` with live image tags matching that commit. M6 monitoring
   decisions are recorded as D40–D43.
7. **Monitoring packaging (decided).** M6 uses the split
   `prometheus-community/prometheus` 31.0.2 and
   `grafana-community/grafana` 14.8.0 charts bootstrapped by Helm (D41–D42); no
   further packaging approval is needed. Moving observability under Argo CD
   remains an optional future follow-up.
8. **M6 PR open/merge and post-merge verification (pending).** Open the M6 PR,
   confirm the eight required checks pass, and merge it. Expected sequence:
   Build and Publish publishes the backend image containing `/metrics`, the bot
   commit updates `helm/task-board/values.yaml`, Argo CD syncs it, and the
   `task-board-backend` target becomes UP with dashboard data. No credential or
   admin action is expected; the `grafana-admin` Secret is local-only and not in
   Git. Record the run ID, bot SHA, Argo revision, target health, and dashboard
   query result. Deleting `m6/observability` after merge is also pending.
