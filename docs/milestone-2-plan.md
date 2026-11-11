# Milestone 2 — Docker and Compose Execution Plan

Status: **complete and validated** (2026-11-12)

Goal: make Docker Compose the supported local runtime for the existing
application, with PostgreSQL persistence, production-style images, startup
ordering, and health checks. No application feature work is required unless a
container-specific defect is found.

Exit criteria (PRD Milestone 2 / FR-01 / FR-02):

- A clean checkout can run `docker compose up` and perform full task CRUD.
- Frontend and backend each build from a Dockerfile.
- Both runtime containers execute as non-root.
- PostgreSQL data survives a Compose restart and a plain `down`/`up`.
- The frontend image serves the production build through Nginx and proxies
  `/api` to the backend.
- The backend image installs dependencies from `uv.lock` with `uv sync --frozen`
  and does not contain dev dependencies or local artifacts.

## 1. Scope and non-goals

In scope:

- Backend and frontend Dockerfiles plus `.dockerignore` files.
- `docker/compose.yaml` with frontend, backend, one-shot migration, and
  PostgreSQL services.
- Local Compose environment template and Makefile targets.
- A reusable API smoke script.
- Documentation updates replacing the SQLite smoke path as the primary local
  workflow.
- Validation of health, migrations, persistence, non-root execution, and CRUD.

Out of scope for M2:

- GitHub Actions, GHCR, Trivy, Helm, Argo CD, and monitoring (M3–M6).
- Application code changes except small, documented container fixes.
- TLS, production secrets management, and multi-architecture publishing.
- Minikube installation or deployment.

## 2. Target Compose topology

```text
Host browser
    │ http://localhost:8080
    ▼
frontend (Nginx unprivileged, UID 101)
    │ /            → React production build
    │ /api/*       → proxy to backend:8000
    ▼
backend (Uvicorn, UID 10001)  ──SQL──▶  postgres:5432 (not published)
    ▲                                        │
    │                                        └─ named volume “pgdata”
migrate (same backend image, one-shot)
    └─ alembic upgrade head, exits 0 before backend starts
```

Service contract:

| Service | Image | Published port | Health check | Restart |
|---|---|---|---|---|
| `frontend` | locally built `task-board-frontend:local` | `8080:8080` | `GET /healthz` | `unless-stopped` |
| `backend` | locally built `task-board-backend:local` | none | `GET /api/health/ready` | `unless-stopped` |
| `migrate` | same as backend | none | exit code 0 | `no` |
| `postgres` | `postgres:17-alpine` (pin exact tag/digest at start) | none | `pg_isready` | `unless-stopped` |

Networks:

- `edge`: frontend ↔ backend.
- `data`: backend/migrate ↔ PostgreSQL only.
- PostgreSQL is never published to the host by default.

Startup order:

1. `postgres` healthy.
2. `migrate` runs `alembic upgrade head` and exits successfully.
3. `backend` starts and becomes ready.
4. `frontend` starts after the backend is healthy.

The API never auto-migrates at startup. This keeps one migration owner and maps
cleanly to a Kubernetes Job/initContainer in M4.

## 3. File map

| Path | Action | Purpose |
|---|---|---|
| `application/backend/Dockerfile` | add | Multi-stage uv build; non-root runtime |
| `application/backend/.dockerignore` | add | Exclude `.venv`, caches, tests, `dev.db`, `.env*` |
| `application/frontend/Dockerfile` | add | Node build stage; unprivileged Nginx runtime |
| `application/frontend/docker/nginx.conf.template` | add | SPA fallback, `/api` proxy, `/healthz`, caching |
| `application/frontend/.dockerignore` | add | Exclude `node_modules`, `dist`, coverage, env files |
| `docker/compose.yaml` | add | Full local topology |
| `docker/.env.example` | add | Demo-only Compose values |
| `scripts/smoke-api.sh` | add | Portable CRUD/health verification |
| `Makefile` | update | Compose build/up/down/reset/logs/smoke targets |
| `README.md` | update | Compose becomes the primary local path |
| `docs/setup-linux.md` | update | Docker install and Compose workflow |
| `docs/setup-macos.md` | update | Docker Desktop and Compose workflow |
| `docs/architecture.md` | update | Compose topology, ports, runtime users, config |
| `application/backend/README.md` | update | Container/migration notes |
| `application/frontend/README.md` | update | Container/Nginx notes |
| `docs/implementation-plan.md` | update | Decisions, progress, validation results |

