# Linux Setup

Target: Linux distributions supported by Docker Engine and Minikube, including
Linux Mint 22.x (Ubuntu 24.04 base). These instructions are for a local,
single-user development machine.

## 1. Application development prerequisites

| Tool | Version used | Purpose |
|---|---|---|
| Git | 2.43+ | Source control |
| Python | 3.12 | Backend |
| uv | 0.7+ | Python project/dependency manager |
| Node.js | 24.x (see `.nvmrc`) | Frontend |
| npm | 11.x | Frontend dependencies |

```bash
# uv (official installer)
curl -LsSf https://astral.sh/uv/install.sh | sh

# Node 24 via nvm (nvm itself is user-managed; install from its official repo)
nvm install 24
cd application/frontend && nvm use

# Verify
python3 --version && uv --version && node --version && npm --version
```

If you prefer distribution packages, ensure Node 24+; Vite 8, Vitest 5, and
jsdom 31 do not support Node 20.

## 2. Docker Engine (required from Milestone 2)

Install Docker Engine from Docker's official apt repository. Linux Mint 22.x is
based on Ubuntu 24.04, so use the `noble` repository even though the Mint
codename differs. Validated here with Docker Engine 29.10.0 and Compose v5.8.0.

<https://docs.docker.com/engine/install/ubuntu/>

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl

sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
  -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null

sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io \
  docker-buildx-plugin docker-compose-plugin

# Allow your user to use Docker without sudo, then apply the group change
# in a new shell (or log out and back in).
sudo usermod -aG docker "$USER"
newgrp docker

# Verify in the new shell:
docker run --rm hello-world
docker compose version
```

Do not use `curl | sh` convenience scripts on shared machines unless you have
reviewed them. Docker Desktop on Linux is optional; Docker Engine is the
supported Linux runtime.

## 3. Minikube, kubectl, Helm (required from Milestone 4)

Install from official sources and pin versions when Milestone 4 starts:

- Minikube: <https://minikube.sigs.k8s.io/docs/start/> — use the Docker driver.
- kubectl: <https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/>
- Helm: <https://helm.sh/docs/intro/install/>

```bash
minikube start --driver=docker --cpus=2 --memory=4096 --disk-size=20g
kubectl get nodes
helm version
```

Start with a single node. Enable monitoring only when Milestone 6 needs it.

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
# and validates .github/workflows/*.yaml.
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
