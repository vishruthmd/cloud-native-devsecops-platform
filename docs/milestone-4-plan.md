# Milestone 4 — Minikube and Helm Execution Plan

Status: **complete — merged and validated end-to-end** (2026-12-09)

Completion evidence: [PR #3](https://github.com/vishruthmd/cloud-native-devsecops-platform/pull/3)
merged at `b46175fa4493ffb0f56ea9460216051fc65e758c`; the trusted `main` publish
run
[48350274134](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48350274134)
passed.

Goal: package the Task Board as a Helm chart and deploy the same published
images to a local Minikube cluster. The frontend must be reachable through a
documented host path, the API must pass the shared CRUD smoke test, PostgreSQL
data must survive pod restarts, and the manifests must use probes, resources,
and non-root/read-only security settings.

Exit criteria (PRD Milestone 4 / FR-06):

- Minikube starts with the Docker driver from a documented, pinned toolchain.
- `helm install` deploys frontend, backend, and PostgreSQL into `task-board`.
- The frontend is reachable without a paid cloud or public ingress.
- `scripts/smoke-api.sh` passes through the frontend service.
- PostgreSQL uses a PVC and data survives a database pod restart.
- Probes, resources, security contexts, and ConfigMap/Secret references are set.
- The chart passes `helm lint` and `helm template`.
- Setup, deployment, cleanup, and troubleshooting are documented.

## 1. Scope and non-goals

In scope:

- `helm/task-board` chart and values contract.
- Minikube Docker-driver cluster, pinned Kubernetes version, local host tools.
- In-cluster PostgreSQL StatefulSet with a PVC.
- Migration init containers that run before the backend starts.
- Port-forward host access and cleanup instructions.
- Local validation evidence and M4 documentation.

Out of scope for M4:

- Argo CD, GitOps reconciliation, and drift/rollback demos (M5).
- Prometheus and Grafana (M6).
- Ingress, TLS, cloud load balancers, and paid infrastructure.
- Application feature changes.
- Production-grade PostgreSQL HA, backups, or secret management.

## 2. Current state and assumptions

- Milestones 1–4 are complete and validated end-to-end; `main` includes the
  branch-protection rule with eight required checks, including `helm`.
- Published images are public in GHCR and anonymously pullable:
  - `ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend:sha-3b6ba4b…`
  - `ghcr.io/vishruthmd/cloud-native-devsecops-platform/frontend:sha-3b6ba4b…`
- Host: Linux Mint 22.3, Docker Engine 29.10.0, 15 GiB RAM, 20 CPUs.
- Pinned local tooling: Minikube v1.39.0, Kubernetes v1.37.0, kubectl v1.37.4,
  Helm v3.22.2.
- Minikube profile `minikube` uses the Docker driver and containerd 2.3.4,
  with 2 CPUs, 4096 MiB memory, and a 20 GB disk. The node is Ready and the
  default StorageClass is `standard` (minikube-hostpath).
- At M4 time the chart defaulted to the last published M3 image SHA. The M4
  merge images were published, but GitOps tag updates waited for the M5 push
  path, which is now active (section 5).
- At M4 time branch protection blocked the existing `update-gitops` bot push.
  M4 therefore gated that job behind a repository variable and completed
  without it.

## 3. Target topology

```text
Browser :8080
    │ kubectl port-forward
    ▼
frontend Service (ClusterIP :8080)
    │
    ▼
frontend Deployment (Nginx, UID 101, read-only root FS)
    │ /api
    ▼
backend Service (ClusterIP :8000)
    │
    ▼
backend Deployment (Uvicorn, UID 10001)
    ├─ init: wait-for-postgres (pg_isready)
    ├─ init: alembic upgrade head
    └─ app container
    │
    ▼
PostgreSQL headless Service (:5432)
    │
    ▼
postgresql StatefulSet (UID 999)
    └─ PVC data-task-board-postgresql-0 (1Gi)
```

## 4. Chart design

Chart path: `helm/task-board`; release `task-board`; namespace `task-board`.

Templates:

| File | Purpose |
|---|---|
| `Chart.yaml` | Chart metadata, version `0.1.0`, appVersion `0.1.0` |
| `values.yaml` | Images, config, PostgreSQL, resources, probes, security contexts |
| `templates/_helpers.tpl` | Names, labels, component labels, image helper |
| `templates/configmap.yaml` | Non-secret app configuration |
| `templates/secret.yaml` | Demo-only database credentials and `DATABASE_URL` |
| `templates/postgres-service.yaml` | Headless PostgreSQL Service |
| `templates/postgres-statefulset.yaml` | PostgreSQL StatefulSet and PVC template |
| `templates/backend-deployment.yaml` | Backend Deployment, probes, migration init containers |
| `templates/backend-service.yaml` | Backend ClusterIP Service |
| `templates/frontend-deployment.yaml` | Frontend Deployment, probes, read-only Nginx mounts |
| `templates/frontend-service.yaml` | Frontend ClusterIP Service |
| `templates/NOTES.txt` | Port-forward and status commands |

Image contract:

```text
backend.image.repository  backend.image.tag
frontend.image.repository frontend.image.tag
```

The tags are immutable `sha-<full SHA>` values. `latest` is never used. The
GitOps update contract remains `.backend.image.tag` and `.frontend.image.tag`.

ConfigMap keys: `APP_ENV`, `LOG_LEVEL`, `CORS_ORIGINS`, `DB_CONNECT_TIMEOUT`,
`BACKEND_UPSTREAM`.

Secret keys: `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`,
`DATABASE_URL`. These are demo credentials committed for Minikube; Kubernetes
Secrets are runtime configuration, not encryption.

PostgreSQL:

- One-replica StatefulSet, headless Service `task-board-postgresql:5432`.
- PVC from `volumeClaimTemplates`, default 1 GiB, optional storage class.
- `PGDATA=/var/lib/postgresql/data/pgdata`.
- UID/GID/fsGroup 999; read-only root filesystem with writable `data`, `run`,
  and `tmp` mounts; `pg_isready` readiness/liveness probes.

Migrations:

- Backend init containers, not a Helm hook Job.
- `wait-for-postgres` waits on `pg_isready`, then `migrate` runs
  `alembic upgrade head`.
- One backend replica in M4 means one migration owner per rollout. A dedicated
  Job can be revisited in M5 if scaling requires it.
- A post-install hook Job was rejected because `helm install --wait` can wait
  for backend readiness before post-install hooks, which would deadlock.

Backend:

- One replica; ClusterIP Service on 8000.
- `livenessProbe` `/api/health/live`, `readinessProbe` `/api/health/ready`.
- UID/GID 10001, read-only root FS, writable `/tmp` emptyDir, drop ALL caps,
  `RuntimeDefault` seccomp.
- ConfigMap `envFrom`; `DATABASE_URL` from the Secret.
- Resources requests 100m/256Mi, limits 500m/512Mi.

Frontend:

- One replica; ClusterIP Service on 8080.
- `livenessProbe` and `readinessProbe` `/healthz`.
- UID/GID 101, read-only root FS, writable emptyDirs for `/tmp`,
  `/etc/nginx/conf.d`, `/var/cache/nginx`, `/var/log/nginx`.
- `BACKEND_UPSTREAM` from the ConfigMap.
- Resources requests 50m/64Mi, limits 200m/128Mi.

Host access:

```bash
kubectl port-forward svc/task-board-frontend 8080:8080 -n task-board
```

Ingress is intentionally deferred. Port-forward is the supported M4 host path
on Linux and macOS.

## 5. GitOps and branch protection

Post-M4 status (2026-12-09): this section records the M4-time plan. The
deploy-key path was selected and activated in M5. `GITOPS_DEPLOY_KEY` is a
repository-scoped write deploy key, **Deploy keys** is on the `main` ruleset
bypass with mode **Always**, the old classic branch-protection rule was removed,
and `GITOPS_UPDATE_ENABLED=true`. Build and Publish run
[48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
passed `Update GitOps values`; bot commit
`5f59a7e82445df2336eb446d504fb6f334778493` changed only
`helm/task-board/values.yaml`, setting both tags to `sha-29d01e4…`, and
triggered zero workflow runs. M5 then installed Argo CD v3.6.4, adopted the
release, and validated sync, drift/self-heal, and Git rollback locally; see
[m5-validation.md](m5-validation.md).

At M4 time, the chart made `helm/task-board/values.yaml` exist, which activated
the `update-gitops` candidate. Branch protection prevented the bot from pushing
to `main`. The job was therefore gated by:

```yaml
if: needs.preflight.outputs.chart_exists == 'true' &&
    github.ref == 'refs/heads/main' &&
    vars.GITOPS_UPDATE_ENABLED == 'true'
```

At M4 time `GITOPS_UPDATE_ENABLED` remained unset, and the owner planned to
choose one M5 strategy:

1. Add `github-actions[bot]` as a ruleset bypass actor.
2. Have the bot open a PR (requires a token that can trigger PR workflows).
3. Use a fine-grained `GITOPS_TOKEN` with contents/PR permissions.

The plan was to set the repository variable to `true` after the bypass was
configured. M5 chose the write deploy key instead and completed that step (see
the post-M4 status note above); the job updates the two image tags and commits
with `[skip ci]`.

## 6. Work breakdown and commit map

| Step | Change | Status |
|---|---|---|
| M4.0 | M4 plan | committed |
| M4.1 | Chart skeleton, values, helpers | committed |
| M4.2 | ConfigMap and Secret | committed |
| M4.3 | PostgreSQL StatefulSet and headless Service | committed |
| M4.4 | Backend Deployment, Service, migration init containers | committed |
| M4.5 | Frontend Deployment and Service | committed |
| M4.6 | GitOps repository-variable guard | committed |
| M4.7 | Makefile `helm-lint` / `helm-template` targets | committed |
| M4.7b | CI `helm` job with Helm v3.22.2 lint/template validation | committed |
| M4.8 | Local Minikube install/deploy/smoke/persistence validation | complete |
| M4.9 | Deployment, setup, README, architecture, and validation docs | committed |
| M4.10 | PR, branch-protection review, merge | merged |

## 7. Validation results

Environment:

- Minikube v1.39.0, Kubernetes v1.37.0, kubectl v1.37.4, Helm v3.22.2.
- Docker driver, containerd 2.3.4, 2 CPUs, 4096 MiB, 20 GB disk.
- Node Ready; StorageClass `standard`.

Results:

- `helm lint helm/task-board`: 1 chart linted, 0 failed (only informational
  `icon is recommended`).
- `helm template task-board helm/task-board --namespace task-board`: passed;
  8 resources rendered.
- `helm install task-board helm/task-board -n task-board --create-namespace
  --wait --timeout 10m`: deployed; all three pods Ready; PVC Bound at 1 GiB.
- Migration init logs: waited for PostgreSQL, then applied
  `0001_create_tasks`.
- `scripts/smoke-api.sh http://127.0.0.1:18080/api` through
  `kubectl port-forward`: passed full CRUD.
- Persistence: created a task, deleted `task-board-postgresql-0`, waited for
  the StatefulSet pod to return, then fetched the task successfully; the PVC
  remained Bound.
- Backend rollout restart: new pod completed the migration init container and
  became Ready.
- `helm upgrade task-board helm/task-board -n task-board --wait`: revision 2
  deployed.
- Cleanup: `helm uninstall` removed workloads but retained the PVC; deleting
  the PVC and namespace completed cleanup; a clean reinstall succeeded.
- Runtime checks: UIDs 10001 (backend), 101 (frontend), 999 (PostgreSQL); all
  three containers have a read-only root filesystem; `/tmp` is writable.

Remote validation (2026-12-09): PR #3 merged at `b46175fa4493ffb0f56ea9460216051fc65e758c`.
The `main` CI, Security Scan, and Build and Publish runs passed, including the
new required `helm` check. Both components published
`sha-b46175fa4493ffb0f56ea9460216051fc65e758c` with `linux/amd64` and
`linux/arm64`, and anonymous pulls succeeded. At M4 time `update-gitops` was
skipped because `GITOPS_UPDATE_ENABLED` was unset; it was activated later in M5
(run 48364284636, bot commit `5f59a7e`).

## 8. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Minikube memory pressure | 2 CPU / 4 GiB profile; keep only the app running; monitoring is M6 |
| GHCR image pull failure | Public packages, `IfNotPresent`, pre-pull validation; document anonymous access |
| PVC permissions with hostPath | StatefulSet uses fsGroup 999; validated non-root write to the PVC |
| Migration ordering | Init containers wait for PostgreSQL, then migrate before the API starts |
| Read-only root filesystem | Writable emptyDirs/PVC for `/tmp`, nginx config/cache/log, PostgreSQL runtime paths |
| Backend scale-out runs migrations per pod | M4 keeps one replica; revisit a dedicated Job when scaling |
| Branch protection blocks bot push (M4-time risk) | At M4 time `GITOPS_UPDATE_ENABLED` was unset and the job was dormant. M5 activated the `GITOPS_DEPLOY_KEY` deploy-key bypass (**Deploy keys**, mode **Always**) and removed the classic rule; the push path is tested |
| Helm 3 vs Argo CD Helm support | Chart uses stable `apiVersion: v2`; validate Argo CD rendering in M5 |
| Host access only via port-forward | Documented command; ingress is optional later |

## 9. File map

| Path | Action | Purpose |
|---|---|---|
| `helm/task-board/**` | add | Chart and templates |
| `docs/milestone-4-plan.md` | add | This plan |
| `docs/kubernetes-deployment.md` | add | Deploy, port-forward, values, persistence, cleanup, troubleshooting |
| `docs/m4-validation.md` | add | Validation evidence |
| `docs/setup-linux.md` | update | Minikube/kubectl/Helm versions and commands |
| `docs/setup-macos.md` | update | Same for macOS/Apple Silicon |
| `README.md` | update | M4 status, chart usage, docs links |
| `docs/architecture.md` | update | Kubernetes topology and chart design |
| `docs/implementation-plan.md` | update | M4 decisions and validation record |
| `Makefile` | update | `helm-lint`, `helm-template` |
| `.github/workflows/build-publish.yaml` | update | GitOps variable guard |
| `.github/workflows/ci.yaml` | update | Helm lint/template CI job and `helm` required check |

## 10. Owner actions and attention

1. **GitOps bot-push strategy (complete in M5).** The deploy-key path was
   selected and activated: `GITOPS_DEPLOY_KEY` is a repository-scoped write
   deploy key, **Deploy keys** is on the `main` ruleset bypass with mode
   **Always**, the old classic rule was removed, and
   `GITOPS_UPDATE_ENABLED=true`. Bot commit `5f59a7e` updated the chart tags to
   `sha-29d01e4…`. Argo CD installation and reconciliation were then completed
   in M5; PR #6 merged and the post-merge loop is verified
   ([m5-validation.md](m5-validation.md)).
2. Keep the Minikube profile resource limits in mind; monitoring is deferred
   to M6.

## 11. Definition of done

- [x] Chart exists and passes `helm lint` / `helm template`.
- [x] Minikube deploys the chart with all pods Ready.
- [x] Frontend reaches the backend through the in-cluster Service and CRUD smoke passes.
- [x] PostgreSQL uses a PVC and data survives a pod restart.
- [x] Probes, resources, ConfigMaps, Secret references, and non-root/read-only settings are present.
- [x] Port-forward access is documented.
- [x] Cleanup and clean reinstall are validated.
- [x] At M4 time the GitOps job was safely dormant under branch protection. It
      was activated in M5 with the deploy-key bypass (run 48364284636, bot
      commit `5f59a7e`).
- [x] M4 docs and PR are merged.
- [x] Helm CI job is added, validated, and active as the eighth required check.

Next action: M6 Prometheus and Grafana monitoring; M5 merged as PR #6 at
`ac58968` and its post-merge loop is verified
([m5-validation.md](m5-validation.md)). The deploy-key GitOps push path is
active.
