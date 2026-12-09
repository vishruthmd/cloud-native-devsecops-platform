# Cloud-Native DevSecOps Delivery Platform

An end-to-end delivery platform around a deliberately small workload: a **React +
TypeScript** task board, a **FastAPI** REST API, and **PostgreSQL**, shipped
through GitHub Actions, GHCR, Helm, Argo CD, Trivy, Prometheus, and Grafana on
Minikube — with no paid cloud infrastructure.

> **Status:** Milestones 1–4 are complete and validated end-to-end, including
> the Helm chart, the Minikube deployment, full CRUD, PostgreSQL PVC
> persistence, and the trusted `main` publish of the M4 images. Milestone 5 —
> Argo CD GitOps — is next. Docker Compose remains the primary local runtime.
> See [docs/implementation-plan.md](docs/implementation-plan.md) for the live
> plan, [docs/m3-validation.md](docs/m3-validation.md) for the M3 evidence, and
> [docs/m4-validation.md](docs/m4-validation.md) for the M4 evidence.

## What works today

| Capability | Status |
|---|---|
| Task CRUD API with validation, consistent errors, OpenAPI docs | ✅ implemented + tested |
| Liveness, readiness, and human-readable health endpoints | ✅ implemented + tested |
| React UI with loading/error states, filters, edit/delete, health badge | ✅ implemented + tested |
| PostgreSQL schema + Alembic migration | ✅ validated against PostgreSQL 17 |
| Backend tests (`pytest`, 14 tests) and lint (`ruff`) | ✅ passing |
| Frontend tests (Vitest/RTL, 4 tests), lint (`oxlint`), production build | ✅ passing |
| Dockerfiles, Compose, health checks, persistent PostgreSQL volume | ✅ implemented + validated |
| Helm chart for frontend, backend, PostgreSQL, Services, ConfigMap, Secret, PVC, probes, resources, non-root/read-only security contexts | ✅ implemented + validated locally and on PR/main |
| Minikube deployment, full CRUD smoke, PostgreSQL PVC persistence | ✅ validated locally + PR/main passed |
| GitHub Actions PR/`main` validation (backend, PostgreSQL migration + smoke, frontend, Compose) | ✅ implemented + local + remote PR/main passed |
| Trivy filesystem, secret, and misconfiguration scan | ✅ implemented + local + remote passed; HIGH/CRITICAL gate |
| Docker image builds + Trivy image scans (amd64/arm64) | ✅ amd64/arm64 built, scanned, and published |
| GHCR multi-arch publishing on `main` with `sha-<full SHA>` tags | ✅ trusted `main` publishes validated (M3 and M4); no `latest` |
| Argo CD and monitoring | ⏳ Milestones 5–7 |

## Architecture

```text
Developer ──push/PR──▶ GitHub ──▶ GitHub Actions ──▶ GHCR (immutable SHA tags)
                                                        │
                                                        ▼
                                              GitOps config (Helm values)
                                                        │
                                                        ▼
                              Minikube: Argo CD ──▶ Helm release
                                                        │
                              ┌─────────────────────────┼───────────────────────┐
                              ▼                         ▼                       ▼
                         React (Nginx) ──/api──▶ FastAPI ────────────────▶ PostgreSQL
                                                    │
                                              /metrics + probes
                                                    │
                                             Prometheus ──▶ Grafana
```

More detail: [docs/architecture.md](docs/architecture.md).

## Repository layout

```text
application/
  backend/     FastAPI, SQLAlchemy, Alembic, uv-managed dependencies, Dockerfile
  frontend/    React, Vite, TypeScript, Vitest, Dockerfile, Nginx config
docs/          Architecture, setup, milestone plans, operations
docker/        Compose topology and local environment template
scripts/       Shared smoke-test scripts
helm/          Task Board Helm chart and local Minikube deployment (M4)
argocd/        Argo CD Applications (Milestone 5)
observability/ Prometheus/Grafana configuration (Milestone 6)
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

## Run it on Minikube (M4)

Prerequisites: Docker, Minikube v1.39.0 with Kubernetes v1.37.0, kubectl
v1.37.4, and Helm v3.22.2. See the
[Kubernetes deployment guide](docs/kubernetes-deployment.md) for chart values,
persistence, troubleshooting, and validation details, plus the
[Linux](docs/setup-linux.md) or [macOS](docs/setup-macos.md) setup guide.

```bash
minikube start --driver=docker --cpus=2 --memory=4096 --disk-size=20g --kubernetes-version=v1.37.0
helm install task-board helm/task-board -n task-board --create-namespace --wait --timeout 10m
kubectl port-forward svc/task-board-frontend 8080:8080 -n task-board
```

Open <http://localhost:8080>. In another terminal, run the shared CRUD smoke
test through the frontend proxy:

```bash
./scripts/smoke-api.sh http://localhost:8080/api
```

Port-forward is the supported host path in M4; there is no ingress or TLS. To
clean up:

```bash
helm uninstall task-board -n task-board   # keeps the PostgreSQL PVC
kubectl delete pvc data-task-board-postgresql-0 -n task-board
kubectl delete namespace task-board
```

Delete the PVC and namespace explicitly when a clean reinstall is intended. See
the [deployment guide](docs/kubernetes-deployment.md) for the full cleanup and
troubleshooting procedure.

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
  public and anonymously pullable.
- M4 requires no repository secrets. Workflows use the built-in `GITHUB_TOKEN`
  with least-privilege, per-job permissions.
- No paid runners: CI/CD uses standard GitHub-hosted runners, including native
  arm64 runners for public repositories.
- Local compute, disk, and third-party free-tier policies still apply.
