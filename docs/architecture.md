# Architecture

## 1. System context

The platform demonstrates one code change travelling from Git to a monitored
Kubernetes workload. The business domain (a task board) is intentionally small.

Delivery path: pull request → CI validation → merge to `main` → image
build/scan → GHCR → GitOps values commit → Argo CD → Minikube.

```text
PR ──▶ CI validation ──▶ merge to main ──▶ build + scan ──▶ GHCR
                                                             │
                                                             ▼
                                                   GitOps values commit
                                                   (image tag, not built)
                                                             │
                                                             ▼
                                                  Argo CD ──▶ Minikube
                                                                  │
                                                                  ▼
                                                         Prometheus / Grafana
```

In the M5 target state, Argo CD reconciles the Helm chart from Git, and Minikube
pulls the referenced immutable image from GHCR. Argo CD is not installed yet at
this commit; installing and configuring it is the M5 implementation step.

## 2. Application components

| Component | Technology | Responsibility |
|---|---|---|
| Frontend | React 19 + Vite + TypeScript | Task UI, filters, health badge |
| Backend | FastAPI (Python 3.12) | REST API, validation, probes, metrics |
| Database | PostgreSQL 17 | Task persistence, migrations via Alembic |
| Reverse proxy | Unprivileged Nginx | Serves the SPA, proxies `/api` to the backend |

Local development serves the SPA with Vite and proxies `/api` to
`http://localhost:8000`. Compose and Kubernetes use the Nginx container so the
browser always calls the same origin.

## 3. Request flow

```text
Browser ──GET /──────────────▶ Nginx/SPA
Browser ──GET /api/tasks─────▶ Backend ──SQL──▶ PostgreSQL
Browser ──GET /api/health────▶ Backend ──SELECT 1──▶ PostgreSQL
Prometheus ──GET /metrics────▶ Backend
kubelet ──GET /api/health/live, /api/health/ready──▶ Backend
```

## 4. Local Compose topology

`docker/compose.yaml` is the supported local runtime. It mirrors the Kubernetes
shape without requiring a cluster.

```text
Browser :8080
    │
    ▼
frontend (Nginx, UID 101) ──/api──▶ backend (Uvicorn, UID 10001)
                                          │
                                          ▼
                                     postgres :5432 (internal only)

migrate (same backend image, one-shot) ──alembic upgrade head──▶ postgres
```

| Service | Published | Purpose |
|---|---|---|
| `frontend` | `8080` | Production SPA build; same-origin `/api` proxy; `/healthz` |
| `backend` | none | API, readiness/liveness, OpenAPI; non-root |
| `migrate` | none | Runs migrations once, then exits before the API starts |
| `postgres` | none | PostgreSQL 17 with the named volume `task-board_pgdata` |

- `edge` network: frontend ↔ backend.
- `data` network (internal): backend/migrate ↔ PostgreSQL.
- Startup order is enforced with health checks:
  `postgres` → `migrate` completes → `backend` ready → `frontend`.
- The API never runs migrations at startup. After adding a migration, rerun the
  one-shot service explicitly.
- The browser uses one origin, so CORS is not required for normal Compose use.

## 5. Kubernetes topology (M4)

`helm/task-board` deploys the same workload to Minikube as release `task-board`
in namespace `task-board`. The values contract is `.backend.image.tag` and
`.frontend.image.tag`; both reference published immutable `sha-<full SHA>`
images.

```text
Browser :8080
    │ kubectl port-forward
    ▼
task-board-frontend Service (ClusterIP :8080)
    │
    ▼
frontend Deployment (Nginx, UID 101, read-only root FS)
    │ /api
    ▼
task-board-backend Service (ClusterIP :8000)
    │
    ▼
backend Deployment (Uvicorn, UID 10001)
    ├─ init: wait-for-postgres (pg_isready)
    ├─ init: alembic upgrade head
    └─ app container
    │
    ▼
task-board-postgresql headless Service (:5432)
    │
    ▼
PostgreSQL StatefulSet (UID 999)
    └─ 1Gi PVC
```

