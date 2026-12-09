# M4 Validation Record — Minikube and Helm

Status: **complete — local validation passed; PR pending** (2026-12-09)

This record captures the local evidence for Milestone 4: chart validation, the
Minikube deployment, CRUD smoke testing, persistence, runtime hardening,
upgrade, and cleanup. The pull request has not been opened, so no remote CI, PR,
or branch-protection run results are recorded here.

Related: [M4 execution plan](milestone-4-plan.md) and
[Kubernetes deployment guide](kubernetes-deployment.md).

## 1. Environment

| Item | Value |
|---|---|
| Minikube | v1.39.0 |
| Kubernetes | v1.37.0 |
| kubectl | v1.37.4 |
| Helm | v3.22.2 |
| Driver and runtime | Docker driver, containerd 2.3.4 |
| Profile resources | 2 CPUs, 4096 MiB memory, 20 GB disk |
| Profile and node | `minikube`; single node `Ready` |
| Default StorageClass | `standard` |
| Chart | `helm/task-board` |
| Release and namespace | `task-board` / `task-board` |
| Backend image | `ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend:sha-3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58` |
| Frontend image | `ghcr.io/vishruthmd/cloud-native-devsecops-platform/frontend:sha-3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58` |

## 2. Architecture summary

The browser reaches the cluster only through `kubectl port-forward`; no ingress
was created. The frontend Service forwards to unprivileged Nginx, which proxies
`/api` to the backend Service. The backend runs Uvicorn behind migration init
containers that wait for PostgreSQL and run `alembic upgrade head` before the
API starts. PostgreSQL is a single-replica StatefulSet behind a headless
Service, with its data on a 1 GiB PVC. The ConfigMap supplies non-secret
settings, and the chart-managed demo Secret supplies database credentials and
`DATABASE_URL`.

```text
Browser
  │ http://localhost:8080
  │ kubectl port-forward svc/task-board-frontend 8080:8080
  ▼
Service task-board-frontend:8080
  ▼
frontend Deployment (Nginx, UID 101)
  │ /api → http://task-board-backend:8000
  ▼
Service task-board-backend:8000
  ▼
backend Deployment (Uvicorn, UID 10001)
  ├─ init: wait-for-postgres
  ├─ init: alembic upgrade head
  ▼
Service task-board-postgresql:5432 (headless)
  ▼
PostgreSQL StatefulSet (UID 999)
  └─ PVC data-task-board-postgresql-0 (1 GiB)
```

The backend runs one replica in M4, so the migration init containers have a
single migration owner per rollout.

## 3. Validation checks

| Check | Command or evidence | Result |
|---|---|---|
| Chart lint | `helm lint helm/task-board` | 1 chart linted, 0 failed. The only message was the informational `icon is recommended` notice. |
| Chart render | `helm template task-board helm/task-board --namespace task-board` | 8 resources rendered: 1 Secret, 1 ConfigMap, 3 Services, 2 Deployments, and 1 StatefulSet. |
| Install | `helm install task-board helm/task-board --namespace task-board --create-namespace --wait --timeout 10m` | Release deployed with 3 pods Ready. |
| Storage | `kubectl get pvc -n task-board` | `data-task-board-postgresql-0` was Bound at 1Gi. |
| Migration | Backend migration init container logs | Waited for PostgreSQL, then applied `0001_create_tasks`. |
| Host access and CRUD | `kubectl port-forward svc/task-board-frontend 8080:8080`, then full CRUD smoke against `http://localhost:8080/api` | Passed. |
| Persistence | Deleted `task-board-postgresql-0`, waited for the replacement pod and backend rollout, then fetched the task | Task was still returned; the PVC remained Bound. |
| Migration idempotence | Backend Deployment rollout restart | Migration init ran again and the new backend pod became Ready. |
| Upgrade | `helm upgrade task-board helm/task-board -n task-board --wait` | Revision 2 deployed successfully. |
| Runtime users | `id` inside the running containers | Backend UID 10001, frontend UID 101, PostgreSQL UID 999. |
| Runtime filesystem | Container security contexts and `/tmp` write check | All three containers had read-only root filesystems; `/tmp` was writable. |
| Ingress | Cluster resource inspection and host access path | No ingress was used; port-forward is the supported host access. |
| GitOps gate | `vars.GITOPS_UPDATE_ENABLED` in the `update-gitops` condition | Job is dormant behind the unset variable; branch protection is active. |

## 4. Persistence test

With the port-forward active:

1. Create a task and capture its ID:

   ```bash
   TASK_ID="$(curl -fsS -X POST http://localhost:8080/api/tasks \
     -H 'Content-Type: application/json' \
     -d '{"title":"m4-persistence-check"}' \
     | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')"
   ```

2. Confirm the PostgreSQL pod and PVC:

   ```bash
   kubectl get pod task-board-postgresql-0 -n task-board
   kubectl get pvc data-task-board-postgresql-0 -n task-board
   ```

3. Delete the PostgreSQL pod:

   ```bash
   kubectl delete pod task-board-postgresql-0 -n task-board
   ```

4. Wait for the replacement StatefulSet pod and the backend rollout:

   ```bash
   kubectl rollout status statefulset/task-board-postgresql -n task-board --timeout=180s
   kubectl rollout status deployment/task-board-backend -n task-board --timeout=180s
   ```

5. Fetch the task and recheck the PVC:

   ```bash
   curl -fsS "http://localhost:8080/api/tasks/$TASK_ID"
   kubectl get pvc data-task-board-postgresql-0 -n task-board
   ```

Observed: the replacement PostgreSQL pod became Ready, the backend rollout
completed, the previously created task was returned successfully, and the PVC
remained Bound. The backend rollout restart also re-ran the migration init
containers and produced a Ready pod.

## 5. Cleanup evidence

```bash
helm uninstall task-board -n task-board
kubectl get pvc -n task-board
kubectl delete pvc data-task-board-postgresql-0 -n task-board
kubectl delete namespace task-board
```

Observed:

- `helm uninstall` removed the application workloads but retained the
  `data-task-board-postgresql-0` PVC.
- Deleting the PVC and the `task-board` namespace completed cleanup.
- A clean reinstall with `helm install task-board helm/task-board --namespace
  task-board --create-namespace --wait --timeout 10m` succeeded.

## 6. Remaining follow-ups

- **Merge the M4 PR.** Open the pull request from `m4/minikube-helm`, let the
  required checks pass, and merge. Add the PR and run URLs to this record once
  they exist; no remote result is claimed yet.
- **Owner decides the GitOps bot bypass.** Choose a ruleset bypass, a bot pull
  request, or a fine-grained token strategy, document the decision in
  [ci-cd.md](ci-cd.md), and set `GITOPS_UPDATE_ENABLED=true` only after the path
  is tested. Until then the `update-gitops` job remains dormant.
- **Optional Helm CI required check.** If the Helm lint/template job is adopted
  as a required check, add the `helm` check to branch protection and confirm it
  on the M4 PR.
