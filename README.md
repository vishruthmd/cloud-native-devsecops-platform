# Cloud-Native DevSecOps Delivery Platform

An end-to-end delivery platform around a deliberately small workload: a **React +
TypeScript** task board, a **FastAPI** REST API, and **PostgreSQL**, shipped
through GitHub Actions, GHCR, Helm, Argo CD, Trivy, Prometheus, and Grafana on
Minikube — with no paid cloud infrastructure.

> **Status:** Milestones 1–5 are merged and post-merge verified. M5 installed
> Argo CD v3.6.4, adopted the existing `task-board` Helm release, and validated
> Git sync, drift self-heal, and Git rollback on Minikube; PR #6 merged at
> `ac58968`, and bot commit `7bbcf94` auto-synced with the Application
> `Synced`/`Healthy`. Milestone 6 — Prometheus and Grafana monitoring — is
> implemented and locally validated on `m6/observability`; its PR is pending.
> M7 is next. Docker Compose remains the primary local runtime. See
> [the implementation plan](docs/implementation-plan.md), [the M6
> plan](docs/milestone-6-plan.md), [the monitoring guide](docs/monitoring.md),
> [Argo CD operations](docs/argocd-gitops.md), and the [M5](docs/m5-validation.md),
> [M6](docs/m6-validation.md), [M4](docs/m4-validation.md), and
> [M3](docs/m3-validation.md) evidence.

## What works today

| Capability | Status |
|---|---|
| Task CRUD API with validation, consistent errors, OpenAPI docs | ✅ implemented + tested |
| Liveness, readiness, and human-readable health endpoints | ✅ implemented + tested |
| Prometheus `/metrics` endpoint with handler/method/status labels | ✅ implemented + tested (instrumentator 8.1.1) |
| React UI with loading/error states, filters, edit/delete, health badge | ✅ implemented + tested |
| PostgreSQL schema + Alembic migration | ✅ validated against PostgreSQL 17 |
| Backend tests (`pytest`, 18 tests) and lint (`ruff`) | ✅ passing |
| Frontend tests (Vitest/RTL, 4 tests), lint (`oxlint`), production build | ✅ passing |
| Dockerfiles, Compose, health checks, persistent PostgreSQL volume | ✅ implemented + validated |
| Helm chart for frontend, backend, PostgreSQL, Services, ConfigMap, Secret, PVC, probes, resources, non-root/read-only security contexts | ✅ implemented + validated locally and on PR/main |
| Minikube deployment, full CRUD smoke, PostgreSQL PVC persistence | ✅ validated locally + PR/main passed |
| GitHub Actions PR/`main` validation (backend, PostgreSQL migration + smoke, frontend, Compose) | ✅ implemented + local + remote PR/main passed |
| Trivy filesystem, secret, and misconfiguration scan | ✅ implemented + local + remote passed; HIGH/CRITICAL gate |
| Docker image builds + Trivy image scans (amd64/arm64) | ✅ amd64/arm64 built, scanned, and published |
| GHCR multi-arch publishing on `main` with `sha-<full SHA>` tags | ✅ trusted `main` publishes validated (M3–M5); no `latest` |
| Automated image-tag GitOps commit (`update-gitops`, deploy-key bypass) | ✅ active; runs 48364284636 and 48382409383 validated |
| Argo CD GitOps (v3.6.4): adopted Helm release, automated sync, drift self-heal, Git rollback | ✅ implemented + validated; PR #6 merged, post-merge loop verified |
| Prometheus/Grafana monitoring, app and cluster scraping, provisioned dashboard | ✅ implemented + locally validated (M6 PR pending); app target is DOWN until the M6 image is published |

## Architecture

```text
Developer ──push/PR──▶ GitHub (repo + Actions) ──▶ GHCR (immutable SHA tags)
                             │                              │
                             │ helm/task-board @ main       │ pull
                             ▼                              ▼
                   Minikube: Argo CD ──sync──▶ task-board namespace
                                                    │
                          ┌─────────────────────────┼───────────────────────┐
                          ▼                         ▼                       ▼
                     React (Nginx) ──/api──▶ FastAPI ────────────────▶ PostgreSQL
                                                │ /metrics :8000
                                                ▼
                          observability namespace: Prometheus ──▶ Grafana
                                                ▲                 (dashboard `task-board`)
                                                │
                          cluster metrics: kube-state-metrics, node-exporter, kubelet/cAdvisor

Host: :9090 port-forward -> Prometheus; :3000 port-forward -> Grafana
```

