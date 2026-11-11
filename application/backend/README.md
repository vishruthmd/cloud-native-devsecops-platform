# Task Board API

FastAPI service for the DevOps Task Board. Project and dependency management is
handled exclusively by [uv](https://docs.astral.sh/uv/); `pyproject.toml` and
`uv.lock` are the source of truth.

## Local commands

```bash
cd application/backend

# Install dependencies from the lockfile, including dev tools
uv sync --frozen

# Run lint and tests
uv run ruff check .
uv run ruff format --check .
uv run pytest

# Run the API against PostgreSQL (see .env.example)
cp .env.example .env
uv run alembic upgrade head
uv run uvicorn app.main:app --reload --port 8000
```

API docs: <http://localhost:8000/api/docs>

## Container image

The Dockerfile is a multi-stage build: `uv sync --frozen --no-dev` in the
builder, then a non-root runtime (UID 10001) containing only the virtualenv,
application code, and migrations.

```bash
docker build -t task-board-backend:local .
docker image inspect task-board-backend:local --format '{{.Config.User}}'
```

The API image does not run migrations on startup. In Docker Compose, the
one-shot `migrate` service runs `alembic upgrade head` before the API. From the
repository root, rerun it after adding a migration:

```bash
docker compose -f docker/compose.yaml run --rm migrate
```

For a Docker-free smoke test, tests use in-memory SQLite. PostgreSQL remains the
supported runtime database; SQLite support exists only for fast tests and local
smoke runs:

```bash
DATABASE_URL=sqlite+pysqlite:///./dev.db uv run alembic upgrade head
DATABASE_URL=sqlite+pysqlite:///./dev.db uv run uvicorn app.main:app --reload
```