No empty directories or duplicate environment files are created.

## 4. Backend image design

Multi-stage build:

1. **Builder stage** — `python:3.12-slim-bookworm` (pin exact patch at start).
   - Copy the pinned `uv` binary from the official `ghcr.io/astral-sh/uv`
     image; do not install uv with an unpinned script inside the build.
   - Copy `pyproject.toml`, `uv.lock`, and `README.md`.
   - Run `uv sync --frozen --no-dev --no-install-project` with a BuildKit
     cache mount for `/root/.cache/uv`.
   - Set `UV_COMPILE_BYTECODE=1`, `UV_LINK_MODE=copy`,
     `UV_PYTHON_DOWNLOADS=0`.
2. **Runtime stage** — same Python base.
   - Install only runtime OS packages needed by psycopg (normally none).
   - Create system user `app` with fixed UID `10001`; set `/app` ownership.
   - Copy `/app/.venv` and application code (`app/`, `migrations/`,
     `alembic.ini`).
   - `PATH=/app/.venv/bin:$PATH`, `PYTHONUNBUFFERED=1`,
     `PYTHONDONTWRITEBYTECODE=1`.
   - `USER 10001:10001`, `EXPOSE 8000`.
   - Default command:
     `uvicorn app.main:app --host 0.0.0.0 --port 8000 --proxy-headers`.
   - Add OCI labels (`title`, `description`, `source`, `revision`, `version`)
     with a `GIT_SHA` build arg defaulting to `local`.

Build context rules:

- Exclude `.venv`, `__pycache__`, `.pytest_cache`, `.ruff_cache`, `tests`,
  `*.db`, `.env*`, and Git metadata.
- Keep `README.md` because `pyproject.toml` references it.
- The image must not contain `.env`, `dev.db`, tests, or caches.

Image health check command uses the Python standard library, so `curl` is not
added:

```text
python -c "import urllib.request; urllib.request.urlopen(
  'http://127.0.0.1:8000/api/health/ready', timeout=3)"
```

`/api/health/ready` is used because Compose startup must wait for a database
connection. Liveness remains independent of PostgreSQL per D9.

## 5. Frontend image design

Multi-stage build:

1. **Build stage** — `node:24-alpine` (pin exact tag; satisfies `engines`).
   - Copy `package.json` and `package-lock.json`, run `npm ci`.
   - Copy source and run `npm run build` (`tsc -b && vite build`).
2. **Runtime stage** — `nginxinc/nginx-unprivileged:1.29-alpine` or equivalent
   pinned unprivileged Nginx image.
   - Listen on `8080`, not `80`.
   - Copy `dist/` to `/usr/share/nginx/html`.
   - Install `nginx.conf.template` under `/etc/nginx/templates/`.
   - Use `BACKEND_UPSTREAM` (Compose: `backend:8000`; Helm: service DNS) via
     the image's envsubst template support. Keep `$host`, `$remote_addr`, and
     other Nginx variables untouched.
   - `USER 101`, no root master process.
   - OCI labels as above.

Nginx behavior:

- `location = /healthz` returns 200 without logging.
- `location /api/` proxies unchanged to `http://$BACKEND_UPSTREAM` with
  `Host`, `X-Real-IP`, `X-Forwarded-For`, and `X-Forwarded-Proto` headers.
