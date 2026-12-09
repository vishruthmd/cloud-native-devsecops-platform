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

Milestone 4 is validated with Minikube v1.39.0, Kubernetes v1.37.0,
kubectl v1.37.4, and Helm v3.22.2. The Docker driver profile uses containerd
2.3.4 with 2 CPUs, 4096 MiB memory, and a 20 GB disk. Docker Desktop from
section 2 must be running.

```bash
brew install minikube kubectl helm

# Verify the pinned versions:
minikube version          # v1.39.0
kubectl version --client  # v1.37.4
helm version --short      # v3.22.2+g...
```

If Homebrew resolves newer versions, install the official release binaries
pinned to the versions above instead:

- Minikube: <https://github.com/kubernetes/minikube/releases/tag/v1.39.0>
- kubectl: <https://dl.k8s.io/release/v1.37.4/bin/darwin/arm64/kubectl>
  (or `darwin/amd64` on Intel)
- Helm: <https://get.helm.sh/helm-v3.22.2-darwin-arm64.tar.gz>
  (or `darwin-amd64` on Intel)

Start the single-node cluster and verify it:

```bash
minikube start --driver=docker --cpus=2 --memory=4096 --disk-size=20g \
  --kubernetes-version=v1.37.0

kubectl get nodes
minikube status
```

> **Apple Silicon note:** the local Minikube cluster is `arm64`. Published
> `linux/amd64` and `linux/arm64` images share the same `sha-<full SHA>` tag,
> so the chart's image tags work unchanged on Intel and Apple Silicon. The
> Helm chart and
> `kubectl port-forward svc/task-board-frontend 8080:8080 -n task-board`
> commands are identical on both architectures.

See [Kubernetes deployment](kubernetes-deployment.md) for chart deployment,
values, persistence, cleanup, and the port-forward host path. Start with a
single node and enable monitoring only when needed.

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

# Helm chart checks (Milestone 4+)
make helm-lint
make helm-template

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
