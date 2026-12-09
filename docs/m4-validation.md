# M4 Validation Record — Minikube and Helm

Status: **complete — merged and remotely validated** (2026-12-09)

This record captures the local evidence for Milestone 4: chart validation, the
Minikube deployment, CRUD smoke testing, persistence, runtime hardening,
upgrade, and cleanup. It also records the merged pull request and the trusted
`main` runs that followed it.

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
| GitOps gate | `vars.GITOPS_UPDATE_ENABLED` in the `update-gitops` condition | At M4 time the variable was unset and the job was skipped. Activated in M5: Build and Publish run [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636) passed `Update GitOps values`, and bot commit `5f59a7e` updated both tags to `sha-29d01e4…`. |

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

## 5. Remote validation and merge

The M4 pull request is
[PR #3](https://github.com/vishruthmd/cloud-native-devsecops-platform/pull/3);
it was merged into `main` at
`b46175fa4493ffb0f56ea9460216051fc65e758c`.

| Run | Result |
|---|---|
| [CI 48350274249](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48350274249) | Success. `backend`, `backend-postgres`, `frontend`, `compose-config`, and `helm` passed; `docker-build-scan` was skipped on `main` as designed. |
| [Security Scan 48350276339](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48350276339) | Success. `trivy-fs` passed. |
| [Build and Publish 48350274134](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48350274134) | Success. `Preflight`, all four publish jobs (backend/frontend × amd64/arm64), and both manifest merges passed; at M4 time `Update GitOps values` was skipped because `GITOPS_UPDATE_ENABLED` was unset. |

Branch protection now requires eight checks, including `helm`: `backend`,
`backend-postgres`, `frontend`, `docker-build-scan (backend)`,
`docker-build-scan (frontend)`, `compose-config`, `trivy-fs`, and `helm`.

Both components were published with these tags (and no `latest`):

```text
sha-b46175fa4493ffb0f56ea9460216051fc65e758c
sha-b46175fa4493ffb0f56ea9460216051fc65e758c-amd64
sha-b46175fa4493ffb0f56ea9460216051fc65e758c-arm64
```

Both final indexes contain `linux/amd64` and `linux/arm64`:

| Component | Index digest |
|---|---|
| Backend | `sha256:a182d52c047eee09351c4d6b6bbe88d3d298442ee2755b13ea12fe019d754ced` |
| Frontend | `sha256:bfe76bb6cbf6cd02f4f0d9490a7b51cdf8967d5c65682047c14326404312d7e3` |

Anonymous `docker buildx imagetools inspect` succeeded for both indexes, so the
M4 images are pullable without registry credentials.

Immediately after M4, the chart defaults still referenced the M3 image SHA
(`sha-3b6ba4b…`). The job was activated later in M5: Build and Publish run
[48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
passed `Update GitOps values`, and bot commit
`5f59a7e82445df2336eb446d504fb6f334778493` changed only
`helm/task-board/values.yaml`, setting `.backend.image.tag` and
`.frontend.image.tag` to `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40`. The bot
commit triggered zero workflow runs.

## 6. Cleanup evidence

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

## 7. Remaining follow-ups

- **M5: GitOps deploy-key path (complete).** The deploy-key strategy was
  selected and activated: `GITOPS_DEPLOY_KEY` is a repository-scoped write
  deploy key, **Deploy keys** is on the `main` ruleset bypass with mode
  **Always**, the old classic branch-protection rule was removed, and
  `GITOPS_UPDATE_ENABLED=true`.
  Run 48364284636 and bot commit `5f59a7e` validated the path, and the chart
  values now reference `sha-29d01e4…`.
- **M5: Argo CD reconciliation (complete and merged).** Argo CD v3.6.4 was
  installed non-HA in `argocd`, the Application adopted the existing
  `task-board` release with eight tracked resources and the PVC preserved, and
  sync, drift/self-heal, and Git rollback were validated locally on 2026-12-09.
  PR #6 merged at `ac58968`, and the post-merge publish-to-Argo loop is verified:
  bot commit `7bbcf94` triggered zero runs and synced as `main (7bbcf94)`,
  leaving the Application `Synced`/`Healthy`. Evidence is in
  [m5-validation.md](m5-validation.md).
