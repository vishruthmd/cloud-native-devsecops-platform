# Implementation Plan

This is the working plan for the Cloud-Native DevSecOps Delivery Platform. It
mirrors the PRD milestones, records decisions, and states what has actually been
validated. Update it whenever a milestone changes.

## Current status snapshot (2026-11-11)

- Milestone 1 is complete. Commits `97bddbc` (baseline) and `daac7f2` (strict
  dev port) are pushed to `main` at
  <https://github.com/vishruthmd/cloud-native-devsecops-platform> (public).
- Validated: `ruff`, 14 `pytest` tests, `oxlint`, 4 Vitest tests, TypeScript +
  Vite production build, Alembic on SQLite, and CRUD via curl through the Vite
  proxy.
- Docker-free local run: `make backend-run-sqlite` plus `make frontend-run`
  (run `nvm use 24` first). Dev servers were stopped before handoff.
- Host: Linux Mint 22.3, Node 24.22.3 via nvm, uv 0.7.3. Docker, Minikube,
  kubectl, and Helm are **not installed**.
- `application/backend/dev.db` is a temporary SQLite smoke database, not the
  target runtime. PostgreSQL arrives in Milestone 2.
- Next: Milestone 2. Installing Docker Engine requires `sudo` approval.

## 1. Repository state and assumptions

- The repository started empty apart from the PRD. It is initialized as a Git
  repository on `main`; no history exists yet.
- Application code and deployment configuration live in **one repository**
  under separate directories (allowed by PRD §7.2).
- Host used for implementation: Linux Mint 22.3, 15 GiB RAM, Python 3.12, uv
  0.7.3, Node 24.22.3 (installed via nvm), Git 2.43.
- Docker, Minikube, kubectl, and Helm are **not installed yet**. They are
  required from Milestones 2/4 and will be introduced with documented,
  reproducible host steps.
- No GitHub remote exists yet, so CI/publishing will be authored and
  statically validated; real runs require a remote and repository secrets.

## 2. Target architecture

```text
GitHub Actions
  ├─ ci: uv sync --frozen, ruff, pytest, npm ci, oxlint, vitest, build
  ├─ security-scan: Trivy fs/config (+ image scans in build)
  └─ build-publish (main only): Docker build → Trivy image → push GHCR
                                       │
                                       └─ bot commit: Helm values image tag (SHA)

Argo CD (Minikube) watches helm/task-board → applies Helm release
  ├─ frontend Deployment/Service (Nginx, non-root)
  ├─ backend Deployment/Service (uv, non-root, probes, /metrics)
  ├─ PostgreSQL StatefulSet/Deployment + PVC + Service
  ├─ ConfigMap, Secret references, NetworkPolicies (optional)
  └─ Prometheus scrape annotations/ServiceMonitor

Prometheus + Grafana (kube-prometheus-stack or split charts; final choice in M6)
```

### Decisions

| ID | Decision | Rationale |
|---|---|---|
| D1 | One repo, separated `application/` and deployment directories | PRD allows it; simpler for a course project |
| D2 | FastAPI + SQLAlchemy 2.x (sync) + psycopg 3 + Alembic | Simple, mainstream, testable; avoids async complexity |
| D3 | `uv` only; committed `uv.lock`; `uv sync --frozen` everywhere | PRD §5.1 |
| D4 | Tests use in-memory SQLite; runtime uses PostgreSQL | Fast, Docker-free unit tests; CI adds a PostgreSQL migration/test job |
| D5 | React + Vite + TS with plain CSS, Vitest + Testing Library | Small UI without extra framework weight |
| D6 | Node.js 24 pinned via `.nvmrc` | Vite 8, Vitest 5, jsdom 31 require Node 24+ |
| D7 | camelCase JSON (`createdAt`, `updatedAt`), snake_case Python | Matches PRD field names without Python naming compromises |
| D8 | Sync endpoints run in FastAPI's threadpool | Adequate for demo load; simpler DB sessions |
| D9 | `/api/health` always 200 with details; `/api/health/ready` returns 503 when dependencies fail; `/api/health/live` never touches the DB | Matches PRD §6.4 and avoids restart loops |
| D10 | SQLite allowed only for tests/smoke runs | Keeps PostgreSQL as the supported runtime |
| D11 | Deployment uses immutable commit-SHA tags; `latest` never used | PRD §7.1 |
| D12 | Terraform stays optional unless a genuine cost-free resource appears | PRD §5.3 |
| D13 | PostgreSQL runs in-cluster with a PVC for the demo | No paid managed database |
| D14 | Argo CD syncs `helm/task-board`; CI only changes values, never runs `helm upgrade` | Preserves Git as the deployment source of truth |

## 3. Milestones

### Milestone 0 — Inspection and plan ✅

- [x] Inspect repository and host toolchain.
- [x] Confirm empty baseline; no destructive changes.
- [x] Propose structure, stack versions, and decisions.
- [x] Record Linux/macOS prerequisites.

### Milestone 1 — Application baseline ✅

Deliverables:

- [x] FastAPI app: config, DB session, task model, schemas, CRUD, health.
- [x] Consistent error responses; no stack traces/secrets to clients.
- [x] Alembic migration `0001_create_tasks`.
- [x] 14 backend tests (CRUD, validation, 404s, health/readiness).
- [x] React/Vite/TS UI: create, list, filter, edit, status change, delete,
      loading/error/empty states, API health badge, responsive styling.
- [x] 4 frontend tests; oxlint; production build.
- [x] `.env.example` placeholders; `.gitignore`; docs; Makefile.

