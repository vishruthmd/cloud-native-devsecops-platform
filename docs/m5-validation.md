# M5 Validation Record — Argo CD GitOps

Status: **complete locally — PR pending** (2026-12-09/10 UTC)

Branch: `m5/argocd-gitops`

This record captures the observed pre-merge evidence for Milestone 5: the pinned
Argo CD v3.6.4 installation, adoption of the running `task-board` release, the
sync, drift, and rollback demonstrations, the image-tag loop, and local checks.
Post-merge evidence is explicitly separated and pending.

Related: [M5 execution plan](milestone-5-plan.md),
[Argo CD operations guide](argocd-gitops.md),
[M4 validation record](m4-validation.md), and [CI/CD pipeline](ci-cd.md).

## 1. Status, scope, and evidence boundary

| Phase | Scope | Status |
|---|---|---|
| Pre-merge local (this record) | Install, access, adoption, all three demos, image-loop review, local checks | Complete |
| Post-merge | PR checks, merge, fresh publish and bot commit, Argo CD auto-sync of it | Pending |

Scope is Minikube only: non-HA Argo CD in `argocd`, one `task-board` Application
tracking `helm/task-board` on `main`, and one temporary demo branch. No
application code, chart behavior, ingress, TLS, paid resource, or branch
protection was changed. The final pre-merge state is `Synced`/`Healthy` on
`main` at `5f59a7e82445df2336eb446d504fb6f334778493` with both deployments on
`sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40`; no post-merge evidence is
claimed.

## 2. Environment

| Item | Value |
|---|---|
| Date | 2026-12-09/10 UTC (local IST is UTC+05:30) |
| Host cluster | Minikube v1.39.0, single node |
| Kubernetes | v1.37.0 |
| kubectl | v1.37.4 |
| Helm | v3.22.2 |
| Driver | Docker, 2 CPUs, 4096 MiB memory |
| Default StorageClass | `standard` |
| Argo CD / app namespaces | `argocd` / `task-board` |
| Helm release | `task-board`, revision 4, chart `task-board-0.1.0` |
| Deployed images | Backend and frontend both `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40` |
| Repository | Public, `https://github.com/vishruthmd/cloud-native-devsecops-platform.git` |
| `main` HEAD | `5f59a7e82445df2336eb446d504fb6f334778493` (bot values commit, 2026-12-09T17:41:05Z) |
| Implementation branch | `m5/argocd-gitops` |
| Demo branch | Temporary `m5/gitops-demo`, cut from `main` |
| Required checks | Eight, unchanged: `backend`, `backend-postgres`, `frontend`, `docker-build-scan (backend)`, `docker-build-scan (frontend)`, `compose-config`, `trivy-fs`, `helm` |

## 3. Versions and artifacts

