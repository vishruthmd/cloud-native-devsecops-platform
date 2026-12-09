# Kubernetes Deployment (Minikube + Helm)

This guide deploys the Task Board to a local Minikube cluster with the
`helm/task-board` chart. It is the M4 host-access path: a port-forward to the
frontend Service, with no ingress, TLS, or paid load balancer.

## 1. Prerequisites

- Docker Engine or Docker Desktop, running.
- Minikube v1.39.0.
- Kubernetes v1.37.0 (the cluster version pinned below).
- kubectl v1.37.4.
- Helm v3.22.2.
- About 4 GiB of free memory for the Minikube container plus host overhead.

Install the host tools with the pinned commands in
[Linux setup](setup-linux.md#3-minikube-kubectl-helm-required-from-milestone-4)
or [macOS setup](setup-macos.md#3-minikube-kubectl-helm-required-from-milestone-4).
The published images are public in GHCR, so no image-pull secret is required.

## 2. Start and verify the cluster

```bash
minikube start \
  --driver=docker \
  --cpus=2 \
  --memory=4096 \
  --disk-size=20g \
  --kubernetes-version=v1.37.0

kubectl get nodes
minikube status
kubectl get storageclass
```

Expected: one `minikube` node is `Ready`, the profile is `OK`, and
`standard` is the default StorageClass.

## 3. Validate the chart

```bash
helm lint helm/task-board
helm template task-board helm/task-board --namespace task-board > /tmp/task-board.yaml
```

The render contains the ConfigMap, Secret, three Services, two Deployments, and
the PostgreSQL StatefulSet. `helm lint` may print the informational
`icon is recommended` message; it does not fail the chart.

## 4. Install the release

```bash
helm install task-board helm/task-board \
  --namespace task-board \
  --create-namespace \
  --wait \
  --timeout 10m
```

The chart deploys:

| Resource | Name |
|---|---|
| Frontend Deployment/Service | `task-board-frontend` |
| Backend Deployment/Service | `task-board-backend` |
| PostgreSQL StatefulSet/headless Service | `task-board-postgresql` |
| ConfigMap | `task-board-config` |
| Secret (demo credentials) | `task-board-secret` |
| PVC | `data-task-board-postgresql-0` |

Check the result:

```bash
kubectl get pods,svc,pvc -n task-board
kubectl get events -n task-board --sort-by=.lastTimestamp | tail -20
```

Expected: three pods `Running` and `Ready`; the PVC `Bound` at 1 GiB; the
backend Service on 8000, frontend Service on 8080, and a headless PostgreSQL
Service on 5432.

### Migration behavior

The backend Deployment has two init containers:

1. `wait-for-postgres` polls `pg_isready` against `task-board-postgresql:5432`.
2. `migrate` runs `alembic upgrade head`.

The backend container starts only after both succeed. M4 uses one backend
replica, so there is one migration owner per rollout. A dedicated migration Job
is a future option if the backend is scaled out.

## 5. Access the application

In one terminal:

```bash
kubectl port-forward svc/task-board-frontend 8080:8080 -n task-board
```

Open <http://localhost:8080>. In another terminal, run the shared CRUD smoke
test through the frontend's Nginx proxy:

```bash
./scripts/smoke-api.sh http://localhost:8080/api
```

The smoke script covers health, readiness, create, list, fetch, update, delete,
and the 404 error shape. No ingress or TLS is used in M4.

## 6. Values and configuration

The image contract is:

```yaml
backend:
  image:
    repository: ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend
    tag: sha-<full SHA>
frontend:
  image:
    repository: ghcr.io/vishruthmd/cloud-native-devsecops-platform/frontend
    tag: sha-<full SHA>
```

The chart initially defaulted to the M3 images (`sha-3b6ba4b…`). The active
`update-gitops` job now updates both keys on a trusted `main` publish: bot
commit `5f59a7e` set them to `sha-29d01e4…`. Adding Argo CD reconciliation is
the M5 step; it is not installed yet. Never use `latest`.

Useful overrides:

```bash
# Deploy a different published SHA
helm upgrade --install task-board helm/task-board \
  -n task-board \
  --set backend.image.tag=sha-<full SHA> \
  --set frontend.image.tag=sha-<full SHA> \
  --wait --timeout 10m

# Resize the PostgreSQL PVC for a fresh install
helm upgrade --install task-board helm/task-board \
  -n task-board \
  --set postgresql.persistence.size=2Gi \
  --wait --timeout 10m
```

The ConfigMap carries `APP_ENV`, `LOG_LEVEL`, `CORS_ORIGINS`,
`DB_CONNECT_TIMEOUT`, and `BACKEND_UPSTREAM`. The chart-managed Secret carries
the demo PostgreSQL credentials and the generated `DATABASE_URL`.

The demo password is committed for local Minikube use only. Kubernetes Secrets
are runtime configuration storage, not encryption; use an external secret
manager for any real deployment.

## 7. Update, restart, and persistence

Upgrade with the same or new values:

```bash
helm upgrade task-board helm/task-board -n task-board --wait --timeout 10m
helm history task-board -n task-board
```

Restart the backend and confirm the migration init runs again:

```bash
kubectl rollout restart deployment/task-board-backend -n task-board
kubectl rollout status deployment/task-board-backend -n task-board --timeout=300s
```

PostgreSQL data lives on the `data-task-board-postgresql-0` PVC. To verify
persistence, create a task through the API, delete the database pod, wait for
the replacement, and fetch the task again:

```bash
kubectl delete pod task-board-postgresql-0 -n task-board
kubectl rollout status statefulset/task-board-postgresql -n task-board --timeout=180s
kubectl rollout status deployment/task-board-backend -n task-board --timeout=180s
kubectl get pvc data-task-board-postgresql-0 -n task-board
```

The task should still be returned and the PVC should remain `Bound`.

## 8. Cleanup

```bash
helm uninstall task-board -n task-board
```

A StatefulSet's PVC is retained by default. To remove all local data:

```bash
kubectl get pvc -n task-board
kubectl delete pvc data-task-board-postgresql-0 -n task-board
kubectl delete namespace task-board
```

Stop or delete the local cluster when it is not needed:

```bash
minikube stop
# or, to remove the profile and its data:
minikube delete
```

## 9. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Pods stuck in `ImagePullBackOff` | GHCR package visibility or network issue | Confirm the package is public and anonymously pullable; test with a temporary pod or `crictl pull` inside Minikube |
| PVC stays `Pending` | StorageClass or provisioner issue | `kubectl get storageclass`; ensure `standard` exists and the Minikube storage-provisioner pod is Running |
| Backend init container waits forever | PostgreSQL Service/DNS or readiness failure | `kubectl logs -n task-board deploy/task-board-backend -c wait-for-postgres`; check the StatefulSet pod and headless Service |
| Migration init fails | Database credentials or migration error | Check the `migrate` init logs; confirm the Secret `DATABASE_URL` and PostgreSQL logs |
| `helm install` times out | Workloads not Ready within 10 minutes | Inspect pods/events; run `helm status task-board -n task-board`; fix the underlying readiness failure |
| Frontend starts but `/api` returns 502 | Backend Service has no Ready endpoints | Check backend readiness and the `BACKEND_UPSTREAM` ConfigMap value |
| Port-forward connection refused | Service not Ready or forwarder exited | Check `kubectl get svc,pods -n task-board`; rerun the port-forward and watch its output |
| Container root filesystem errors | Missing writable emptyDir for a runtime path | Keep the chart's `/tmp`, Nginx, and PostgreSQL writable mounts; do not remove them while `readOnlyRootFilesystem` is true |
| Minikube OOM or host pressure | 4 GiB cluster profile on a busy host | Stop other workloads; keep monitoring disabled until M6; use `minikube stop` when finished |
| `update-gitops` skipped | `GITOPS_UPDATE_ENABLED` is not `true`, the deploy key or `main` ruleset bypass is missing, or the chart/`main`-ref guard failed | Confirm the variable is `true`, `GITOPS_DEPLOY_KEY` matches the write deploy key, **Deploy keys** remains on the `main` ruleset bypass with mode **Always**, and the job ran on `main` with the values file present. The M3/M4 skips were historical, before activation in M5 (run 48364284636) |

## 10. Security and GitOps notes

- App containers run as UIDs 10001 (backend), 101 (frontend), and 999
  (PostgreSQL), with read-only root filesystems, writable emptyDirs/PVC, dropped
  capabilities, and `RuntimeDefault` seccomp.
- The chart-managed Secret contains demo credentials only.
- No ingress, TLS, or image-pull secret is part of M4.
- `update-gitops` is active: repository variable `GITOPS_UPDATE_ENABLED` is
  `true`, and the job pushes with the `GITOPS_DEPLOY_KEY` repository-scoped
  write deploy key; **Deploy keys** is on the `main` ruleset bypass list with
  mode **Always**. Build and Publish run
  [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
  passed `Update GitOps values` and pushed bot commit `5f59a7e`, which changed
  only `helm/task-board/values.yaml`.
- M5 adds Argo CD reconciliation (not installed yet); M6 adds Prometheus and
  Grafana.

See the [M4 validation record](m4-validation.md) for the exact local evidence
and the [M4 execution plan](milestone-4-plan.md) for the design decisions.