Argo CD v3.6.4 reconciles the chart from Git; it is not a future step. Details
are in [docs/architecture.md](docs/architecture.md).

## Repository layout

```text
application/
  backend/     FastAPI, SQLAlchemy, Alembic, uv-managed dependencies, Dockerfile
  frontend/    React, Vite, TypeScript, Vitest, Dockerfile, Nginx config
docs/          Architecture, setup, milestone plans, operations
docker/        Compose topology and local environment template
scripts/       Shared smoke-test and bounded traffic scripts
helm/          Task Board Helm chart (M4); Argo CD renders it in M5
argocd/        Pinned Argo CD install and the task-board Application (M5)
observability/ Prometheus/Grafana pinned values, namespace, and dashboard (M6)
.github/       GitHub Actions workflows (CI, security scan, build/publish)
```

## Run it with Docker Compose (primary)

Prerequisites: Docker Engine with the Compose plugin. See the
[Linux](docs/setup-linux.md) or [macOS](docs/setup-macos.md) setup guide. After
adding your user to the `docker` group, run `newgrp docker` or log out and back
in before using `make compose-*` without sudo.

```bash
# Optional: copy when overriding demo values or the published port.
cp docker/.env.example docker/.env

make compose-up
```

Open <http://localhost:8080>. API docs are at
<http://localhost:8080/api/docs>; the health badge uses `/api/health` through the
same-origin Nginx proxy. Task data lives in the named volume
`task-board_pgdata`.

```bash
make smoke          # health + full CRUD through http://localhost:8080/api
make compose-ps     # service status and health
make compose-logs   # follow logs
make compose-down   # stop the stack, keep PostgreSQL data
make compose-reset  # stop the stack and delete the data volume
```

Only the frontend is published to the host. The backend and PostgreSQL stay on
internal Compose networks, and both application containers run as non-root.

A one-shot `migrate` service runs `alembic upgrade head` before the API starts.
After adding a migration to an already running checkout, rerun it explicitly:

```bash
docker compose -f docker/compose.yaml run --rm migrate
```

### Docker-free fallback (SQLite)

This path exists for environments without Docker. SQLite is test/smoke-only and
not the supported runtime. Use two terminals from the repository root.

**Terminal 1 — API**

```bash
make backend-run-sqlite
```

**Terminal 2 — UI**

```bash
nvm use 24
make frontend-run
```

Open <http://localhost:5173>. Data is stored in `application/backend/dev.db`
(gitignored); delete that file to start fresh.

### Host-run PostgreSQL (optional)

For application development without containers, start PostgreSQL separately and
use the backend's local environment file:

```bash
cd application/backend
uv sync --frozen
cp .env.example .env
uv run alembic upgrade head
uv run uvicorn app.main:app --reload --port 8000
```

Then start the frontend with `make frontend-run`.

## Run it on Minikube (M4/M5)

Prerequisites: Docker, Minikube v1.39.0 with Kubernetes v1.37.0, kubectl
v1.37.4, Helm v3.22.2 for a fresh manual install, and Argo CD v3.6.4 for GitOps
reconciliation. See the [Kubernetes deployment guide](docs/kubernetes-deployment.md)
for chart values, persistence, Argo CD ownership, troubleshooting, and
validation details, plus the [Linux](docs/setup-linux.md) or
[macOS](docs/setup-macos.md) setup guide.

```bash
minikube start --driver=docker --cpus=2 --memory=4096 --disk-size=20g --kubernetes-version=v1.37.0
```

A fresh cluster can still be bootstrapped directly with Helm:

```bash
helm install task-board helm/task-board -n task-board --create-namespace --wait --timeout 10m
```

The supported M5 steady state is Argo CD, which adopts an existing release or
installs the chart from Git. Do not keep operating the release with Helm after
adoption.

### GitOps with Argo CD (M5)

Install the pinned non-HA Argo CD v3.6.4, wait for its control plane, then apply
the bootstrap Application:

```bash
kubectl apply --server-side --force-conflicts -k argocd/install
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
kubectl apply -f argocd/applications/task-board.yaml
```

The Application tracks `main`, path `helm/task-board`, release name
`task-board`, and destination namespace `task-board`, with automated sync,
prune, self-heal, and `CreateNamespace=true`. In this environment it adopted the
existing Helm release without reinstalling it. Eight resources are tracked; the
PostgreSQL PVC is not tracked by Argo CD, and Helm history remains as a frozen
audit record. Helm is no longer the operational owner.

