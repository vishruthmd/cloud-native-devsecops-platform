# Kubernetes Deployment (Minikube + Helm + Argo CD)

This guide deploys the Task Board to a local Minikube cluster with the
`helm/task-board` chart. A fresh cluster can be installed with Helm; the supported
M5 steady state is Argo CD v3.6.4, which reconciles the chart from Git and owns
the adopted release. Host access remains a port-forward to the frontend Service,
with no ingress, TLS, or paid load balancer. Milestone 6 adds a locally validated
Prometheus and Grafana stack in the `observability` namespace; its PR is
pending.

## 1. Prerequisites

- Docker Engine or Docker Desktop, running.
- Minikube v1.39.0.
- Kubernetes v1.37.0 (the cluster version pinned below).
- kubectl v1.37.4.
- Helm v3.22.2 for a fresh manual install.
- Argo CD v3.6.4 for GitOps reconciliation; the CLI is optional.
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

## 4. Install the release (fresh Helm path)

This is the fresh manual path. In the current environment the release already
exists and was adopted by Argo CD; read "Argo CD ownership" below before running
any Helm write command.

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
| PVC (created by the StatefulSet) | `data-task-board-postgresql-0` |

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

The backend container starts only after both succeed. The chart uses one backend
replica, so there is one migration owner per rollout. A dedicated migration Job
is a future option if the backend is scaled out.

### Argo CD ownership (M5)

Argo CD v3.6.4 is installed non-HA in the `argocd` namespace on Kubernetes
v1.37.0. Its Application `task-board` tracks
`https://github.com/vishruthmd/cloud-native-devsecops-platform.git` at revision
`main`, path `helm/task-board`, release name `task-board`, and destination
namespace `task-board`, with automated sync, prune, self-heal, and
`CreateNamespace=true`.

Bootstrap or verify the install and Application:

```bash
kubectl apply --server-side --force-conflicts -k argocd/install
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
kubectl apply -f argocd/applications/task-board.yaml
kubectl -n argocd port-forward svc/argocd-server 8081:443
```

Open <https://localhost:8081> with the self-signed certificate. Retrieve the
admin password into a shell variable only; never echo, paste, or commit it.

The Application adopted the existing release rather than reinstalling it: eight
resources are tracked, PVC `data-task-board-postgresql-0` remains `Bound` at
1 GiB and is not tracked by Argo CD (the StatefulSet creates it), and Helm
history remains at revision 4 as a frozen audit record. Helm is no longer the
operational owner. Do not run `helm upgrade`, `helm rollback`, or
`helm uninstall` without owner approval; make changes in Git and let Argo CD
sync.

Operations and rollback: [argocd-gitops.md](argocd-gitops.md). Local evidence:
[m5-validation.md](m5-validation.md).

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
and the 404 error shape. No ingress or TLS is used in M4–M6.

### Monitoring stack (M6)

M6 adds a separate `observability` namespace with two Helm releases. The Task
Board Application remains Argo-managed; the monitoring stack is bootstrapped
with Helm and is not an Argo CD Application.

| Release | Chart | Components |
|---|---|---|
| `prometheus` | `prometheus-community/prometheus` 31.0.2 (Prometheus v3.16.0) | server, kube-state-metrics 9.1.1 (v2.20.0), node-exporter 6.0.0 (v1.13.1); Alertmanager and Pushgateway disabled; no PVC |
| `grafana` | `grafana-community/grafana` 14.8.0 (Grafana 13.4.0) | dashboard sidecar, datasource UID `prometheus`, local `grafana-admin` Secret; no PVC |

Prometheus scrapes the static job `task-board-backend` at
`task-board-backend.task-board.svc.cluster.local:8000/metrics`, plus cluster
metrics from kube-state-metrics, node-exporter, and kubelet/cAdvisor. Grafana
provisions dashboard UID `task-board` (title
`Task Board — Application and Cluster`) with eight application and workload
panels. Host access is port-forward only, one forward per terminal:

```bash
kubectl -n observability port-forward svc/prometheus-server 9090:80
kubectl -n observability port-forward svc/grafana 3000:80
```

Prometheus is at <http://localhost:9090>; Grafana is at
<http://localhost:3000>. Read the Grafana admin password from the
`grafana-admin` Secret into a shell variable only; never echo or commit it.
There is no ingress, TLS, or LoadBalancer, and the `observability` namespace has
no PVC.

M6 was implemented and locally validated on `m6/observability`; the PR is
pending. The Git-tracked backend image (`sha-ac58968…`) predates M6 and does not
expose `/metrics`. Local validation temporarily patched the live Deployment to
`task-board-backend:m6-local` and then restored the original image, so the
`task-board-backend` target is down until the M6 image is published and Argo CD
syncs it. Do not leave a local image patch as a deployment step; the normal
post-merge publish path supplies the image. Operations are in
[the monitoring guide](monitoring.md); evidence is in
[m6-validation.md](m6-validation.md).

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
`update-gitops` job updates both keys on a trusted `main` publish: bot commit
`5f59a7e` set them to `sha-29d01e4…`, and Argo CD consumed that commit as desired
state. Argo CD owns the adopted release, so change values in Git, not with Helm.
Do not run `helm upgrade`, `helm rollback`, or `helm uninstall` without owner
approval. Never use `latest`.