- SPA fallback: `try_files $uri $uri/ /index.html`.
- Long-lived immutable caching for `/assets/`; `no-cache` for `index.html`.
- Basic security headers (`X-Content-Type-Options`, `X-Frame-Options`,
  `Referrer-Policy`).
- Start with non-root; test read-only root filesystem with `tmpfs` for
  `/tmp`, Nginx cache, and PID as a hardening item. If the unprivileged image
  needs writable paths, document them rather than weakening the runtime user.

## 6. Compose and configuration

- Compose file lives at `docker/compose.yaml`; build contexts are relative
  (`../application/backend`, `../application/frontend`).
- Demo values live in `docker/.env.example` (copied to ignored
  `docker/.env` only when customization is needed). Compose interpolation uses
  documented defaults so a clean demo can start without real secrets.
- Variables:
  - `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`
  - `APP_PORT` (default `8080`)
  - `GIT_SHA` (local build metadata)
- Backend receives an explicit Compose `DATABASE_URL` whose host is
  `postgres`, not `localhost`.
- Same-origin browser traffic means CORS is not a functional dependency;
  CORS origins are still set to the published host port for direct API checks.
- `restart: unless-stopped` for long-running services; `migrate` uses
  `restart: "no"`.
- `depends_on` conditions:
  - `migrate`: `postgres: service_healthy`
  - `backend`: `postgres: service_healthy`, `migrate: service_completed_successfully`
  - `frontend`: `backend: service_healthy`
- Named volume `pgdata`; `docker compose down` preserves data, `down -v`
  resets it.
- Add `no-new-privileges` to application containers; drop backend Linux
  capabilities. Do not add privileged mode.
- Logging stays at Docker defaults for M2.
- Image names are local-only (`:local`); immutable SHA tags arrive in M3.

Document the one-shot migration caveat: after adding a migration to an already
running stack, run `docker compose run --rm migrate` or recreate the migrate
service; a plain `up` may reuse the previously exited container.

## 7. Validation plan

Run from the repository root. All checks must be recorded in
`docs/implementation-plan.md` when M2 closes.

### 7.1 Static and build checks

```bash
docker --version && docker compose version
docker compose -f docker/compose.yaml config --quiet
docker compose -f docker/compose.yaml build --pull
docker image inspect task-board-backend:local \
  --format '{{.Config.User}} {{json .Config.Labels}}'
docker image inspect task-board-frontend:local \
  --format '{{.Config.User}} {{json .Config.Labels}}'
```

Expected: both images build; runtime users are non-root (`10001` / `101` or
equivalent); revision labels are present.

### 7.2 Clean startup and migration

```bash
docker compose -f docker/compose.yaml down -v --remove-orphans
docker compose -f docker/compose.yaml up -d --build --wait --wait-timeout 180
docker compose -f docker/compose.yaml ps
docker compose -f docker/compose.yaml logs --no-color migrate
docker compose -f docker/compose.yaml exec postgres \
  psql -U taskboard -d taskboard -c 'select version_num from alembic_version;'
```

Expected: migration exits 0, `0001_create_tasks` is recorded, and all services
report healthy.

### 7.3 Full CRUD through the Nginx proxy

```bash
./scripts/smoke-api.sh http://localhost:8080/api
```

The script checks:

- `/health` returns 200 and database status `ok`.
- `/health/ready` returns 200.
- Create returns 201.
- List contains the created task and camelCase timestamps.
- Fetch and PATCH return the updated `done` status.
- DELETE returns 204.
- Fetch after delete returns 404.
- No stack traces or driver details are returned.

Also open `http://localhost:8080`, reload once, and verify the UI creates,
edits, filters, and deletes tasks and shows the health badge.

### 7.4 Persistence

```bash
# Create a task, then:
docker compose -f docker/compose.yaml restart postgres
docker compose -f docker/compose.yaml up -d --wait
# Verify the task still exists.

docker compose -f docker/compose.yaml down
docker compose -f docker/compose.yaml up -d --wait
# Verify the task still exists.

docker compose -f docker/compose.yaml down -v
# Confirm the next up starts with an empty database.
```