Port-forward the Argo CD server on 8081 (the frontend uses 8080):

```bash
kubectl -n argocd port-forward svc/argocd-server 8081:443
```

Open <https://localhost:8081> with the self-signed certificate. Retrieve the
admin password into a shell variable only; never echo, paste, or commit it. See
[Argo CD operations](docs/argocd-gitops.md) for login, sync, drift, and rollback
procedures.

Port-forward the application on 8080 and run the shared CRUD smoke test as
before:

```bash
kubectl port-forward svc/task-board-frontend 8080:8080 -n task-board
./scripts/smoke-api.sh http://localhost:8080/api
```

Port-forward is the supported host path; there is no ingress or TLS.

To clean up, delete the Application without cascading to the workloads, then
remove Argo CD separately. Only delete the application namespace and PVC when
data loss is intended:

```bash
kubectl delete -f argocd/applications/task-board.yaml  # Application record only; keeps workloads and PVC
# alternative with the CLI:
# argocd app delete task-board --cascade=false
kubectl delete namespace argocd

# Intentional data loss only:
kubectl delete pvc data-task-board-postgresql-0 -n task-board
kubectl delete namespace task-board
```

Do not run `helm uninstall` on the adopted release. If you installed with Helm
and never adopted it in Argo CD, `helm uninstall task-board -n task-board`
remains valid and retains the PostgreSQL PVC. See the
[deployment guide](docs/kubernetes-deployment.md) for the full cleanup and
troubleshooting procedure.

## Monitoring with Prometheus and Grafana (M6)

M6 adds a root `/metrics` endpoint to the backend
(`prometheus-fastapi-instrumentator` 8.1.1), pinned Prometheus and Grafana
releases in the `observability` namespace, a static scrape of the backend
Service, cluster metrics from kube-state-metrics, node-exporter, and
kubelet/cAdvisor, and one provisioned dashboard. The stack is implemented and locally validated on
`m6/observability`; the PR is pending and M7 is next. There is no ingress, TLS,
or paid observability service, and the stack has no PVC; Prometheus history is
ephemeral.

The Git-tracked backend image (`sha-ac58968…`) predates M6 and does not serve
`/metrics`. Local validation temporarily patched the Deployment to
`task-board-backend:m6-local`, confirmed the `task-board-backend` target UP, and
then restored the original image. After the restore Prometheus showed 9 targets:
8 up and 1 down, the `task-board-backend` target. That is the expected gap before
the M6 image is published. After the M6 PR merges, the normal post-merge publish
workflow supplies the M6 image and Argo CD syncs it, making the target UP. Do
not leave a local image patch in place.

Install the pinned releases and dashboard. The Grafana admin Secret is local
only, and its generated password must never be echoed or committed:

```bash
kubectl apply -f observability/namespace.yaml
GRAFANA_ADMIN_PASSWORD="$(openssl rand -base64 24)"
kubectl -n observability create secret generic grafana-admin \
  --from-literal=admin-user=admin \
  --from-literal=admin-password="$GRAFANA_ADMIN_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -
unset GRAFANA_ADMIN_PASSWORD

helm repo add prometheus-community \
  https://prometheus-community.github.io/helm-charts --force-update
helm upgrade --install prometheus prometheus-community/prometheus \
  --version 31.0.2 -n observability \
  -f observability/prometheus/values.yaml --wait --timeout 10m
helm upgrade --install grafana oci://ghcr.io/grafana-community/helm-charts/grafana \
  --version 14.8.0 -n observability \
  -f observability/grafana/values.yaml --wait --timeout 10m
kubectl apply -k observability/grafana/dashboards
```

Port-forward both Services on the host, one per terminal:

```bash
kubectl -n observability port-forward svc/prometheus-server 9090:80
kubectl -n observability port-forward svc/grafana 3000:80
```

Prometheus is at <http://localhost:9090>; Grafana is at
<http://localhost:3000> with datasource UID `prometheus` and dashboard UID
`task-board`. Read the Grafana password from the Secret into a shell variable
only. Operations and cleanup are in [the monitoring guide](docs/monitoring.md);
observed evidence is in [the M6 validation record](docs/m6-validation.md).

## Quality checks

```bash
nvm use 24   # Node 24 is required (Vite 8 / Vitest 5)
make lint          # ruff + oxlint
make test          # pytest + vitest
make helm-lint     # helm lint
make helm-template # render the chart
make ci-lint       # pinned actionlint over the workflows
make scan-fs       # Trivy filesystem/secret/misconfig scan via Docker
```

