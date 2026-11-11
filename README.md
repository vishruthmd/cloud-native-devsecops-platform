# Cloud-Native DevSecOps Delivery Platform

An end-to-end delivery platform around a deliberately small workload: a **React +
TypeScript** task board, a **FastAPI** REST API, and **PostgreSQL**, shipped
through GitHub Actions, GHCR, Helm, Argo CD, Trivy, Prometheus, and Grafana on
Minikube — with no paid cloud infrastructure.

> **Status:** Milestones 1–2 are complete and validated. Docker Compose is the
> supported local runtime; CI, Helm, GitOps, and monitoring follow in
> Milestones 3–7. See [docs/implementation-plan.md](docs/implementation-plan.md)
> for the live plan.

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
| CI, GHCR, Minikube, Helm, Argo CD, monitoring | ⏳ Milestones 3–7 |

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
helm/          Task Board chart (Milestone 4)
argocd/        Argo CD Applications (Milestone 5)
observability/ Prometheus/Grafana configuration (Milestone 6)
.github/       CI, security scan, build/publish workflows (Milestone 3)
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

## Quality checks

```bash
nvm use 24   # Vite 8 / Vitest 5 require Node 24
make lint    # ruff + oxlint
make test    # pytest + vitest
```

Or run them directly:

```bash
cd application/backend  && uv run ruff check . && uv run ruff format --check . && uv run pytest
cd application/frontend && npm run lint && npm test && npm run build
```

## Documentation

- [Implementation plan](docs/implementation-plan.md)
- [Milestone 2 execution plan](docs/milestone-2-plan.md)
- [Architecture and decisions](docs/architecture.md)
- [Linux setup](docs/setup-linux.md) · [macOS setup](docs/setup-macos.md)

## Cost and security expectations

- No AWS/EKS/EC2, managed databases, or paid subscriptions in the default path.
- No secrets in Git. `.env.example` files contain placeholders only.
- Demo database credentials are for local use only; Kubernetes Secrets are
  runtime configuration, not encryption.
- Local compute, disk, and third-party free-tier policies still apply.
