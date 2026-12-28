# Milestone 5 — Argo CD GitOps Execution Plan

Status: **complete and merged** — implemented and locally validated on
2026-12-09; PR #6 merged and post-merge loop verified

Branch: `m5/argocd-gitops`

## Outcome (2026-12-09)

M5 was implemented and locally validated on `m5/argocd-gitops`, then merged as
[PR #6](https://github.com/vishruthmd/cloud-native-devsecops-platform/pull/6) at
`2026-12-09T19:09:01Z` (merge commit `ac58968`). All nine check runs on head
`fe053f5` passed, including the eight required checks. Argo CD v3.6.4 was
installed non-HA in `argocd`, and the Application adopted the existing
`task-board` Helm release with eight tracked resources and the 1 GiB PVC
preserved. Git sync, drift/self-heal, and Git rollback were observed, ending the
pre-merge phase `Synced`/`Healthy` on `main` at `5f59a7e`. Local checks
(`helm lint`, `helm template`, actionlint, Trivy filesystem scan, the Argo CD
Application server dry-run, and the final CRUD smoke) passed.

The post-merge loop was then verified: CI run 48382408956, Security Scan run
48382408970, and Build and Publish run 48382409383 all succeeded on `ac58968`;
Build and Publish created bot commit `7bbcf94`, which changed only
`helm/task-board/values.yaml`, set both tags to `sha-ac589686…`, and triggered
zero workflow runs. Argo CD history ID 4 synced `main (7bbcf94)` at
`19:10:54Z`; the Application is `Synced`/`Healthy` at `7bbcf94` with both
deployments `1/1` on `sha-ac589686…` and the PVC `Bound` at 1Gi. CRUD smoke
passed after the rollout, and the final status was observed at `19:12:19Z`.
Evidence is in [m5-validation.md](m5-validation.md); the operations guide is
[argocd-gitops.md](argocd-gitops.md).

This plan installs Argo CD v3.6.4 in the existing Minikube cluster, adopts the
running `task-board` Helm release with an Application that tracks
`helm/task-board` on `main`, and proves the five FR-07 behaviors with a Git
change, a live drift edit, and a Git revert. It also corrects documentation that
still calls `update-gitops` dormant and records the image-tag update loop. Every
validation statement here is planned; observed evidence will go in
`docs/m5-validation.md`.

## 1. Goal and exit criteria (PRD M5 / FR-07)

Goal: make Git the deployment source of truth for the Task Board. Argo CD must
report the application and its resources, detect a committed deployment change,
synchronize the cluster, detect and reconcile manual drift, and demonstrate
rollback through Git history.

PRD Milestone 5 exit criterion:

> A Git configuration change results in the expected cluster state.

PRD FR-07 acceptance points:

> - Argo CD reports the application and its resources.
> - A committed deployment change is detected.
> - The cluster synchronizes with Git.
> - Manual drift is detected and can be reconciled.
> - Rollback is demonstrated using a Git revert or a previously published image
>   tag.

| FR-07 acceptance point | Concrete M5 check | Planned evidence |
|---|---|---|
| Argo CD reports the application and its resources. | `argocd app get task-board` and `argocd app resources task-board` show the Application and the eight chart resources. | Sync/health status, project, revision, resource list, timestamp. |
| A committed deployment change is detected. | Commit `config.logLevel: debug` on `m5/gitops-demo` and refresh Argo. | Demo commit SHA, observed revision, detection timestamp. |
| The cluster synchronizes with Git. | Argo auto-syncs; the live ConfigMap has `LOG_LEVEL=debug`; the backend rolls out via `checksum/config`. | Sync result, live value, rollout evidence, Synced status. |
| Manual drift is detected and can be reconciled. | Scale the frontend to 2 replicas; observe `OutOfSync`; Argo self-heals to 1. | Replica counts and sync status before/during/after. |
| Rollback is demonstrated using a Git revert or a previously published image tag. | Revert `5f59a7e` on the demo branch, sync to `sha-3b6ba4b…`, then revert the revert and restore `main`. | Revert SHAs, Argo revisions, pod images, final tags. |

M5 is complete only when all five checks are observed, the final state is
`Synced`/`Healthy` on `main` with `sha-29d01e4…` images, and the evidence is in
`docs/m5-validation.md`.

## 2. Scope and non-goals

In scope: non-HA Argo CD v3.6.4 in Minikube; `argocd/applications/task-board.yaml`;
adoption of the existing release; sync, drift, reconciliation, and Git rollback
demos; image-tag loop documentation; docs corrections; a validation record.

Out of scope: Prometheus/Grafana (M6); ingress, TLS, or a paid load balancer;
application feature changes; replacing the deploy-key GitOps automation; Argo CD
HA, SSO, production hardening, or self-management; app-of-apps or
ApplicationSets.

Constraints: no paid resources, no secrets in Git or logs, no direct push to
`main`, and no branch-protection or ruleset changes.

## 3. Current state and assumptions

Verified at plan time (2026-12-09):

- `main` HEAD is `5f59a7e82445df2336eb446d504fb6f334778493`; the repository is
  public at `git@github.com:vishruthmd/cloud-native-devsecops-platform.git`.
- `main` is protected by a ruleset with eight required checks: `backend`,
  `backend-postgres`, `frontend`, `docker-build-scan (backend)`,
  `docker-build-scan (frontend)`, `compose-config`, `trivy-fs`, and `helm`.
- Minikube v1.39.0 runs Kubernetes v1.37.0 with kubectl v1.37.4 and Helm
  v3.22.2 on the Docker driver, 2 CPUs, 4096 MiB, and `standard` StorageClass.
- Helm release `task-board` in namespace `task-board` is revision 4, chart
  `task-board-0.1.0`. Both images use
  `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40`; pods are Ready; PVC
  `data-task-board-postgresql-0` is Bound at 1Gi.
- Argo CD is not installed, and `argocd/` does not exist at plan time.
- `update-gitops` is active: `build-publish.yaml` run
  [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
  passed all four publish jobs, both merge jobs, and `update-gitops`. Bot commit
  `5f59a7e` updated both tags; zero workflow runs were triggered for `5f59a7e`.
  The write deploy key is `GITOPS_DEPLOY_KEY`; the bypass actor is **Deploy
  keys** with mode **Always**; classic protection was removed.

The chart is unchanged by M5, and the values file pins the same tags the live
release runs. That is the basis for adoption in section 7.

### Assumptions and open questions

- Git demos use a temporary `m5/gitops-demo` branch because `main` is protected.
  Only the live Application's `targetRevision` is patched; the committed
  manifest always says `main`.
- No credential or admin action is expected because the repository is public
  and Argo CD can clone over HTTPS anonymously. If it becomes private, Argo CD
  needs a read-only repository credential, which is an owner decision.
- The M5 branch also corrects the stale comment in
  `.github/workflows/build-publish.yaml` that still calls the job "intentionally
  dormant". That makes the M5 merge a non-ignored change, so
  `build-publish.yaml` may run after merge; this is acceptable and gives a real
  post-merge loop check. The owner opens and merges the PR. No post-merge
  result will be claimed before it is observed.
- Pushing `m5/gitops-demo` is assumed permitted. If not, the owner pushes it.
- Host port 8081 is assumed free; use another port and update the guide if not.

## 4. Target topology and ownership

```text
Minikube cluster
└─ namespace argocd
   └─ Argo CD v3.6.4 (non-HA)
        │  watches/fetches over HTTPS
        ▼
      GitHub: vishruthmd/cloud-native-devsecops-platform
        └─ helm/task-board @ main
        │  desired state (Helm render)
        ▼
   namespace task-board
   ├─ frontend Deployment/Service ──┐
   ├─ backend Deployment/Service ───┴── pull immutable sha-<commit> ──▶ GHCR
   └─ PostgreSQL StatefulSet (postgres:17.8-alpine from Docker Hub)
        └─ PVC data-task-board-postgresql-0 (1Gi, standard)

Host :8081 ── port-forward ──▶ svc/argocd-server (argocd)
Host :8080 ── port-forward ──▶ svc/task-board-frontend (task-board)
```

Bootstrap ownership is human: `kubectl` applies the pinned Argo CD install and
the Application. Steady state belongs to Argo CD, which renders the chart,
applies the eight resources, prunes removed resources, and reverts live edits.
Argo CD does not manage its own installation, and there is no app-of-apps.

| Object | Bootstrap owner | Steady-state owner |
|---|---|---|
| Argo CD installation and namespace | Human with `kubectl` | Human; not self-managed |
| Application object | Human with `kubectl` | Human; Git/PR then re-apply |
| Eight chart resources | Helm revision 4, then adopted | Argo CD from `main` |
| PostgreSQL PVC | StatefulSet controller | StatefulSet controller; not tracked by Argo |
| Image tags in values | `update-gitops` bot commit | Git history, then Argo sync |

After adoption, Helm is not the operational owner. Do not run `helm upgrade`,
`helm rollback`, or `helm uninstall` without owner approval; Helm annotations and
history remain as audit records.

## 5. Argo CD installation method and pinned version

Pin **Argo CD v3.6.4**, released 2026-12-02:
<https://github.com/argoproj/argo-cd/releases/tag/v3.6.4>. The official
installation documentation's tested-version matrix lists Argo CD 3.6 against
Kubernetes v1.37, v1.36, v1.35, and v1.34, so it is tested on this cluster's
v1.37.0:
<https://argo-cd.readthedocs.io/en/stable/operator-manual/installation/>.
Do not use a `stable` manifest. Non-HA is intentional for single-node Minikube;
HA adds replicas and memory pressure without value here.

`argocd/install/kustomization.yaml` references the pinned upstream manifest and
the namespace:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

namespace: argocd

resources:
  - namespace.yaml
  - https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
```

`argocd/install/namespace.yaml` is a one-object Namespace manifest for `argocd`.
Keeping that namespace avoids the ClusterRoleBinding patch a custom namespace
would require. Server-side apply is required because the CRDs are too large for
the client-side last-applied annotation; `--force-conflicts` handles field
manager conflicts on re-apply.

```bash
kubectl apply --server-side --force-conflicts -k argocd/install
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
kubectl -n argocd get pods,svc
kubectl get crd applications.argoproj.io appprojects.argoproj.io applicationsets.argoproj.io
kubectl kustomize argocd/install | grep 'image:' | sort -u
```

Port-forward the server on host port 8081, not 8080, which the frontend uses:

```bash
kubectl -n argocd port-forward svc/argocd-server 8081:443
```

The UI is <https://localhost:8081> with a self-signed certificate. Retrieve the
admin password into a variable and pass it directly; never echo, paste, or
commit it:

```bash
ARGOCD_ADMIN_PASSWORD="$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 --decode)"
argocd login localhost:8081 --username admin --password "$ARGOCD_ADMIN_PASSWORD" --insecure
unset ARGOCD_ADMIN_PASSWORD
```

Pin the CLI to v3.6.4 and verify it against the published checksum file before
installing:

```bash
cd /tmp/opencode
VERSION=v3.6.4
curl -fsSLO "https://github.com/argoproj/argo-cd/releases/download/${VERSION}/argocd-linux-amd64"
curl -fsSLO "https://github.com/argoproj/argo-cd/releases/download/${VERSION}/cli_checksums.txt"
sha256sum --check --ignore-missing cli_checksums.txt
install -m 0755 argocd-linux-amd64 "$HOME/.local/bin/argocd"
argocd version --client
```

On macOS, substitute the darwin binary. The CLI is convenience only; the
Application is the GitOps controller.

Resource footprint: the app requests 250m CPU and 576Mi memory (backend
100m/256Mi, frontend 50m/64Mi, PostgreSQL 100m/256Mi), leaving about 3.4 GiB
for Argo CD and system pods. Non-HA Argo CD is expected to fit in that
headroom; the v3.6.4 manifest sets no requests or limits, so it reserves nothing
up front and actual usage must be measured. No resource patches are planned. If
validation shows OOM kills or evictions, add a small Kustomize patch with the
measurement that justified it; do not patch speculatively.

## 6. Application manifest design

`argocd/applications/task-board.yaml` is applied once during bootstrap and kept
in Git:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: task-board
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/vishruthmd/cloud-native-devsecops-platform.git
    targetRevision: main
    path: helm/task-board
    helm:
      releaseName: task-board
  destination:
    server: https://kubernetes.default.svc
    namespace: task-board
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
    retry:
      limit: 5
      backoff:
        duration: 5s
        factor: 2
        maxDuration: 3m
  revisionHistoryLimit: 10
```

- **Name and release name `task-board`:** Argo CD's default tracking label is
  `app.kubernetes.io/instance`, valued by the Application name. The live Helm
  resources already use `task-board`, enabling adoption without relabeling.
  `helm.releaseName` preserves `.Release.Name`, so resource names and selectors
  stay exactly as Helm created them.
- **HTTPS and no credentials:** the public repository is cloned anonymously
  over HTTPS. No deploy key, token, or repository Secret is stored for Argo CD;
  `GITOPS_DEPLOY_KEY` belongs only to the GitHub Actions write path.
- **`main`:** every bot values commit and merged change is a sync input. The
  demo branch is a temporary live patch, never committed here.
- **Prune and self-heal:** both are required for the drift demo. Prune removes
  resources deleted from the chart; M5 removes none, so the first sync should
  prune nothing.
- **CreateNamespace, retry/backoff, history:** `CreateNamespace=true` is
  idempotent and supports the clean-install fallback; retry tolerates transient
  repo-server or API errors; `revisionHistoryLimit: 10` bounds history.
- **No cascading finalizer:** deleting the Application record must not
  cascade-delete the StatefulSet or its PVC. Cleanup stays explicit.

Bootstrap and verify:

```bash
kubectl apply --dry-run=server -f argocd/applications/task-board.yaml
kubectl apply -f argocd/applications/task-board.yaml
argocd app get task-board --refresh
argocd app resources task-board
```

## 7. Adoption vs clean install

**Decision: adopt the existing Helm release. Do not run `helm uninstall` as the
normal path.** This refines the handoff's clean-install suggestion.

Adoption is safe because the live resources already carry
`app.kubernetes.io/instance=task-board`, Argo CD's default tracking label, and
the Application is also named `task-board`. The values pin the same
`sha-29d01e4…` images the release runs, and `helm.releaseName: task-board`
makes rendered names and selectors match. Adoption avoids pod deletion, a
needless outage, and any risk to the PVC or its data. The eight rendered
resources are the ConfigMap, Secret, three Services, two Deployments, and the
StatefulSet; `data-task-board-postgresql-0` is created by
`volumeClaimTemplates` and is verified separately.

Adoption verification:

1. `argocd app get task-board` reports `Synced`/`Healthy`.
2. `argocd app resources task-board` lists the eight expected resources.
3. `argocd app diff task-board` has no spec differences; metadata-only Helm or
   Argo annotations are acceptable. Do not paste Secret data.
4. No immutable-field or StatefulSet/PVC error appears in conditions or the
   controller logs.
5. Pods remain Ready, the PVC remains Bound at 1Gi, and
   `./scripts/smoke-api.sh http://localhost:8080/api` passes full CRUD.
6. `helm history task-board -n task-board` still shows revision 4, but no
   further Helm operation is performed. Helm metadata is historical, not
   ownership.

Fallback, only on an unreconcilable diff or immutable-field error: stop and ask
the owner before any `helm uninstall`. If approved, disable automated sync
first to avoid a race, then run `helm uninstall task-board -n task-board`; a
StatefulSet-created PVC is retained. Confirm
`data-task-board-postgresql-0` is still Bound, re-enable sync, and let Argo CD
perform a clean install using that PVC. Never delete the PVC.

## 8. Sync, drift, and rollback demonstrations

Preconditions: the Application is `Synced`/`Healthy` on `main`, the CLI is
logged in, and the frontend port-forward is available. Cut `m5/gitops-demo`
from `main`, push it, then temporarily point only the live Application at it:

```bash
git fetch origin
git switch main
git pull --ff-only origin main
git switch -c m5/gitops-demo
git push -u origin m5/gitops-demo

kubectl -n argocd patch application task-board --type merge \
  -p '{"spec":{"source":{"targetRevision":"m5/gitops-demo"}}}'
argocd app get task-board --refresh
```

Do not commit this patch. The committed Application stays on `main`.

### 8.1 Git change to sync

On the demo branch, change `config.logLevel` from `info` to `debug` in
`helm/task-board/values.yaml`, then commit and push:

```bash
git diff -- helm/task-board/values.yaml
git commit -am "demo: set backend log level to debug"
git push origin m5/gitops-demo
```

The chart's `checksum/config` annotation restarts the backend. Verify the live
ConfigMap value and the backend Deployment rollout, and record the demo commit
SHA, Argo revision, and timestamps:

```bash
argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
kubectl -n task-board get configmap task-board-config -o jsonpath='{.data.LOG_LEVEL}{"\n"}'
kubectl -n task-board rollout status deployment/task-board-backend --timeout=300s
```

Revert the demo commit (`git revert --no-edit <demo-commit>`), push, refresh,
and verify `LOG_LEVEL=info` again. `backend.replicaCount: 2` is an alternative,
but it adds a second backend pod and a second migration init container; prefer
the log-level change.

### 8.2 Manual drift and self-heal

Baseline is 1 frontend replica. Watch the Application in one terminal, then
scale in another:

```bash
# terminal 1: watch status transitions
kubectl -n argocd get application task-board -w

# terminal 2: create drift and read the immediate result
kubectl -n task-board scale deployment/task-board-frontend --replicas=2
kubectl -n task-board get deployment/task-board-frontend \
  -o jsonpath='{.spec.replicas}{" desired, "}{.status.readyReplicas}{" ready\n"}'
```

Argo detects `OutOfSync` and self-heals to the Git value of 1. Record status and
replica counts before, during if captured, and after. If self-heal is faster
than the query, record the scale command, self-heal timestamp, and final count;
do not claim an observation that was not captured. Final check:

```bash
kubectl -n task-board get deployment/task-board-frontend \
  -o jsonpath='{.spec.replicas}{" desired, "}{.status.readyReplicas}{" ready\n"}'
argocd app get task-board
```

Expected: 1 desired, 1 ready, `Synced`, `Healthy`.

### 8.3 Git rollback to a previously published image

Revert bot commit `5f59a7e` on the demo branch. Both tags return to the
previously published M3 images,
`sha-3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58`, with no rebuild:

```bash
git revert --no-edit 5f59a7e
git push origin m5/gitops-demo

argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
kubectl -n task-board rollout status deployment/task-board-backend --timeout=300s
kubectl -n task-board rollout status deployment/task-board-frontend --timeout=300s
kubectl -n task-board get deploy task-board-backend task-board-frontend \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'
```

Record the revert SHA, Argo revision, image tags, and timestamps. Optionally run
the CRUD smoke test against the rolled-back images. Then revert the revert,
push, and verify the current images return:

```bash
git revert --no-edit <rollback-revert-sha>
git push origin m5/gitops-demo

argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
kubectl -n task-board rollout status deployment/task-board-backend --timeout=300s
kubectl -n task-board rollout status deployment/task-board-frontend --timeout=300s
kubectl -n task-board get deploy task-board-backend task-board-frontend \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'
```

Expected images: both end in
`sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40`. `argocd app history` and
`argocd app rollback` may be shown as optional illustration, but the required
rollback demonstration is the Git revert.

### 8.4 Restore the final state

```bash
kubectl -n argocd patch application task-board --type merge \
  -p '{"spec":{"source":{"targetRevision":"main"}}}'
argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
kubectl -n task-board get deploy task-board-backend task-board-frontend \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'

git switch m5/argocd-gitops
grep -n 'targetRevision: main' argocd/applications/task-board.yaml
```

Final validation state is `Synced`/`Healthy` on `main` with the current
`sha-29d01e4…` images. Delete `m5/gitops-demo` only after the validation record
is committed.

## 9. Image-tag update loop

Observed pre-M5 evidence (2026-12-09, not a plan result):

- Build and Publish run
  [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636)
  passed all four publish jobs, both merges, and `update-gitops`.
- Bot commit `5f59a7e` updated both tags to `sha-29d01e4…`.
- Zero workflow runs were triggered for `5f59a7e`.
- The loop uses `GITOPS_DEPLOY_KEY`; the ruleset bypass is **Deploy keys**,
  mode **Always**.

```text
merge to main (non-ignored path)
  └─ build-publish: publish x4, merge x2
       └─ update-gitops: writes only helm/task-board/values.yaml
            └─ bot commit "chore(gitops): ... [skip ci]" via deploy-key bypass
                 ├─ build-publish ignored: helm/** paths-ignore and [skip ci]
                 ├─ ci/security push runs suppressed by [skip ci]
                 └─ Argo CD fetches main → auto-sync → rollout
```

`build-publish.yaml` ignores `helm/**`, `argocd/**`, `docs/**`, and `**/*.md`.
`ci.yaml` and `security-scan.yaml` have no path filters, so `[skip ci]` is what
suppresses those runs on the bot commit; the zero-run evidence confirms both
guards work together.

Post-merge follow-up, separate from pre-merge evidence: the M5 merge touches
`.github/workflows/build-publish.yaml`, so a post-merge publish may run. If it
does, confirm that `update-gitops` creates a bot commit touching only
`helm/task-board/values.yaml`; `gh run list --commit <bot-sha>` returns no
runs; `git show --stat <bot-sha>` lists only that file; Argo's revision equals
the bot commit; and the live images equal the tags recorded in that bot commit.
If GitHub skips the publish for any reason, use the next non-ignored `main`
push or an owner-approved manual `build-publish.yaml` dispatch from `main`.
Record the run ID, bot SHA, Argo revision, sync/health, and zero-run result with
timestamps. This remains post-merge evidence, not pre-merge evidence.

## 10. Validation commands and evidence plan

All checks are planned. Run from the repository root unless noted.
`docs/m5-validation.md` will contain only observed run IDs, revisions, statuses,
image tags, and smoke results, with timestamps.

| Area | Command | Planned evidence |
|---|---|---|
| Chart | `helm lint helm/task-board`; `helm template task-board helm/task-board --namespace task-board` | Exit status; icon message only; rendered count. |
| Install render | `kubectl kustomize argocd/install > /tmp/opencode/argocd-install.yaml` | Exit status; pinned images. |
| Install dry-run | `kubectl create namespace argocd --dry-run=client -o yaml \| kubectl apply -f -`; `kubectl apply --dry-run=server -k argocd/install` | Server validation. The namespace must exist because dry-run does not persist it. |
| App dry-run | `kubectl apply --dry-run=server -f argocd/applications/task-board.yaml` | Server validation after CRDs exist. |
| Lint/scan | `make ci-lint`; `make scan-fs` | Exit status and finding counts. |
| Argo status | `argocd app get task-board`; `argocd app resources task-board`; `argocd app history task-board` | Sync/health, revision, resource list. |
| K8s status | `kubectl -n argocd get applications.argoproj.io task-board`; `kubectl -n task-board get deploy,statefulset,pods,svc,pvc` | Application and workload status. |
| Images/replicas | `kubectl -n task-board get deploy task-board-backend task-board-frontend -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.replicas}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'` | Tags and replica counts. |
| PVC | `kubectl -n task-board get pvc data-task-board-postgresql-0 -o jsonpath='{.status.phase}{" "}{.spec.resources.requests.storage}{"\n"}'` | `Bound 1Gi`. |
| Argo UI | `kubectl -n argocd port-forward svc/argocd-server 8081:443` | UI at `https://localhost:8081`; no credential captured. |
| Smoke | `kubectl -n task-board port-forward svc/task-board-frontend 8080:8080`; `./scripts/smoke-api.sh http://localhost:8080/api` | Full CRUD after adoption and final restore. |
| Drift/rollback | Commands in sections 8.2–8.4 | Replica/status transition, old/new tags, final `main`. |

Evidence rules: use UTC timestamps; do not prefill `docs/m5-validation.md`;
redact the admin password, kubeconfig, deploy keys, tokens, and Secret contents;
separate pre-merge local evidence from post-merge GitHub evidence.

## 11. Risks, mitigations, and owner actions

| Risk | Mitigation |
|---|---|
| Minikube memory pressure on 4 GiB. | Keep M6 out; measure Argo usage and check events for OOM/evictions; patch resources only with evidence. |
| Argo CD/Kubernetes version drift. | Pin v3.6.4 and its tested Kubernetes v1.37 support; do not use `stable`; re-pin with owner visibility if the matrix changes. |
| Adoption conflict or immutable-field error. | Match rendered specs, review `argocd app diff`, stop on an unreconcilable diff; use the PVC-preserving fallback only with approval. |
| Protected `main` blocks a direct Git demo. | Use `m5/gitops-demo`; patch only the live `targetRevision`; restore and verify `main`. |
| Auto-sync fights a live debug edit. | Self-heal is intentional for the drift demo; make configuration changes through Git, not live edits. |
| Public repo network/rate limits. | Argo retries and caches; a read-only repository credential is an owner decision only if anonymous access fails. |
| Admin secret exposure. | Variable only, no echo, unset after login, no screenshots or logs with the value. |
| Paid resource or branch-protection change. | Minikube/GHCR/port-forward only; no ingress, TLS, load balancer, or ruleset change. If a change seems necessary, stop. |
| Helm and Argo both appear to own the release. | Freeze Helm writes after adoption; keep history; no `helm upgrade`, `rollback`, or `uninstall` without approval. |
| M5 merge cannot verify the publish loop. | Use the next non-ignored push or an approved manual dispatch; keep it post-merge evidence. |

Owner actions: complete. The M5 PR was merged in GitHub by the owner; after
merge, the first publish bot commit auto-synced without a rebuild. Approve only
if a destructive clean reinstall becomes necessary; no credential or admin
action is expected because the repo is public; do not change the eight checks or
the deploy-key bypass.

## 12. Definition of done

- [x] `argocd/install` references v3.6.4 and installs with server-side apply.
- [x] `argocd/applications/task-board.yaml` has the required source,
      destination, automated sync, `CreateNamespace=true`, retry, and history.
- [x] Argo CD v3.6.4 is non-HA in `argocd`; the CLI is checksum-pinned; access
      is port-forward only.
- [x] Adoption succeeds with eight tracked resources, PVC Bound at 1Gi, no
      immutable error, and a passing CRUD smoke test.
- [x] All five FR-07 checks are observed, ending `Synced`/`Healthy` on `main`
      with `sha-29d01e4…`.
- [x] The image-tag loop is documented with existing evidence and a clearly
      separated post-merge check, now verified in
      [m5-validation.md](m5-validation.md).
- [x] `docs/argocd-gitops.md`, `docs/m5-validation.md`, `docs/ci-cd.md`,
      `docs/architecture.md`, `docs/implementation-plan.md`, `README.md`, and
      stale M4/dormant statements are updated.
- [x] `helm lint`, `helm template`, the server-side Argo CD install dry-run and
      the Application server dry-run, kustomize render, `make ci-lint`, and
      `make scan-fs` pass.
- [x] No secrets, paid resources, ingress/TLS, or branch-protection changes.
- [x] The branch is pushed, the owner has the PR link, and all eight required
      checks pass before merge. PR #6 merged at `2026-12-09T19:09:01Z`; all nine
      check runs on head `fe053f5` passed, including the eight required checks.
- [x] After merge, the first post-merge publish bot commit auto-syncs and
      triggers no rebuild. Bot commit `7bbcf94` triggered zero runs and Argo CD
      synced `main (7bbcf94)` at `19:10:54Z`, ending `Synced`/`Healthy` with both
      deployments on `sha-ac589686…`.

## 13. Commit sequence

| # | Commit | Files | Timing |
|---|---|---|---|
| 1 | `docs: add the M5 Argo CD execution plan` | `docs/milestone-5-plan.md`; include or fold the untracked `docs/m5-handoff.md` | First |
| 2 | `docs: mark update-gitops active and document the deploy-key flow` | `docs/ci-cd.md`, `docs/architecture.md`, `docs/implementation-plan.md`, `docs/kubernetes-deployment.md`, `docs/m4-validation.md`, `docs/milestone-4-plan.md`, and the stale comment in `.github/workflows/build-publish.yaml` | Before/alongside install; verified facts only |
| 3 | `feat(argocd): add the pinned Argo CD installation manifests` | `argocd/install/kustomization.yaml`, `argocd/install/namespace.yaml` | After install validation |
| 4 | `feat(argocd): add the task-board Application` | `argocd/applications/task-board.yaml` | After install and dry-run |
| 5 | `docs: add the Argo CD operations and rollback guide` | `docs/argocd-gitops.md` | After demos are understood |
| 6 | `docs: add the M5 validation record` | `docs/m5-validation.md` | After observed evidence only |
| 7 | `docs: update README and architecture for M5` | `README.md`, `docs/architecture.md`, `docs/kubernetes-deployment.md` as needed | After the Application works |
| 8 | `docs: finalize M5 status and evidence` | `docs/implementation-plan.md` and final corrections | After validation |
| — | PR `m5/argocd-gitops` → `main` | All above | Owner opens/merges |

Keep each commit atomic, revertible, and free of secrets. Do not create the
validation record before the runs it describes. The
`.github/workflows/build-publish.yaml` comment correction is part of the M5
documentation fix, not a separate pull request, and includes no branch-protection
or required-check change.