Validated:

```bash
cd application/backend && uv run ruff check . && uv run ruff format --check . && uv run pytest
cd application/frontend && npm run lint && npm test && npm run build
curl http://localhost:8000/api/health        # via Vite proxy too
# create → list → patch → delete verified with curl (HTTP 201/200/204/404)
```

Remaining for M2: run the Alembic migration against real PostgreSQL and verify
the UI against it.

### Milestone 2 — Docker and Compose ⏳

- [ ] Backend Dockerfile: multi-stage, `uv sync --frozen --no-dev`, non-root.
- [ ] Frontend Dockerfile: build stage + Nginx runtime, non-root, `/api` proxy.
- [ ] `docker/compose.yaml`: frontend, backend, PostgreSQL, health checks,
      named volume, migrations before API start.
- [ ] `.dockerignore` files; image metadata labels; no secrets baked in.
- [ ] Validate full CRUD through Compose; document SQLite fallback removal from
      the primary docs.

Exit criteria: `docker compose up` yields a working app; FR-01/FR-02 met.

### Milestone 3 — GitHub Actions CI ⏳

- [ ] `ci.yaml`: PR + main; backend lint/tests; PostgreSQL service + migration;
      frontend lint/tests/build; pinned actions; least privilege.
- [ ] `security-scan.yaml`: Trivy filesystem/config, severity policy documented.
- [ ] `build-publish.yaml`: main-only; build/push frontend+backend to GHCR with
      SHA tags; Trivy image scan; update Helm values; prevent update loops.
- [ ] Document required repository settings (visibility, permissions, secrets).

Exit criteria: meaningful PR checks; trusted merge publishes traceable images.

### Milestone 4 — Minikube and Helm ⏳

- [ ] Host setup docs for Docker + Minikube (Linux/macOS), pinned versions.
- [ ] Helm chart: Deployments, Services, ConfigMap, Secret refs, PVC,
      probes, resources, securityContext, non-root, read-only FS where possible.
- [ ] PostgreSQL in-cluster with persistent volume.
- [ ] Host access via port-forward and/or tested ingress; cleanup commands.
- [ ] `helm lint`/`helm template` validation; deploy and smoke test.

Exit criteria: app Ready in Minikube via Helm; FR-06 met.

### Milestone 5 — Argo CD GitOps ⏳

- [ ] Install Argo CD in Minikube; document admin access safely (no public UI).
- [ ] `argocd/applications`: Application pointing at `helm/task-board`.
- [ ] Demonstrate sync, drift detection, reconciliation, and Git rollback.
- [ ] Document the image-tag update flow and loop prevention.

Exit criteria: Git change → Argo sync → expected cluster state; FR-07 met.

### Milestone 6 — Prometheus and Grafana ⏳

- [ ] Backend `/metrics` with request count/latency/error rate (`prometheus-fastapi-instrumentator`).
- [ ] Install Prometheus/Grafana with maintained charts; scrape app + cluster.
- [ ] Dashboard panels: pod readiness/restarts, CPU/memory, request rate,
      latency, error rate; verify real data with generated traffic.
- [ ] Document access and cleanup; measure resource footprint.

Exit criteria: Grafana shows real metrics; FR-08 met.

### Milestone 7 — Hardening and presentation ⏳

- [ ] Review permissions, secrets, image tags, scan thresholds, probes/resources.
- [ ] Test clean checkout + clean teardown.
- [ ] Complete architecture diagrams, troubleshooting, demo script (A–F).
- [ ] Final acceptance checklist review.

## 4. Validation matrix

| Area | Command | When |
|---|---|---|
| Backend lint/format | `uv run ruff check . && uv run ruff format --check .` | every change |
| Backend tests | `uv run pytest` | every change |
| Migration | `uv run alembic upgrade head` (SQLite now, PostgreSQL in M2/CI) | M1+ |
| Frontend lint | `npm run lint` | every change |
| Frontend tests | `npm test` | every change |
| Frontend build | `npm run build` | every change |
| Compose | `docker compose config && docker compose up` | M2+ |
| Helm | `helm lint`, `helm template`, `kubectl apply --dry-run=server` | M4+ |
| Cluster smoke | CRUD through port-forward/ingress | M4+ |
| GitOps | Argo sync/drift/rollback scenario | M5+ |
| Monitoring | Prometheus targets UP; Grafana panels populated | M6+ |

## 5. Risks

| Risk | Mitigation |
|---|---|
| Laptop RAM (15 GiB, ~5–8 GiB free) | single-node Minikube; enable monitoring only when needed |
| Docker/Minikube install requires sudo | explicit approval before host changes; document manual steps |
| GHCR pull failures | public images/packages for demo; document pull secrets |
| GitOps publish loop | deployment-only commits excluded from build triggers |
| Local LoadBalancer absent | port-forward or tested ingress |
| Tool drift | pin versions; validate against official docs before M4/M6 |
| Scanner findings | severity policy + documented exceptions, no silent ignores |

## 6. Decisions requiring owner approval

1. **Docker Engine installation** on this Linux host (sudo/apt) in Milestone 2.
2. **GitHub remote** creation and repository visibility (public is assumed for
   free GHCR/CI usage). CI files will be authored regardless.
3. **Minikube driver** (Docker preferred per PRD) and cluster resource profile in
   Milestone 4.
4. **Monitoring packaging**: kube-prometheus-stack vs separate Prometheus and
   Grafana charts (choose in M6 based on measured RAM).