### 7.5 Non-root and image hygiene

```bash
docker compose -f docker/compose.yaml exec backend id
docker compose -f docker/compose.yaml exec frontend id
docker compose -f docker/compose.yaml exec backend sh -c \
  'find /app -name ".env" -o -name "*.db" -o -name ".git"'
docker compose -f docker/compose.yaml exec backend sh -c 'pip --version || true'
```

Expected: UIDs are non-zero, no secrets/dev database are present, and the
backend has no pip-installed project dependencies outside the uv virtualenv.

### 7.6 Regression checks

```bash
make lint
make test
cd application/frontend && npm run build
```

No application regression is acceptable. If a container fix requires code
changes, add a focused test first.

## 8. Work breakdown and order

### M2.0 — Prerequisite: Docker Engine (approval gate)

- Install Docker Engine + Compose plugin from Docker's official apt repository.
- Add the user to the `docker` group; verify `docker run --rm hello-world` and
  `docker compose version` in a fresh shell.
- Check host memory/disk before the first full build; the host currently has
  ~4.6 GiB available RAM and 181 GiB free disk. Build sequentially.
- Pin exact base-image tags and, where practical, digests with
  `docker manifest inspect` / `docker buildx imagetools inspect`.

Blocked until owner approval. File authoring can begin before installation,
but nothing is claimed validated until M2.1–M2.5 run.

### M2.1 — Backend image

- Add `Dockerfile` and `.dockerignore`.
- Build and inspect the image.
- Run the container against a temporary PostgreSQL container to prove the
  `DATABASE_URL` and migration path before Compose wiring.

### M2.2 — Frontend image

- Add `Dockerfile`, `.dockerignore`, and Nginx template.
- Build and serve `dist/`; verify `/healthz`, SPA routing, and `/api` proxy
  behavior with a stub or the backend container.

### M2.3 — Compose topology

- Add `docker/compose.yaml` and `docker/.env.example`.
- Wire health checks, migration ordering, networks, volume, and non-root
  runtime settings.
- Add Makefile targets and `scripts/smoke-api.sh`.

### M2.4 — Validation and fixes

- Execute §7.1–§7.6.
- Fix only container/configuration defects; record any application change.
- Verify logs contain no secrets, stack traces, or repeated health-check noise.

### M2.5 — Documentation and handoff

- Make Compose the primary README/setup path.
- Demote SQLite to an explicit Docker-free fallback, keeping D10 intact.
- Update architecture with Compose ports, users, networks, and migration flow.
- Record decisions D15–D20, validation evidence, and residual risks in
  `docs/implementation-plan.md`.
- Leave servers stopped and note the exact commands used.

## 9. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Docker installation needs sudo | Explicit approval; official repo; document version and fresh-shell verification |
| Low available RAM during image builds | Build sequentially; use layer cache; stop dev servers; cap Compose memory if measurements require it |
| `uv.lock`/Python mismatch in image | Use the same Python minor as the lockfile; `uv sync --frozen --no-dev`; fail the build on lock drift |
| Migration/startup race | One-shot migrate service + `service_completed_successfully`; no API auto-migration |
| One-shot migrate not rerun after new migration | Document `run --rm migrate` / recreate command |
| Unprivileged Nginx cannot write temp/config paths | Verify template output and temp paths; set writable tmpfs or document required paths |
| Health check tool missing in slim images | Use Python stdlib for backend and BusyBox `wget` for Nginx; verify inside containers |
| Secrets or `dev.db` leak into image | `.dockerignore` plus explicit `find` check on runtime images |
| Host port 8080 already in use | `APP_PORT` override; document conflict check |
| `localhost` used inside containers | Use service DNS (`postgres`, `backend`); validate with `config` output |
| macOS/Linux drift | Keep Compose commands shared; only Docker installation differs; validate on Linux first |