- Backend init containers wait for PostgreSQL with `pg_isready`, then run
  `alembic upgrade head`; the app container starts after migrations succeed.
- The migration is intentionally an init container, not a post-install Helm
  hook: `helm install --wait` can wait for backend readiness before
  post-install hooks, which would deadlock.
- `kubectl port-forward svc/task-board-frontend 8080:8080 -n task-board` is the
  supported host path. Ingress and TLS are deferred.
- Security: workloads run as non-root UIDs (frontend 101, backend 10001,
  PostgreSQL 999) with read-only root filesystems and writable emptyDirs/PVC,
  dropped capabilities, and `RuntimeDefault` seccomp. The committed Secret is
  demo-only.
- Deployment steps are in [kubernetes-deployment.md](kubernetes-deployment.md);
  local Minikube evidence is in [m4-validation.md](m4-validation.md).

## 6. API

| Method | Path | Purpose | Success |
|---|---|---|---|
| GET | `/api/health` | Human-readable health + dependency checks | 200 (degraded still 200) |
| GET | `/api/health/live` | Process liveness (no DB dependency) | 200 |
| GET | `/api/health/ready` | Readiness including PostgreSQL | 200 or 503 |
| GET | `/api/tasks` | List tasks, newest first | 200 |
| POST | `/api/tasks` | Create a task | 201 |
| GET | `/api/tasks/{id}` | Fetch one task | 200 |
| PATCH | `/api/tasks/{id}` | Partial update (title/description/status) | 200 |
| DELETE | `/api/tasks/{id}` | Delete a task | 204 |

- JSON is camelCase (`createdAt`, `updatedAt`); Python stays snake_case.
- Validation errors use FastAPI's 422 shape; not-found errors use
  `{"detail": "Task not found"}`.
- Database failures return `503 {"detail": "Database temporarily unavailable"}`
  without driver details or stack traces.
- OpenAPI: `/api/openapi.json`; interactive docs: `/api/docs`.

## 7. Data model

```text
tasks
  id           UUID        primary key (generated in Python)
  title        varchar(200) not null, non-blank
  description  text         nullable, whitespace normalized to NULL
  status       varchar(20)  not null, one of: todo | in-progress | done
  created_at   timestamptz  not null, default CURRENT_TIMESTAMP
  updated_at   timestamptz  not null, default CURRENT_TIMESTAMP, updated on write
```

`status` is stored as a string with a Python `StrEnum` and SQLAlchemy
`Enum(native_enum=False)` so the schema is portable to SQLite for tests. Index:
`ix_tasks_status`. Migration: `migrations/versions/0001_create_tasks.py`.

## 8. Configuration

| Variable | Default | Used by |
|---|---|---|
| `DATABASE_URL` | `postgresql+psycopg://taskboard:taskboard@localhost:5432/taskboard` | API, Alembic |
| `CORS_ORIGINS` | `http://localhost:5173,http://127.0.0.1:5173` | API |
| `APP_ENV` | `development` | API metadata |
| `LOG_LEVEL` | `info` | API logging |
| `DB_CONNECT_TIMEOUT` | `3` | PostgreSQL connection timeout |
| `VITE_API_BASE_URL` | `/api` | Frontend build/runtime |
| `POSTGRES_USER` / `POSTGRES_PASSWORD` / `POSTGRES_DB` | `taskboard` | Compose PostgreSQL and derived `DATABASE_URL` |
| `APP_PORT` | `8080` | Host port for the Compose frontend |
| `BACKEND_UPSTREAM` | `backend:8000` | Nginx `/api` proxy target |
| `GIT_SHA` / `APP_VERSION` | `local` / `0.1.0` | Local image metadata; CI replaces `GIT_SHA` |

Real values belong in untracked `.env` files or Kubernetes Secrets/ConfigMaps.
Compose reads `docker/.env` (ignored); `docker/.env.example` holds demo-only
placeholders. The defaults are not production credentials.

## 9. Delivery design

