# Architecture

## 1. System context

The platform demonstrates one code change travelling from Git to a monitored
Kubernetes workload. The business domain (a task board) is intentionally small.

```text
┌──────────────┐   push/PR    ┌───────────────┐   publish   ┌────────────┐
│  Developer   │ ───────────▶ │  GitHub repo  │ ──────────▶ │    GHCR    │
└──────────────┘              └───────┬───────┘             └─────┬──────┘
                                      │ Actions                   │ pull
                                      ▼                           ▼
                              ┌───────────────┐           ┌──────────────┐
                              │ CI / security │           │   Minikube   │
                              │    scans      │           │              │
                              └───────────────┘           │  Argo CD     │
                                                          │  Helm        │
                                                          │  workloads   │
                                                          └──────┬───────┘
                                                                 │ scrape
                                                          ┌──────▼───────┐
                                                          │ Prometheus   │
                                                          │ Grafana      │
                                                          └──────────────┘
```

## 2. Application components

| Component | Technology | Responsibility |
|---|---|---|
| Frontend | React 19 + Vite + TypeScript | Task UI, filters, health badge |
| Backend | FastAPI (Python 3.12) | REST API, validation, probes, metrics |
| Database | PostgreSQL 16/17 (M2) | Task persistence, migrations via Alembic |
| Reverse proxy | Nginx (M2) | Serves the SPA, proxies `/api` to the backend |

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

## 4. API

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

## 5. Data model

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

## 6. Configuration

| Variable | Default | Used by |
|---|---|---|
| `DATABASE_URL` | `postgresql+psycopg://taskboard:taskboard@localhost:5432/taskboard` | API, Alembic |
| `CORS_ORIGINS` | `http://localhost:5173,http://127.0.0.1:5173` | API |
| `APP_ENV` | `development` | API metadata |
| `LOG_LEVEL` | `info` | API logging |
| `DB_CONNECT_TIMEOUT` | `3` | PostgreSQL connection timeout |
| `VITE_API_BASE_URL` | `/api` | Frontend build/runtime |

Real values belong in untracked `.env` files or Kubernetes Secrets/ConfigMaps.
The defaults are local demo placeholders, not production credentials.

## 7. Delivery design

1. PRs run lint, tests, builds, and filesystem/config scans.
2. Pushes to `main` build images and scan them with Trivy.
3. Trusted builds push to GHCR tagged with the full commit SHA (human-readable
   tags may be added; deployment uses the SHA).
4. A bot commit updates the Helm values image tag. That commit only touches
   deployment configuration and therefore does not rebuild images.
5. Argo CD reconciles the Helm chart from Git. `kubectl` edits are drift and are
   reverted (or demonstrated and reconciled).
6. Rollback = revert the Git commit or set the values to a previously published
   immutable tag.

## 8. Observability design

- Backend exposes `/metrics` (Milestone 6) for request count, latency, and error
  rate.
- Kubernetes/node metrics come from the cluster's Prometheus installation.
- Probes feed pod readiness/restart panels.
- Dashboards are only claimed working once Prometheus targets are UP and panels
  show collected data.

## 9. Key decisions and trade-offs

See the decision table in
[implementation-plan.md](implementation-plan.md#decisions). Notable trade-offs:

- **Sync SQLAlchemy** keeps code and migrations approachable; throughput is not
  a goal for this demo.
- **Single repository** simplifies the course workflow; a separate GitOps repo
  remains possible later.
- **PostgreSQL in-cluster with a PVC** is free and self-contained, but is not a
  production HA database.
- **Terraform is optional** until a genuine, cost-free resource exists.