| Artifact | Value | Verification |
|---|---|---|
| Argo CD | `v3.6.4` ([release](https://github.com/argoproj/argo-cd/releases/tag/v3.6.4)) | Release pinned; no `stable` manifest |
| Kubernetes compatibility | Argo CD 3.6 is listed as tested on Kubernetes v1.37 ([matrix](https://argo-cd.readthedocs.io/en/stable/operator-manual/installation/)) | Official installation support matrix |
| Install manifest | `https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml` | Downloaded before install |
| Install manifest SHA-256 | `e26d1a14dac27b38af2929a6936954da00f00d4b9721acae37d2fd1c59b2f88d` | `sha256sum` |
| CLI asset | `argocd-linux-amd64` | v3.6.4 release asset |
| CLI SHA-256 | `918edd91b3e2d5444fc0c682336707cf3fd9eca73bb80a95b890a46494ebef7c` | `sha256sum` before install |
| CLI version | `v3.6.4+79451a9` | `argocd version --client` |
| CLI build | BuildDate `2026-12-02T02:26:25Z`, GitCommit `79451a971995f2e3d61cb6dd222755f78c172afd` | Same output |
| Server version | `v3.6.4` | `argocd version` after login |
| Rendered images | `quay.io/argoproj/argocd:v3.6.4`, `ghcr.io/dexidp/dex:v2.46.0`, `public.ecr.aws/docker/library/redis:8.10.1-alpine` | `kubectl kustomize argocd/install` unique images |

## 4. Installation and access evidence

`argocd/install/kustomization.yaml` references the pinned manifest and the
`argocd` namespace; the render produced exactly the three images above. A plain
server dry-run failed before anything was applied:

```bash
kubectl apply --dry-run=server -k argocd/install
# CustomResourceDefinition "applicationsets.argoproj.io" is invalid:
# metadata.annotations: Too long
```

This is the client-side last-applied annotation size limit on the large CRDs.
Re-running with server-side apply exited 0, with all objects reporting
`serverside-applied (server dry run)`:

```bash
kubectl apply --server-side --force-conflicts --dry-run=server -k argocd/install
```

The actual apply (`kubectl apply --server-side --force-conflicts -k argocd/install`)
exited 0, reporting 61 serverside-applied objects. All seven Argo CD pods reached
`Running` with zero restarts, and no `OOMKilling` events were observed:
`argocd-application-controller-0`, `argocd-applicationset-controller`,
`argocd-dex-server`, `argocd-notifications-controller`, `argocd-redis`,
`argocd-repo-server`, and `argocd-server`.

The CRDs `applications.argoproj.io`, `appprojects.argoproj.io`, and
`applicationsets.argoproj.io` were all created at `2026-12-09T18:30:18Z`.

Access was port-forward only; `kubectl -n argocd port-forward
svc/argocd-server 8081:443` exposed `https://127.0.0.1:8081`, which returned
HTTPS 200. No ingress or TLS termination was created.

The admin password was read into a shell variable and passed to the CLI; it was
never printed. Login succeeded and the CLI reported server `v3.6.4`:

```bash
ARGOCD_ADMIN_PASSWORD="$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 --decode)"
argocd login 127.0.0.1:8081 --username admin \
  --password "$ARGOCD_ADMIN_PASSWORD" --insecure
# 'admin:login' logged in successfully; `argocd version` reported server v3.6.4
```

The value is not in Git, this record, the captured output, or any command shown
here.

## 5. Adoption evidence

The existing release was adopted rather than reinstalled. The Application
manifest is `argocd/applications/task-board.yaml`; its server dry-run returned
`unchanged`, and `kubectl apply -f` applied it at `2026-12-09T18:31Z`.

`argocd app get task-board` at `2026-12-09T18:31:47Z` showed `Synced to main
(5f59a7e)` and `Healthy`, with 8 tracked resources and no orphans.
`argocd app diff task-board` exited 0 with no output. `argocd app resources
task-board` listed exactly these eight, each `ORPHANED No`:

| Kind | Count | Orphaned |
|---|---|---|
| ConfigMap | 1 | No |
| Secret | 1 | No |
| Service | 3 | No |
| Deployment | 2 | No |
| StatefulSet | 1 | No |
| **Total** | **8** | **No** |

Continuity checks confirmed that adoption did not recreate workloads:

- Backend and frontend pods kept pre-adoption ages (~48 minutes); the PostgreSQL
  pod kept its age (~145 minutes).
- PVC `data-task-board-postgresql-0` stayed `Bound` at 1Gi; `helm history` still
  showed revision 4, `deployed`, and no Helm write occurred.

CRUD smoke through `kubectl -n task-board port-forward svc/task-board-frontend
18080:8080` passed after adoption: task
`95cab466-b491-4857-b11b-b3a53d26319e` was created and deleted.

## 6. FR-07 acceptance mapping

| FR-07 acceptance point | Observed evidence | Result |
|---|---|---|
| Argo CD reports the application and its resources. | At `18:31:47Z`, `argocd app get` showed `Synced to main (5f59a7e)`/`Healthy`; `argocd app resources` listed the eight chart resources, all `ORPHANED No`; `argocd app diff` was empty, exit 0. | Pass |
| A committed deployment change is detected. | Demo commit `d993379` was detected at `18:36:21Z` as `OutOfSync from m5/gitops-demo (d993379)` via `--refresh`. Automatic polling did not update the revision during the preceding three-minute observation. | Pass, with section 7 caveat |
| The cluster synchronizes with Git. | Automated sync completed `Synced to m5/gitops-demo (d993379)`, `Healthy`; live ConfigMap `LOG_LEVEL=debug`; backend rolled out to `task-board-backend-74647fddf9-sb5bw`. After revert, sync completed `18:36:45Z`, `LOG_LEVEL=info`, rollout complete. | Pass |
| Manual drift is detected and can be reconciled. | Scale to 2 was detected as `OutOfSync`/`Progressing`, frontend Deployment `OutOfSync`, `2 desired, 1 ready`; restored self-heal returned `1 desired`, `Synced` with rollout complete by `18:38:14Z`. The first attempt self-healed too fast to capture `OutOfSync`; method is in section 8. | Pass |
| Rollback is demonstrated using a Git revert or a previously published image tag. | `git revert 5f59a7e` created `292d41a`; Argo synced at `18:38:32Z` and both deployments ran M3 tags `sha-3b6ba4…`. Reverting that revert created `cc56b7e`, restoring `sha-29d01e4…`; the Application was returned to `main`. | Pass |

## 7. Git sync demonstration

A temporary branch was used because `main` is protected. Only the live
Application's `targetRevision` was patched; the committed manifest stayed on `main`:

```bash
git switch -c m5/gitops-demo
git push -u origin m5/gitops-demo
kubectl -n argocd patch application task-board --type merge \
  -p '{"spec":{"source":{"targetRevision":"m5/gitops-demo"}}}'
```

Demo commit `d993379a385972676a63920ef4462b44d44e1b8a`
(<https://github.com/vishruthmd/cloud-native-devsecops-platform/commit/d993379a385972676a63920ef4462b44d44e1b8a>)
was created at `18:32:48Z` as `demo: set backend log level to debug`, changing
only `helm/task-board/values.yaml` and setting `logLevel` from `info` to `debug`.

| UTC | Observation |
|---|---|
| `18:32:48` | Demo commit `d993379` pushed to `m5/gitops-demo` |
| `18:33:05`–`18:36:05` | Automatic polls did not change the revision; the Application stayed `Synced` to `5f59a7e` |
| `18:36:21` | `--refresh` detected `OutOfSync from m5/gitops-demo (d993379)`; automated sync completed `Synced`/`Healthy` |
| `18:36:21` | Live ConfigMap `LOG_LEVEL=debug`; backend pod `task-board-backend-74647fddf9-sb5bw` created |
| `18:36:39`–`18:36:45` | Revert commit `c48f53c6ed857dc2c0bd6fa9d88b0c497883392d`; sync completed to `c48f53c`, `Synced`/`Healthy`, `LOG_LEVEL=info`, rollout complete |

The automatic poll did not detect the change within the three-minute observation
window; detection used an explicit refresh, and no poll-driven update was
observed between `18:33:05Z` and `18:36:05Z`. This does not claim that automatic
polling is broken. `LOG_LEVEL` was `debug` after sync and `info` after revert;
the backend rollout completed both times.

## 8. Drift and self-heal demonstration

The baseline was one frontend replica with the Application `Synced`. The first
attempt, `kubectl -n task-board scale deployment/task-board-frontend
--replicas=2`, produced `2 desired, 1 ready` at `18:37:06Z`; by `18:37:07Z` it was
already `1 desired, 1 ready`, the controller logged `Update successful`, and the
Application was back to `Synced`. Self-heal beat the status poll, so no
`OutOfSync` state was captured and no detection is claimed for that pass.

To capture detection cleanly, self-heal was temporarily disabled on the live
Application only; the change was never committed:

```bash
kubectl -n argocd patch application task-board --type merge \
  -p '{"spec":{"syncPolicy":{"automated":{"selfHeal":false}}}}'
```

The Application was `Synced` after the patch. Scaling the frontend to 2 and
running `argocd app get task-board --refresh` then showed `OutOfSync` with health
`Progressing`, the frontend Deployment `OutOfSync`, and `2 desired, 1 ready`.
Self-heal was restored with the same patch using `"selfHeal":true`; by
`18:38:14Z` the frontend was `1 desired`, the Application `Synced`, and the
rollout complete, ending `Synced`/`Healthy`.

The final live policy was `{"prune":true,"selfHeal":true}` and the committed
manifest retains both `true`; the temporary patch was a validation aid only.

## 9. Git rollback demonstration

### 9.1 Revert to previously published images

On `m5/gitops-demo`, reverting the bot values commit returned both tags to the
M3 images with no rebuild:

```bash
git revert --no-edit 5f59a7e
git push origin m5/gitops-demo
argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
```

| Field | Observed |
|---|---|
| Revert commit | `292d41ad98a46fe79ea95d841b4d1583feedad6e` at `18:38:21Z` |
| Image tags | Both `sha-3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58` |
| Argo history | ID 2 at `00:08:32` IST (`18:38:32Z`) |
| State | `Synced`/`Healthy` to `292d41a`; both deployments rolled out on M3 tags |
| CRUD smoke | Passed; task `967f4855-c987-407c-98c5-b0bc53022555` created and deleted |

### 9.2 Revert the revert

`git revert --no-edit 292d41a`, followed by push, refresh, and wait, produced:

| Field | Observed |
|---|---|
| Revert commit | `cc56b7edfbf7d1c4fc5c0545f06f4c8e018e7e9f` at `18:39:01Z` |
| Image tags | Both `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40` |
| Argo history | ID 3 at `00:09:13` IST (`18:39:13Z`) |
| State | `Synced`/`Healthy` to `cc56b7e`; both deployments rolled out on current tags |

### 9.3 Restore `main` and final state

The live `targetRevision` was restored with `kubectl -n argocd patch application
task-board --type merge -p '{"spec":{"source":{"targetRevision":"main"}}}'`,
followed by `argocd app get task-board --refresh`. At `18:41:27Z` the Application
was `Synced`/`Healthy` at `5f59a7e82445df2336eb446d504fb6f334778493`, with
`selfHeal` and `prune` both true. Backend and frontend were `1/1` on
`sha-29d01e48…`; PVC `data-task-board-postgresql-0` was `Bound` at 1Gi. The final
CRUD smoke passed: task `5576df98-ccce-43d0-bd23-c68c74e0a807` created and
deleted.

`argocd app history task-board` listed four entries:

| ID | Revision | Time (IST) | Time (UTC) |
|---|---|---|---|
| 0 | `d993379` | `00:06:21` | `18:36:21Z` |
| 1 | `c48f53c` | `00:06:45` | `18:36:45Z` |
| 2 | `292d41a` | `00:08:32` | `18:38:32Z` |
| 3 | `cc56b7e` | `00:09:13` | `18:39:13Z` |

The final restore to `main` at `5f59a7e` did not create an additional history
entry; no new sync operation with a new revision is claimed for it.

## 10. Image-tag update loop

The existing loop evidence was reviewed, not regenerated, during M5:

| Evidence | Observed |
|---|---|
| Build and Publish run | [48364284636](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636) |
| Jobs | Preflight, Publish backend (arm64/amd64), Publish frontend (arm64/amd64), Merge frontend/backend manifest, Update GitOps values; all success |
| Bot commit | [`5f59a7e`](https://github.com/vishruthmd/cloud-native-devsecops-platform/commit/5f59a7e82445df2336eb446d504fb6f334778493), `2026-12-09T17:41:05Z` |
| Diff | Only `helm/task-board/values.yaml`; both tags set to `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40` |
| Workflow runs for head SHA | Zero (`total_count=0` via the GitHub API) |
| Argo CD | Adopted and synced `main` at that bot commit |

The bot commit changed only the values file, and the GitHub API query for that
head SHA returned `0`.

The loop is observed through the existing bot commit: publish updated only the
values file, the bot commit triggered no workflows, and Argo CD adopted that
revision. No new `main` push was performed during M5, so a fresh post-merge bot
commit and its auto-sync have not been observed. The post-merge checks are
therefore pending: PR merge, publish run, a fresh bot commit touching only
`helm/task-board/values.yaml`, zero runs for its head SHA, and Argo sync with
live tags matching it. The expected loop remains: merge to `main` → publish →
`update-gitops` bot commit → no rebuild → Argo sync → rollout.

## 11. Local validation checks

| Check | Command | Result |
|---|---|---|
| Chart lint | `helm lint helm/task-board` | Exit 0; 1 chart linted, 0 failed; only `icon is recommended` |
| Chart render | `helm template task-board helm/task-board --namespace task-board` | Exit 0; 8 `kind:` resources |
| Application dry-run | `kubectl apply --dry-run=server -f argocd/applications/task-board.yaml` | Exit 0; `unchanged` |
| Workflow lint | `make ci-lint` | Exit 0; actionlint 1.7.12 |
| Filesystem scan | `make scan-fs` | Exit 0; Trivy 0.77.0, vuln/secret/misconfig, HIGH/CRITICAL, ignore-unfixed; 0 vulnerabilities, 0 secrets, 0 misconfigurations across 12 config files, including `argocd/` manifests, Helm templates, and Dockerfiles |
| Install render | `kubectl kustomize argocd/install` | Exit 0; the three pinned images in section 3 |
| Whitespace | `git diff --check` | Exit 0 |

## 12. Constraints and security

| Constraint | Evidence |
|---|---|
| No secrets in Git, logs, or output | Admin password held only in a shell variable and never printed; no Secret data pasted into this record; `make scan-fs` found 0 secrets. |
| No Argo CD repository credential | Public repository cloned anonymously over HTTPS; no Argo repository Secret created. `GITOPS_DEPLOY_KEY` remains an Actions-only write deploy key and was not used by Argo CD. |
| No paid resource | Local Minikube, public GHCR images, and port-forward only; no ingress, TLS certificate, load balancer, or cloud service. |
| No branch-protection or required-check change | The eight required checks are unchanged; all demo commits went to `m5/gitops-demo`; no direct push to `main` occurred. |
| No Helm ownership change | Only `helm history` was read after adoption; no `helm upgrade`, `rollback`, or `uninstall`. |
| No Argo CD self-management | Installed and owned by `kubectl`; no app-of-apps, ApplicationSet, SSO, or HA configuration. |
| No secret material in this record | No password, token, kubeconfig, Secret value, or deploy-key material in commands, outputs, tables, or links. |

## 13. Known limitations and caveats

- **Pre-merge branch demo.** The demos ran on `m5/gitops-demo` because `main` is protected; only the live `targetRevision` was patched, the committed manifest always said `main`, and the live value was restored.
- **Automatic poll window.** Polling did not update the displayed revision during the three-minute observation; detection used `--refresh` at `18:36:21Z`, and no poll interval or failure beyond that window is claimed.
- **Fast self-heal.** The first drift attempt reconciled before `OutOfSync` could be read; self-heal was temporarily disabled on the live Application solely to capture detection, then restored. The committed policy was never changed.
- **Post-merge loop pending.** No publish run, fresh bot commit, zero-run result, or Argo sync after the M5 merge has been observed; section 10 marks it pending rather than inferring it from the pre-M5 run.
- **Port-forward only.** The UI and API were reached through port-forward on host port 8081 with a self-signed certificate; no ingress or TLS was configured.
- **Non-HA.** One application controller, repo server, server, Redis, and Dex are intentional for single-node Minikube; no HA, SSO, or production hardening.
- **PVC is not tracked.** `data-task-board-postgresql-0` is created by the StatefulSet's `volumeClaimTemplates` and is not one of the eight resources; it stayed `Bound` at 1Gi throughout.
- **No extra history entry for the final restore.** History contains IDs 0–3 for the demo revisions; the live patch back to `main` showed `Synced`/`Healthy` at `5f59a7e` but added no entry.
- **Demo branch cleanup.** `m5/gitops-demo` is not part of the final configuration and is to be deleted after this record is committed; no deletion is claimed here.

## 14. Follow-ups and definition of done

Completed locally:

- [x] Argo CD v3.6.4 is pinned, checksum-verified, and installed with server-side apply; all seven pods are Running with zero restarts and no OOM kills.
- [x] The existing release is adopted with eight tracked resources, an empty diff, PVC continuity, Helm revision 4, and a passing CRUD smoke test.
- [x] All five FR-07 acceptance points are observed: reporting, detection, sync, drift reconciliation, and Git rollback.
- [x] After all three demos, the Application is `Synced`/`Healthy` on `main` at `5f59a7e` with both deployments on `sha-29d01e48…`.
- [x] `helm lint`, `helm template`, the server-side Argo CD install dry-run, the Application server dry-run, the kustomize render, `make ci-lint`, `make scan-fs`, and `git diff --check` pass.
- [x] No secrets, paid resources, ingress/TLS, Helm writes after adoption, or branch-protection/required-check changes were introduced.

Pending:

- [ ] Open the `m5/argocd-gitops` → `main` PR, confirm all eight required checks pass, and merge it.
- [ ] After merge, observe the first non-ignored `main` publish, the fresh bot commit touching only `helm/task-board/values.yaml`, zero workflow runs for that commit, and Argo CD auto-sync with live images matching the bot tags; record the run ID, bot SHA, Argo revision, and timestamps.

Owner actions: open and merge the PR; keep the eight checks and the deploy-key
ruleset bypass unchanged; no Argo CD repository credential is needed while the
repository is public. After the post-merge observation, the temporary
`m5/gitops-demo` branch can be deleted.