Or run them directly:

```bash
cd application/backend  && uv run ruff check . && uv run ruff format --check . && uv run pytest
cd application/frontend && npm run lint && npm test && npm run build
```

## CI/CD

[![CI](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/workflows/ci.yaml/badge.svg)](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/workflows/ci.yaml)
[![Security Scan](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/workflows/security-scan.yaml/badge.svg)](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/workflows/security-scan.yaml)
[![Build and Publish](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/workflows/build-publish.yaml/badge.svg)](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/workflows/build-publish.yaml)

| Workflow | Triggers | What it does |
|---|---|---|
| `ci.yaml` | Pull requests, `main`, manual | Backend lint/tests; PostgreSQL migration and API smoke test; frontend lint/tests/build; Compose validation; Helm lint/template. PRs also build and Trivy-scan an amd64 image without pushing. |
| `security-scan.yaml` | Pull requests, `main`, weekly, manual | Trivy filesystem scan for vulnerabilities, secrets, and misconfiguration at HIGH/CRITICAL; SARIF to code scanning plus a run artifact. |
| `build-publish.yaml` | `main`, manual | Builds and scans backend and frontend natively for amd64 and arm64, then publishes one multi-arch `sha-<full SHA>` image per component. |

`build-publish.yaml` is the only workflow that logs in to GHCR or pushes images.
PRs never receive registry credentials. Publish jobs require `main`, so a manual
dispatch from another branch does nothing. Images use `sha-<full SHA>` tags only;
there is no `latest` or other mutable alias.

See [CI/CD operations](docs/ci-cd.md) and [security policy](docs/security.md).

## Documentation

- [Implementation plan](docs/implementation-plan.md)
- [Milestone 2 execution plan](docs/milestone-2-plan.md)
- [Milestone 3 execution plan](docs/milestone-3-plan.md)
- [M3 validation record](docs/m3-validation.md)
- [Milestone 4 execution plan](docs/milestone-4-plan.md)
- [Kubernetes deployment guide](docs/kubernetes-deployment.md)
- [M4 validation record](docs/m4-validation.md)
- [Milestone 5 execution plan](docs/milestone-5-plan.md)
- [Argo CD operations and rollback](docs/argocd-gitops.md)
- [M5 validation record](docs/m5-validation.md)
- [Milestone 6 execution plan](docs/milestone-6-plan.md)
- [Monitoring operations: Prometheus and Grafana](docs/monitoring.md)
- [M6 validation record](docs/m6-validation.md)
- [CI/CD operations](docs/ci-cd.md)
- [Security policy](docs/security.md)
- [Architecture and decisions](docs/architecture.md)
- [Linux setup](docs/setup-linux.md) · [macOS setup](docs/setup-macos.md)

## Cost and security expectations

- No AWS/EKS/EC2, managed databases, paid subscriptions, or paid load balancers
  in the default path; Kubernetes runs on local Minikube.
- No production secrets in Git. Demo PostgreSQL credentials are committed for
  local Minikube use only; `.env.example` files contain placeholders only.
- Kubernetes Secrets are runtime configuration, not encryption.
- Application containers run as non-root with read-only root filesystems;
  writable paths are limited to the PostgreSQL PVC and scoped `emptyDir` mounts.
- No image-pull secret is needed: the GHCR backend and frontend packages are
  public and anonymously pullable. Argo CD clones the public repository over
  HTTPS anonymously and stores no repository credential.
- Pull-request workflows require no repository secrets and use the built-in
  `GITHUB_TOKEN` with least-privilege, per-job permissions. The trusted `main`
  GitOps push uses only the `GITOPS_DEPLOY_KEY` write deploy key.
- The Argo CD admin password is read into a shell variable only; it is never
  committed, echoed, or logged. The Grafana admin Secret is created locally
  outside Git and is never committed, echoed, or logged.
- The M6 observability stack uses `emptyDir` storage and ClusterIP Services: no
  PVC, ingress, TLS, LoadBalancer, or paid resource. Prometheus and Grafana
  access is port-forward only.
- No paid runners: CI/CD uses standard GitHub-hosted runners, including native
  arm64 runners for public repositories. Argo CD runs non-HA on local Minikube
  and adds no paid resource.
- Local compute, disk, and third-party free-tier policies still apply.