M3 implements the GitHub Actions half of this flow. M4 adds the Helm chart and
local Minikube deployment; Argo CD reconciliation is M5.

1. PRs run `ci.yaml`: backend lint/tests, a PostgreSQL migration and API smoke
   test, frontend lint/tests/build, an amd64 Docker build with a Trivy image
   gate, and Compose validation. `security-scan.yaml` adds a blocking Trivy
   filesystem, secret, and misconfiguration scan plus SARIF.
2. Pushes to `main` run the same validation and `build-publish.yaml`. The
   publish workflow is main-only and guarded by
   `github.ref == 'refs/heads/main'`, so a feature-branch dispatch cannot push.
3. Each component is built natively on `ubuntu-24.04` (amd64) and
   `ubuntu-24.04-arm` (arm64). Each platform image is scanned with Trivy before
   it is pushed as `sha-<full SHA>-amd64` or `sha-<full SHA>-arm64`. A merge job
   combines the scanned platform images into the multi-arch
   `sha-<full SHA>` manifest. QEMU is not used. The M4 chart deploys these
   published immutable images.
4. Only the `publish` and `merge` jobs receive `packages: write`; PR workflows
   never log in to GHCR and never push. `update-gitops` is the only job with
   `contents: write`.
5. The chart exists, and the GitOps values update is active in M5:
   `update-gitops` is gated by `GITOPS_UPDATE_ENABLED=true` and pushes with the
   `GITOPS_DEPLOY_KEY` write deploy key; **Deploy keys** is on the `main`
   ruleset bypass list with mode **Always**. It rewrites
   `.backend.image.tag` and `.frontend.image.tag` and commits as
   `github-actions[bot]`. Build and Publish run
   [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
   exercised the path; bot commit `5f59a7e` changed only the values file and set
   both tags to `sha-29d01e4…`.
6. Loop prevention: `build-publish.yaml` ignores `helm/**`, `argocd/**`,
   `docs/**`, and Markdown-only pushes; the bot commit ends in `[skip ci]`. A
   deploy-key push is an external SSH push and can trigger workflows, so both
   guards are required, not optional.
7. Argo CD reconciles the Helm chart from Git; installing and configuring it is
   the M5 implementation step, and it is not running yet at this commit. The M4
   chart and the active values update are ready for it. `kubectl` edits are
   drift and are reverted (or demonstrated and reconciled).
8. Deployment uses the immutable full-SHA tag; `latest` is never produced.
9. Rollback = revert the Git commit or set the values to a previously published
   immutable tag.

The runtime Dockerfiles apply distro security updates during the image build so
the Trivy gate does not fail on fixable base-image CVEs. The trade-off is
package drift between builds; every build is re-scanned and base-image refreshes
remain part of maintenance.

M3 was validated end-to-end on 2026-12-09. PR #1 merged as `3b6ba4b`; the first
trusted `main` publish produced public multi-arch backend and frontend images
at `sha-3b6ba4b…`. See [m3-validation.md](m3-validation.md) for the evidence.

M4 was validated locally on Minikube: chart lint/template, install with all pods
Ready, CRUD smoke through port-forward, and PVC persistence across a PostgreSQL
pod restart. No M4 PR or remote validation is claimed; the local evidence is in
[m4-validation.md](m4-validation.md).

## 10. Observability design

- Backend exposes `/metrics` (Milestone 6) for request count, latency, and error
  rate.
- Kubernetes/node metrics come from the cluster's Prometheus installation.
- Probes feed pod readiness/restart panels.
- Dashboards are only claimed working once Prometheus targets are UP and panels
  show collected data.

## 11. Key decisions and trade-offs

See the decision table in
[implementation-plan.md](implementation-plan.md#decisions). Notable trade-offs:

- **Sync SQLAlchemy** keeps code and migrations approachable; throughput is not
  a goal for this demo.
- **Single repository** simplifies the course workflow; a separate GitOps repo
  remains possible later.
- **PostgreSQL in-cluster with a PVC** is free and self-contained, but is not a
  production HA database.
- **Terraform is optional** until a genuine, cost-free resource exists.
