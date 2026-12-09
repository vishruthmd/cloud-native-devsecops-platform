# macOS Setup

Target: supported Intel and Apple Silicon Macs. Shared application code,
Dockerfiles, Helm charts, and Kubernetes manifests are identical across
operating systems; only host tooling differs.

## 1. Application development prerequisites

| Tool | Version used | Purpose |
|---|---|---|
| Git | 2.43+ | Source control |
| Python | 3.12 | Backend |
| uv | 0.7+ | Python project/dependency manager |
| Node.js | 24.x (see `.nvmrc`) | Frontend |
| npm | 11.x | Frontend dependencies |

```bash
# Homebrew: https://brew.sh
brew install uv

# Install nvm from its official repository and follow its shell setup:
# https://github.com/nvm-sh/nvm
nvm install 24
cd application/frontend && nvm use

# Verify
python3 --version && uv --version && node --version && npm --version
```

## 2. Docker runtime (required from Milestone 2)

The PRD's preferred macOS path is **Docker Desktop**, subject to its current
licensing terms:

<https://docs.docker.com/desktop/setup/install/mac-install/>

An alternative Docker-compatible runtime may be documented later if it is
tested; Docker Desktop is the supported default. Docker Desktop includes the
Compose plugin.

```bash
docker run --rm hello-world
docker compose version
```

## 3. Minikube, kubectl, Helm (required from Milestone 4)

```bash
brew install minikube kubectl helm

minikube start --driver=docker --cpus=2 --memory=4096 --disk-size=20g
kubectl get nodes
helm version
```

Start with a single node and enable monitoring only when needed.

> **Apple Silicon note:** M3 publishes multi-arch `linux/amd64` and
> `linux/arm64` images under one `sha-<full SHA>` tag. Local builds are `arm64`,
> and the cluster pulls the matching architecture. Helm deployment is
> Milestone 4.

## 4. Run the application locally

Docker Compose is the supported local path. It starts PostgreSQL, runs the
Alembic migration, waits for the backend to become ready, then starts the
frontend.

```bash
# Optional: override demo values or the published port.
cp docker/.env.example docker/.env

make compose-up
```

Open <http://localhost:8080> · API docs:
<http://localhost:8080/api/docs>. Verify CRUD with:

```bash
make smoke
```

Stop the stack with `make compose-down` (data is preserved) or
`make compose-reset` (deletes the PostgreSQL volume).

### Host-run development (optional)

```bash
cd application/backend
uv sync --frozen
cp .env.example .env
uv run alembic upgrade head
uv run uvicorn app.main:app --reload --port 8000
```

In a second terminal:

```bash
cd application/frontend
nvm use
npm ci
npm run dev
```

Open <http://localhost:5173>. This path requires a separately running
PostgreSQL. The SQLite fallback is documented in the
[README](../README.md#docker-free-fallback-sqlite).

## 5. Verification and cleanup

```bash
# Application checks (Node 24 is required for the frontend)
nvm use 24
make lint && make test

# Compose cleanup
make compose-down     # keep PostgreSQL data
make compose-reset    # delete the data volume

# Cluster cleanup (Milestone 4+)
minikube delete
```

### CI parity checks

GitHub Actions runs on `ubuntu-24.04` and `ubuntu-24.04-arm`; no local runner
is required. Run the same static checks before opening a pull request:

```bash
# Workflow lint: downloads pinned actionlint v1.7.12 to /tmp/opencode/bin
# and validates .github/workflows/*.yaml. The matching release asset is
# selected for Linux amd64 and macOS arm64.
make ci-lint

# Trivy v0.77.0 filesystem scan via Docker with the CI severity policy:
# HIGH/CRITICAL, unfixed findings ignored.
make scan-fs

# Compose configuration
docker compose -f docker/compose.yaml config --quiet

# Application checks (Node 24 is required for the frontend)
nvm use 24
make lint && make test

# Production frontend build
make frontend-build
```

These commands mirror the CI jobs locally; they do not execute the workflows.

Never commit `.env` files, kubeconfigs, or credentials.