The override commands below are for a fresh, non-adopted local install; on the
adopted release they are owner-approved exceptions only.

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

On the adopted release, update `helm/task-board/values.yaml` in Git, commit, and
let Argo CD sync. `helm history task-board -n task-board` remains readable for
audit, but it stays at revision 4 unless an owner approves a Helm write. For a
fresh, non-adopted install only:

```bash
helm upgrade task-board helm/task-board -n task-board --wait --timeout 10m
helm history task-board -n task-board
```

Live `kubectl` changes are drift and self-heal back to Git; commit durable
changes instead. A live pod restart is a debugging action:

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

The adopted release is owned by Argo CD, so do not start with `helm uninstall`.
Delete the Application without cascading to the workloads, then remove Argo CD
separately. This keeps the workloads and the PostgreSQL PVC unless you
explicitly delete them:

```bash
kubectl delete -f argocd/applications/task-board.yaml
# alternative with the CLI:
# argocd app delete task-board --cascade=false

kubectl delete namespace argocd
```

The Application has no cascading finalizer, so its workloads and PVC remain.
Only for intentional data loss, delete the application PVC and namespace:

```bash
kubectl delete pvc data-task-board-postgresql-0 -n task-board
kubectl delete namespace task-board
```

If you installed the release with Helm and never adopted it in Argo CD,
`helm uninstall task-board -n task-board` remains valid and retains a
StatefulSet-created PVC. It is not the cleanup path for the adopted M5 release.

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
| Argo CD pods not Running or `argocd-server` not Ready | Control plane still starting, image pull failure, or memory pressure | `kubectl -n argocd get pods,events`; wait for the rollout commands above; check node pressure before adding any resource patch |
| Application reports `OutOfSync` | Live drift or a Git revision mismatch | Run `argocd app diff task-board` and `argocd app get task-board`; let self-heal or sync from Git. Do not patch live resources to force a match |
| Application stuck `Progressing` or `Degraded` | Workload not Ready, image pull failure, or migration error | Inspect `kubectl -n task-board get pods,events` and the Application conditions; fix the underlying workload, then refresh or sync |
| Container root filesystem errors | Missing writable emptyDir for a runtime path | Keep the chart's `/tmp`, Nginx, and PostgreSQL writable mounts; do not remove them while `readOnlyRootFilesystem` is true |
| Minikube OOM or host pressure | 4 GiB cluster profile on a busy host | Stop other workloads; uninstall the M6 observability releases when monitoring is not needed; use `minikube stop` when finished |
| `update-gitops` skipped | `GITOPS_UPDATE_ENABLED` is not `true`, the deploy key or `main` ruleset bypass is missing, or the chart/`main`-ref guard failed | Confirm the variable is `true`, `GITOPS_DEPLOY_KEY` matches the write deploy key, **Deploy keys** remains on the `main` ruleset bypass with mode **Always**, and the job ran on `main` with the values file present. The M3/M4 skips were historical, before activation in M5 (run 48364284636) |

## 10. Security and GitOps notes

- App containers run as UIDs 10001 (backend), 101 (frontend), and 999
  (PostgreSQL), with read-only root filesystems, writable emptyDirs/PVC, dropped
  capabilities, and `RuntimeDefault` seccomp.
- The chart-managed Secret contains demo credentials only.
- No ingress, TLS, or image-pull secret is part of M4–M6. The M6 monitoring
  stack uses ClusterIP Services and port-forward only.
- The Grafana admin credentials live in a local-only `grafana-admin` Secret
  created outside Git; no observability Secret is committed.
- The observability stack has no PVC, ingress, TLS, LoadBalancer, or paid
  resource; Prometheus and Grafana storage is `emptyDir`.
- `update-gitops` is active: repository variable `GITOPS_UPDATE_ENABLED` is
  `true`, and the job pushes with the `GITOPS_DEPLOY_KEY` repository-scoped
  write deploy key; **Deploy keys** is on the `main` ruleset bypass list with
  mode **Always**. Build and Publish run
  [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
  passed `Update GitOps values` and pushed bot commit `5f59a7e`, which changed
  only `helm/task-board/values.yaml`.
- Argo CD v3.6.4 is installed non-HA in `argocd` and owns the adopted release.
  It clones the public repository over HTTPS anonymously and stores no
  repository credential. M6 includes Prometheus and Grafana in the
  `observability` namespace, bootstrapped with Helm and not managed by Argo CD;
  Task Board Application ownership is unchanged. The stack is locally validated
  and its PR is pending.

See the [M4 validation record](m4-validation.md) and
[M4 execution plan](milestone-4-plan.md) for the M4 design,
[Argo CD operations](argocd-gitops.md) with the
[M5 validation record](m5-validation.md) for the GitOps layer, and the
[monitoring guide](monitoring.md) with the
[M6 validation record](m6-validation.md) for M6 observability.