## 10. Decisions (confirmed during implementation)

1. **Install Docker Engine on this Linux host** (sudo/apt). Confirmed and
   completed on 2026-11-12.
2. **Published UI port `8080`** with unprivileged Nginx. Confirmed; avoids port
   80/sudo.
3. **PostgreSQL 17 Alpine** with an internal-only port and named volume.
   Confirmed; consistent with `architecture.md`.
4. **One-shot `migrate` Compose service**, not API startup migrations.
   Confirmed; maps to M4.
5. **Keep SQLite smoke commands only as a fallback** while making Compose
   primary. Confirmed; D10 unchanged.

## 11. Definition of done

- [x] Docker Engine and Compose validated on the host.
- [x] Backend image builds from `uv.lock`, runs non-root, excludes dev files.
- [x] Frontend image builds the production bundle and runs unprivileged Nginx.
- [x] Compose starts postgres → migrate → backend → frontend in order.
- [x] Health checks pass and the frontend health badge reports `ok`.
- [x] Smoke script passes full CRUD through `http://localhost:8080/api`.
- [x] PostgreSQL data survives restart and plain `down`/`up`.
- [x] Clean-volume startup works from scratch.
- [x] `make lint`, `make test`, and the frontend production build still pass
      (frontend commands run under Node 24).
- [x] README/setup/architecture docs reflect Compose as the primary path.
- [x] `docs/implementation-plan.md` status, decisions, and evidence are updated.

## 12. Validation record (2026-11-12)

Host tooling:

- Docker Engine 29.9.3, Docker Compose v5.7.1.
- Pinned images: `python:3.12.16-slim-bookworm`,
  `node:24.22.2-alpine3.24`, `nginxinc/nginx-unprivileged:1.31-alpine3.24`,
  `postgres:17.8-alpine3.23`, `ghcr.io/astral-sh/uv:0.13.7`.
- Resolved digests observed during the build: Python
  `sha256:935c3c5b...`, Node `sha256:a34ab6d7...`, Nginx
  `sha256:b5047b9b...`, PostgreSQL `sha256:3430fe18...`, uv
  `sha256:96f40d39...` (abbreviated in this record).
- The `downforce` user was added to the `docker` group. Existing shells need
  `newgrp docker` or a re-login; validation used `sg docker -c ...`.

Results:

- `docker compose config --quiet`: pass.
- `docker compose build --pull`: both images built.
- Startup order observed: postgres healthy → migrate exited 0 → backend healthy
  → frontend healthy.
- Alembic recorded `0001_create_tasks` in PostgreSQL.
- Smoke test: health/readiness 200, create 201, fetch 200, patch 200 (status
  `done`), list contains task, delete 204, fetch 404 with
  `{"detail": "Task not found"}`.
- Persistence: same task ID survived `postgres` restart and plain
  `down`/`up`.
- Clean volume: migration applied, task list initially empty, smoke test
  passed.
- Runtime users: backend `uid=10001(app)`, frontend `uid=101(nginx)`.
- Backend image hygiene: no `.env`, `*.db`, `.git`, `pytest`, or `ruff` in the
  runtime; dependencies resolve from `/app/.venv`.
- Image sizes: backend 314 MB, frontend 91.4 MB.
- `make lint`, backend 14 tests, frontend 4 tests, and the production build
  pass. Node 24 is required for frontend commands.
- Logs contained no error, traceback, password, or secret patterns in the
  inspected window.

Fixes made during validation:

- Nginx `/healthz` initially emitted duplicate `Content-Type`; replaced the
  `add_header` with `default_type text/plain`.
- The smoke script's safe JSON evaluator needed collection built-ins; added
  `list`, `dict`, `set`, `tuple`, `str`, and `int`.

The stack was stopped after validation; `docker compose down -v` removed test
data. A fresh `make compose-up` recreates the volume and applies the migration.
