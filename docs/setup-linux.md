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

Docker is **not installed on the implementation host yet**. Install it from
Docker's official repository for your distribution (for Mint, use the matching
Ubuntu codename, e.g. `noble`):

<https://docs.docker.com/engine/install/ubuntu/>

```bash
# After installation, allow your user to use Docker without sudo.
sudo usermod -aG docker "$USER"
# Log out and back in, then verify:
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
# Application checks
make lint && make test

# Cluster cleanup (when Milestone 4 exists)
minikube delete
# Local images/volumes are removed with the cluster; remove named volumes only
# if you no longer need local data.
```

Never commit `.env` files, kubeconfigs, or credentials.
