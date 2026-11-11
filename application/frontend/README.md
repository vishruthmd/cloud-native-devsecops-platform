# Task Board Frontend

React + Vite + TypeScript UI for the DevOps Task Board.

## Local commands

Requires Node.js 24 (see `.nvmrc`).

```bash
cd application/frontend
npm ci

npm run dev        # http://localhost:5173, proxies /api to localhost:8000
npm run lint
npm test
npm run build
```

The API URL defaults to `/api`. Override it with `VITE_API_BASE_URL` when the
backend is served elsewhere. Local development relies on the Vite proxy defined
in `vite.config.ts`; Docker and Kubernetes serve the built assets through Nginx
with the same `/api` convention.

## Container image

The Dockerfile builds the production bundle with Node 24, then serves it with
unprivileged Nginx (UID 101) on port 8080:

```bash
docker build -t task-board-frontend:local .
```

The image is normally started by Compose, which supplies a reachable backend.
From the repository root:

```bash
make compose-up   # http://localhost:8080
```

`docker/nginx.conf.template` provides the SPA fallback, `/healthz`, long-lived
asset caching, and the `/api` proxy. `BACKEND_UPSTREAM` is substituted at
container start, so Compose and Kubernetes can point at different backend
service names.
