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
