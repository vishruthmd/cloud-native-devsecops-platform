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
                             ┌───────────────────────────────┴───────────────┐
                             ▼                                               ▼
              task-board namespace (Argo-managed)            observability namespace (Helm)
              React ──▶ FastAPI ──▶ PostgreSQL                Prometheus ──▶ Grafana
                              │ /metrics :8000                        ▲
                              └───────────────────────────────────────┘
                                 static app scrape + cluster metrics
                                 (kube-state-metrics, node-exporter, kubelet/cAdvisor)

Host: :9090 -> Prometheus, :3000 -> Grafana (port-forward only)
```

Argo CD v3.6.4 is installed non-HA in the `argocd` namespace and reconciles the
`helm/task-board` chart from `main` into the `task-board` namespace; Minikube
pulls the referenced immutable images from GHCR. The Application is
`Synced`/`Healthy` at revision `7bbcf94…`, with the backend and frontend on
`sha-ac589686…`; the M5 pre-merge demos ended at `5f59a7e…` on
2026-12-09T18:41:27Z. Argo CD is bootstrapped manually and does not manage its
own installation. Operations are in [argocd-gitops.md](argocd-gitops.md);
evidence is in [m5-validation.md](m5-validation.md).

Milestone 6 adds the observability plane in the `observability` namespace.
Prometheus scrapes the backend's root `/metrics` endpoint plus cluster state and
node/container metrics; Grafana reads Prometheus through datasource UID
`prometheus` and provisions dashboard `task-board`. The stack is
Helm-bootstrapped rather than Argo-managed, and host access is port-forward only.
M6 is implemented and locally validated on `m6/observability`; its PR is
pending.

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

## 5. Kubernetes topology (M4–M6)

`helm/task-board` renders the workload; the Argo CD Application
`task-board` in the `argocd` namespace is the steady-state owner. It tracks
`main` at path `helm/task-board` with release name `task-board` in namespace
`task-board`. The values contract is `.backend.image.tag` and
`.frontend.image.tag`; both reference published immutable `sha-<full SHA>`
images.

```text
namespace argocd: Argo CD v3.6.4 (manual bootstrap, not self-managed)
    │ Application task-board watches GitHub: helm/task-board @ main
    ▼
namespace task-board: eight chart resources
    │ pull immutable sha-<full SHA>
    ▼
GHCR backend/frontend images
```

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
- Adoption and ownership: the Application adopted the existing Helm release
  without `helm uninstall` and tracks eight resources (ConfigMap, Secret, three
  Services, two Deployments, and the StatefulSet). The PVC
  `data-task-board-postgresql-0` comes from the StatefulSet's
  `volumeClaimTemplates` and is not tracked by Argo CD. Helm history remains at
  revision 4 as a frozen audit record, but Helm is no longer the operational
  owner; do not run `helm upgrade`, `helm rollback`, or `helm uninstall` without
  owner approval. Operations are in [argocd-gitops.md](argocd-gitops.md).

### Observability namespace (M6)

M6 adds a separate namespace bootstrapped with the Helm releases `prometheus`
and `grafana`. It has no Prometheus Operator and no custom resources;
Prometheus uses native static scrape configuration.

```text
namespace observability
├─ Prometheus (chart 31.0.2, Prometheus v3.16.0)
│  ├─ static job task-board-backend
│  │    -> task-board-backend.task-board.svc.cluster.local:8000/metrics
│  ├─ kube-state-metrics 9.1.1 (v2.20.0)
│  ├─ node-exporter 6.0.0 (v1.13.1)
│  └─ kubelet/cAdvisor (chart default)
├─ Grafana (chart 14.8.0, Grafana v13.4.0)
│  ├─ datasource UID prometheus
│  └─ sidecar -> ConfigMap task-board-dashboard
└─ grafana-admin Secret (local only)

