# Cloud-Native DevSecOps Delivery Platform

An end-to-end delivery platform around a deliberately small workload: a **React +
TypeScript** task board, a **FastAPI** REST API, and **PostgreSQL**, shipped
through GitHub Actions, GHCR, Helm, Argo CD, Trivy, Prometheus, and Grafana on
Minikube — with no paid cloud infrastructure.

> **Status:** Milestone 1 (application baseline) is complete and tested.
> Milestones 2–7 are being implemented step by step. See
> [docs/implementation-plan.md](docs/implementation-plan.md) for the live plan.

## What works today

| Capability | Status |
|---|---|
| Task CRUD API with validation, consistent errors, OpenAPI docs | ✅ implemented + tested |
| Liveness, readiness, and human-readable health endpoints | ✅ implemented + tested |
| React UI with loading/error states, filters, edit/delete, health badge | ✅ implemented + tested |
| PostgreSQL schema + Alembic migration | ✅ migration verified on SQLite; PostgreSQL in M2 |
| Backend tests (`pytest`, 14 tests) and lint (`ruff`) | ✅ passing |
| Frontend tests (Vitest/RTL, 4 tests), lint (`oxlint`), production build | ✅ passing |
| Dockerfiles, Compose, CI, GHCR, Minikube, Helm, Argo CD, monitoring | ⏳ Milestones 2–7 |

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
  backend/     FastAPI, SQLAlchemy, Alembic, uv-managed dependencies
  frontend/    React, Vite, TypeScript, Vitest
docs/          Architecture, setup, CI/CD, GitOps, monitoring, operations
docker/        Compose (Milestone 2)
helm/          Task Board chart (Milestone 4)
argocd/        Argo CD Applications (Milestone 5)
observability/ Prometheus/Grafana configuration (Milestone 6)
.github/       CI, security scan, build/publish workflows (Milestone 3)
```

## Run it now (no Docker required)

Docker and PostgreSQL are not installed on this machine yet, so the fastest way
to check the app is the SQLite smoke path. Use two terminals from the repository
root.

**Terminal 1 — API**

```bash
make backend-run-sqlite
```

API: <http://localhost:8000/api/docs> · health: <http://localhost:8000/api/health>

**Terminal 2 — UI**

```bash
nvm use 24
make frontend-run
```

Open <http://localhost:5173>. Data is stored in `application/backend/dev.db`
(gitignored); delete that file to start fresh. The SQLite path is temporary —
Milestone 2 adds Docker Compose with PostgreSQL, which becomes the supported
local-development path.

### PostgreSQL path (supported runtime)

```bash
cd application/backend
uv sync --frozen
cp .env.example .env
uv run alembic upgrade head
uv run uvicorn app.main:app --reload --port 8000
```

Then start the frontend as above. If PostgreSQL is not running, use the
Docker-free path instead.

## Quality checks

```bash
make lint   # ruff + oxlint
make test   # pytest + vitest
```

Or run them directly:

```bash
cd application/backend  && uv run ruff check . && uv run ruff format --check . && uv run pytest
cd application/frontend && npm run lint && npm test && npm run build
```

## Documentation

- [Implementation plan](docs/implementation-plan.md)
- [Architecture and decisions](docs/architecture.md)
- [Linux setup](docs/setup-linux.md) · [macOS setup](docs/setup-macos.md)

## Cost and security expectations

- No AWS/EKS/EC2, managed databases, or paid subscriptions in the default path.
- No secrets in Git. `.env.example` files contain placeholders only.
- Demo database credentials are for local use only; Kubernetes Secrets are
  runtime configuration, not encryption.
- Local compute, disk, and third-party free-tier policies still apply.
