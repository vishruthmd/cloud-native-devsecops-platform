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
brew install uv nvm
# Follow nvm's shell setup, then:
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
tested; Docker Desktop is the supported default.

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

> **Apple Silicon note:** locally built images are `arm64`. Images published by
> CI should be multi-arch (`linux/amd64,linux/arm64`) or match the cluster
> architecture. This will be handled explicitly in Milestones 3–4.

## 4. Run the application locally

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

Open <http://localhost:5173>. Docker Compose (Milestone 2) will become the
primary local path and will start PostgreSQL for you.

## 5. Verification and cleanup

```bash
make lint && make test

minikube delete
```

Never commit `.env` files, kubeconfigs, or credentials.