Host :9090 -> svc/prometheus-server:80
Host :3000 -> svc/grafana:80
```

- The application target is a static scrape job, not a ServiceMonitor.
- Kube-state-metrics supplies deployment, pod, and restart state; node-exporter
  supplies node metrics; the chart's kubelet/cAdvisor job supplies container CPU
  and memory.
- Alertmanager and Pushgateway are disabled.
- No observability PVC exists: Prometheus uses a 1Gi `emptyDir` with 24h
  retention, and Grafana uses `emptyDir`. History is lost on restart.
- Access is port-forward only; there is no ingress, TLS, or LoadBalancer.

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

M3 implements the GitHub Actions half of this flow, M4 adds the Helm chart and
local Minikube deployment, M5 implements Argo CD reconciliation, and M6 adds
backend instrumentation plus the locally bootstrapped observability plane. M5
remains merged and post-merge verified as PR #6 at `ac58968`, with its
publish-to-sync loop verified.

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
   `sha-<full SHA>` manifest. QEMU is not used. The chart deploys these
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
   exercised the path; bot commit `5f59a7e` changed only the values file, set
   both tags to `sha-29d01e4…`, and triggered zero workflow runs for that
   commit.
6. Loop prevention: `build-publish.yaml` ignores `helm/**`, `argocd/**`,
   `docs/**`, and Markdown-only pushes; the bot commit ends in `[skip ci]`. A
   deploy-key push is an external SSH push and can trigger workflows, so both
   guards are required, not optional.
7. Argo CD v3.6.4 reconciles the Helm chart from Git and is the steady-state
   owner of the adopted release. It watches `helm/task-board` on `main`, renders
   the chart, and applies the eight resources. The Application itself is
   bootstrapped manually and is not self-managed. `kubectl` edits are drift and
   are reverted (or demonstrated and reconciled). Argo CD consumed bot commit
   `5f59a7e` as desired state during M5 adoption, and post-merge bot commit
   `7bbcf94` after the M5 merge set both image tags to `sha-ac589686…`.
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
pod restart. It merged as [PR #3](https://github.com/vishruthmd/cloud-native-devsecops-platform/pull/3)
at `b46175f`; its CI, security, and publish runs succeeded on `main`, including
publication of the `sha-b46175f…` images. Evidence is in
[m4-validation.md](m4-validation.md).

M5 was validated locally on 2026-12-09 and merged as
[PR #6](https://github.com/vishruthmd/cloud-native-devsecops-platform/pull/6) at
`2026-12-09T19:09:01Z` (merge commit `ac58968`); all nine check runs on head
`fe053f5` passed, including the eight required checks. Argo CD v3.6.4 was
installed non-HA on Kubernetes v1.37.0, and its seven pods were Running with zero
restarts. It adopted the existing release without `helm uninstall`: eight
resources were tracked, the PostgreSQL PVC stayed `Bound` at 1 GiB, and Helm
history remained at revision 4 but frozen. A Git change set `LOG_LEVEL=debug`
and synced; the revert restored `info`; a manual scale to two frontend replicas
self-healed to one; a Git rollback to the M3 tags (`sha-3b6ba4b…`) passed smoke
and was reverted. The pre-merge state was `Synced`/`Healthy` on `5f59a7e…` with
`sha-29d01e4…` images.

After the merge, CI run 48382408956, Security Scan run 48382408970, and Build
and Publish run 48382409383 succeeded on `ac58968`; the publish created bot
commit `7bbcf94`, which changed only `helm/task-board/values.yaml`, set both tags
to `sha-ac589686…`, and triggered zero workflow runs. Argo CD history ID 4
synced `main (7bbcf94)` at `19:10:54Z`; the Application is `Synced`/`Healthy`
with both deployments `1/1` on `sha-ac589686…` and the PVC `Bound` at 1Gi. CRUD
smoke passed after the rollout. Branch protection and the eight required checks
were unchanged. Full evidence is in [m5-validation.md](m5-validation.md).

M6 is implemented and locally validated on `m6/observability`; its PR is
pending, and M7 is next. It adds the root `/metrics` endpoint and a separately
bootstrapped observability plane, but it does not change the image-tag loop or
Argo CD ownership: `task-board` remains the only Argo-managed application, and
Prometheus/Grafana are Helm releases in `observability`. M6 also leaves branch
protection and the eight required checks unchanged. Local checks covered
`uv lock`, ruff, and 18 passing pytest tests; Helm lint/template against
Kubernetes 1.37.0; a server-side dry-run of the dashboard kustomization;
actionlint; Trivy filesystem and image scans with zero findings; and a final
CRUD smoke. The unpublished M6 image caveat and post-merge expectation are in
section 10. No PR checks are claimed; full local evidence is in
[m6-validation.md](m6-validation.md).

## 10. Observability design

M6 is implemented and locally validated on `m6/observability`; the PR is
pending. The design fits the single-node 4GiB Minikube profile and uses no paid
service.

- **Application metrics.** The backend exposes root `/metrics` through
  `prometheus-fastapi-instrumentator` 8.1.1. Request counters carry `handler`,
  `method`, and grouped `status` labels; latency histograms carry `handler` and
  `method`. `/metrics`, `/api/health/live`, and `/api/health/ready` are excluded
  to avoid self-counting and probe noise. Nginx does not proxy the endpoint;
  Prometheus scrapes the backend Service directly at `:8000/metrics`.
- **Prometheus.** The `prometheus-community/prometheus` 31.0.2 chart runs
  Prometheus v3.16.0 with kube-state-metrics 9.1.1 (v2.20.0) and node-exporter
  6.0.0 (v1.13.1). Alertmanager and Pushgateway are disabled. There is no
  Prometheus Operator or CRD; the app uses static scrape job
  `task-board-backend`, and cluster metrics come from kube-state-metrics,
  node-exporter, and the chart's kubelet/cAdvisor job.
- **Grafana.** The `grafana-community/grafana` 14.8.0 chart runs Grafana 13.4.0
  with a dashboard sidecar and datasource UID `prometheus`. Dashboard UID
  `task-board`, title `Task Board — Application and Cluster`, has eight panels:
  request rate, p95 latency, 5xx ratio, ready replicas, scrape target, pod
  restarts, pod CPU, and pod memory. Admin credentials come from the local-only
  `grafana-admin` Secret and are not in Git.
- **Storage and access.** The stack creates no PVC. Prometheus uses a 1Gi
  `emptyDir` with 24-hour retention, and Grafana uses `emptyDir`; history is
  intentionally lost on restart. Both Services are ClusterIP, with host access
  only through port-forwards 9090 (Prometheus) and 3000 (Grafana). There is no
  ingress, TLS, or LoadBalancer.
- **Traffic evidence.** The bounded `scripts/generate-traffic.sh` run
  (`make traffic`) executed 86 iterations: 86 tasks created, 86 deleted, 0
  errors, and 0 leftovers. Live PromQL returned about 1.7 req/s, p95 0.095s, and
  a 4xx rate of about 0.284/s; pod restarts stayed at 0. The 4xx came from a real
  missing-UUID request, not fabricated data.
- **Resource use.** During validation the Minikube container used 2.712GiB of
  4GiB; after restoring the original app image it used 2.186GiB. Application pod
  memory was about 181MB, and observability memory was about 545MB. No OOM
  events occurred, and all observability pods reported 0 restarts.

**Pre-merge image caveat.** The Git-tracked backend image `sha-ac58968…` predates
M6 and has no `/metrics`. Local validation built
`task-board-backend:m6-local`, patched only the live Deployment, confirmed the
app target UP, and restored the original image. After the restore Prometheus
showed 9 targets: 8 up and 1 down (the `task-board-backend` target). That is
expected before the M6 image is published, not a failure of the monitoring
stack: after the PR merges, the post-merge publish workflow produces the M6
image and Argo CD syncs it, making the target UP. Do not commit a local tag or
leave a live patch. The final app state remained Argo `Synced`/`Healthy` at
`7bbcf94`, deployments `1/1` on `sha-ac58968…`, the PVC `Bound` at 1Gi, and the
final CRUD smoke passed.

M6 local evidence (traffic, targets, dashboard, resource use, and static checks)
is in [m6-validation.md](m6-validation.md). No PR checks or remote validation
are claimed; the PR is pending. M5 remains merged and post-merge verified in
[m5-validation.md](m5-validation.md).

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
