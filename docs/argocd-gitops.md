# Argo CD GitOps Operations

This guide covers the installed Argo CD v3.6.4 GitOps setup on local Minikube:
topology, bootstrap, access, ownership, sync, drift, rollback, the image-tag
loop, troubleshooting, cleanup, and security. Post-merge state: Application
`Synced`/`Healthy` at `7bbcf94...` on `main`, both deployments on
`sha-ac589686...`. PR #6 merged at `ac58968`, and the post-merge bot commit and
Argo CD sync were verified; evidence is in [m5-validation.md](m5-validation.md).

## 1. Purpose and topology

Git is the deployment source of truth. Argo CD watches `helm/task-board` on
`main`, renders it, and reconciles into `task-board`. The existing Helm release
was adopted without `helm uninstall`, so its PostgreSQL data survived.

```text
Minikube
├─ argocd namespace: Argo CD v3.6.4 (non-HA)
│    │ HTTPS, targetRevision main -> GitHub vishruthmd/cloud-native-devsecops-platform
│    │    └─ helm/task-board @ main -> desired state
│    ▼
└─ task-board namespace
   ├─ frontend/backend Deployments + Services ──▶ GHCR sha-<commit>
   ├─ PostgreSQL StatefulSet (postgres:17.8-alpine3.23)
   └─ PVC data-task-board-postgresql-0 (1Gi)
Host: 8081 -> argocd-server; 8080 -> task-board-frontend
```

Bootstrap is human: a person applies the install and Application with `kubectl`.
After adoption, Argo CD owns eight chart resources; there is no app-of-apps.

## 2. Pinned version and compatibility

The cluster runs **Argo CD v3.6.4** (released 2026-12-02), non-HA, in `argocd`;
CLI and server both report v3.6.4. Argo CD 3.6 is tested against Kubernetes
v1.37, matching this cluster. The install manifest is pinned by tag:
`https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml`.

Do not use a `stable` manifest; a moving reference makes installs
irreproducible. Non-HA is intentional for single-node Minikube. Install the CLI
from the same release and verify the published checksum first:

```bash
mkdir -p "$HOME/.local/bin"
cd /tmp/opencode
VERSION=v3.6.4
curl -fsSLO "https://github.com/argoproj/argo-cd/releases/download/${VERSION}/argocd-linux-amd64"
curl -fsSLO "https://github.com/argoproj/argo-cd/releases/download/${VERSION}/cli_checksums.txt"
sha256sum --check --ignore-missing cli_checksums.txt
install -m 0755 argocd-linux-amd64 "$HOME/.local/bin/argocd"
argocd version --client
```

On macOS, substitute the darwin binary; the CLI is convenience only.

## 3. Bootstrap install

```bash
kubectl apply --server-side --force-conflicts -k argocd/install
```

Server-side apply is required because the rendered CRDs exceed the 262144-byte
limit for the client-side last-applied annotation. `--force-conflicts` resolves
field-manager conflicts on re-apply. Do not split the CRDs as a workaround.

Wait for the controller StatefulSet and all six Deployments:

```bash
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s
for d in argocd-server argocd-repo-server argocd-redis argocd-dex-server \
  argocd-notifications-controller argocd-applicationset-controller; do
  kubectl -n argocd rollout status "deployment/$d" --timeout=300s
done
```

Verify CRDs, pinned images, and pods:

```bash
kubectl get crd applications.argoproj.io appprojects.argoproj.io applicationsets.argoproj.io
kubectl kustomize argocd/install | grep 'image:' | sort -u
kubectl -n argocd get pods
```

Argo CD images carry v3.6.4; Redis/Dex use their own pins. Successful bootstrap:
**seven** Running pods, zero restarts, and no OOM events in validation.

## 4. Access and login

Keep the port-forward in a separate terminal; 8081 avoids the frontend's 8080.

```bash
kubectl -n argocd port-forward svc/argocd-server 8081:443
```

Open <https://localhost:8081>; the self-signed certificate warning is expected.
Retrieve the initial admin password into a shell variable only. Never echo,
paste, or commit it, and do not run these commands under `set -x`.

```bash
ARGOCD_ADMIN_PASSWORD="$(kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 --decode)"
argocd login localhost:8081 --username admin --password "$ARGOCD_ADMIN_PASSWORD" --insecure
unset ARGOCD_ADMIN_PASSWORD
```

`--insecure` skips certificate verification only for the local self-signed
certificate; it is not for a remote endpoint. To isolate this login, add
`--config /tmp/opencode/argocd-config` to login and later commands. If unset,
repeat the retrieval; the password stays in the cluster.

## 5. Application bootstrap and ownership

```bash
kubectl apply -f argocd/applications/task-board.yaml
```

The Application uses `https://github.com/vishruthmd/cloud-native-devsecops-platform.git`
on `main`, path `helm/task-board`, release/destination `task-board`, automated
prune/self-heal, and `CreateNamespace=true`.

Adoption works because the Application name, `helm.releaseName`, and the live
`app.kubernetes.io/instance` label are all `task-board`. The first sync adopted
without `helm uninstall` and tracks eight resources (ConfigMap, Secret, three
Services, two Deployments, StatefulSet). PVC `data-task-board-postgresql-0`
stays Bound at 1Gi and is not tracked. Helm history is revision 4, but Helm no
longer owns the release.

After adoption, do not run `helm upgrade`, `helm rollback`, or `helm uninstall`;
they bypass Git and fight Argo CD. Ask the owner if one seems necessary.

The committed Application always says `targetRevision: main`; branch demos
patch only the live object and never commit the patch:

```bash
kubectl -n argocd patch application task-board --type merge \
  -p '{"spec":{"source":{"targetRevision":"m5/gitops-demo"}}}'
```

Restore the live revision before finishing:

```bash
kubectl -n argocd patch application task-board --type merge \
  -p '{"spec":{"source":{"targetRevision":"main"}}}'
```

No `resources-finalizer.argoproj.io`: deleting the record does not cascade.

## 6. Status and sync commands

```bash
argocd app get task-board
argocd app get task-board --refresh
argocd app resources task-board
argocd app diff task-board
argocd app history task-board
kubectl -n argocd get applications.argoproj.io
```

Expected: `Synced` to the current `main` revision (during M5 validation this
was `5f59a7e...`; after the M5 merge it is `7bbcf94...`), `Healthy`.
`argocd app resources`
lists eight chart resources; the PVC is checked separately, and history is
bounded at 10 revisions. Diff output should be empty or metadata-only. `--refresh` compares
immediately; otherwise the controller reconciles every three minutes. Automated
sync applies committed changes, prunes removed resources, and reverts drift.

Manual sync is a recovery action:

```bash
argocd app sync task-board
argocd app wait task-board --sync --health --timeout 300
```

Use it when automation is paused, after repo repair, or to recover a failure.
Prefer Git; manual sync does not change desired revision.

## 7. Drift detection and reconciliation

Self-heal is fast, so a live scale is usually corrected before a human can read
the intermediate status. Capture a clean `OutOfSync` by temporarily disabling
self-heal. This is a controlled demo, not a configuration change.

```bash
kubectl -n argocd patch application task-board --type merge \
  -p '{"spec":{"syncPolicy":{"automated":{"selfHeal":false}}}}'
kubectl -n argocd get application task-board \
  -o jsonpath='{.spec.syncPolicy.automated.selfHeal}{"\n"}'

kubectl -n task-board scale deployment/task-board-frontend --replicas=2
argocd app get task-board --refresh
```

Expected: `OutOfSync`, frontend at 2 desired replicas; `argocd app diff` shows
the difference. Restore the policy immediately:

```bash
kubectl -n argocd patch application task-board --type merge \
  -p '{"spec":{"syncPolicy":{"automated":{"selfHeal":true}}}}'
kubectl -n argocd get application task-board \
  -o jsonpath='{.spec.syncPolicy.automated.selfHeal}{"\n"}'

argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
kubectl -n task-board get deployment task-board-frontend \
  -o jsonpath='{.spec.replicas}{" desired, "}{.status.readyReplicas}{" ready\n"}'
```

Expected: policy `true`, then `1 desired, 1 ready`, `Synced`, `Healthy`. Change
Git, not live state; if interrupted, restore self-heal first.

## 8. Git rollback

The supported rollback is Git revert plus Argo sync. This assumes the live
Application tracks the demo branch (section 5); the manifest says `main`.

```bash
git switch m5/gitops-demo
git pull --ff-only origin m5/gitops-demo
git revert --no-edit 5f59a7e82445df2336eb446d504fb6f334778493
git push origin m5/gitops-demo
```

Refresh, wait, and verify the previous published tags returned:

```bash
argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
kubectl -n task-board rollout status deployment/task-board-backend --timeout=300s
kubectl -n task-board rollout status deployment/task-board-frontend --timeout=300s
kubectl -n task-board get deploy task-board-backend task-board-frontend -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'
```

Expected: the pre-bot tag (plan: `sha-3b6ba4b...`), not `sha-29d01e4...`;
confirm the output. Smoke-test in another terminal:

```bash
kubectl -n task-board port-forward svc/task-board-frontend 8080:8080
./scripts/smoke-api.sh http://localhost:8080/api
```

Then revert the revert, wait, and verify the current tags return:

```bash
ROLLBACK_SHA="$(git rev-parse HEAD)"
git revert --no-edit "$ROLLBACK_SHA"
git push origin m5/gitops-demo
argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
kubectl -n task-board get deploy task-board-backend task-board-frontend -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'
```

Both tags should return to `sha-29d01e4...`. Restore `main` as in section 5.
`argocd app history`/`rollback` are optional; use Git revert. Delete the demo
branch only after the validation record is committed.

## 9. Image-tag update loop

The loop is active through `GITOPS_DEPLOY_KEY`:

```text
merge to main -> build-publish publishes sha-<merge SHA> and manifests
  -> update-gitops rewrites both tags in helm/task-board/values.yaml only
  -> bot commit "chore(gitops): ... [skip ci]" via deploy-key bypass
  -> no new build: [skip ci] and helm/** paths-ignore both apply
  -> Argo CD fetches main, auto-syncs, and rolls out
```

Observed: run `48364284636` passed all four publish jobs, both merge jobs, and
`update-gitops`; bot commit `5f59a7e` changed only
`helm/task-board/values.yaml`, set both tags to `sha-29d01e4...`, and triggered
zero workflow runs.

After the M5 merge, run `48382409383` produced bot commit `7bbcf94`, which
changed only `helm/task-board/values.yaml`, set both tags to
`sha-ac589686...`, and triggered zero workflow runs; Argo CD synced it as
history ID 4.

`build-publish.yaml` ignores pushes that only touch `helm/**` (also `argocd/**`,
`docs/**`, `**/*.md`), and `[skip ci]` suppresses CI and security workflows with
no path filters. A deploy-key push is an external SSH push that can trigger
workflows, so both guards matter.

Post-merge verification:

```bash
git show --stat 5f59a7e82445df2336eb446d504fb6f334778493
gh run list --commit 5f59a7e82445df2336eb446d504fb6f334778493
argocd app get task-board --refresh
argocd app wait task-board --sync --health --timeout 300
kubectl -n task-board get deploy task-board-backend task-board-frontend \
  -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.template.spec.containers[0].image}{"\n"}{end}'
```

Expected: the bot commit touches only values, `gh run list --commit` returns no
runs, Argo reports the bot commit, and live tags equal its tags. Do not add a
rebuild trigger; skipping is the design.

## 10. Troubleshooting

| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| `OutOfSync` persists | Self-heal or automated sync is off, or the diff is legitimate | `argocd app get task-board --refresh`; `argocd app diff task-board` | Restore `selfHeal=true`; change Git; use `argocd app sync` only to recover |
| Application is `Unknown` or cannot fetch the repo | Anonymous HTTPS clone failure, DNS/network issue, rate limit, or changed path | `argocd app get task-board`; `kubectl -n argocd logs deployment/argocd-repo-server --tail=100` | Retry refresh; verify GitHub connectivity; add a read-only credential only with owner approval |
| CRD apply fails: annotation too long | Client-side apply stores the large CRD in the last-applied annotation | Error contains `metadata.annotations: Too long` | Re-run `kubectl apply --server-side --force-conflicts -k argocd/install` |
| `port-forward` fails: address already in use | Host port 8081 or 8080 is occupied | `ss -ltnp 'sport = :8081'; ss -ltnp 'sport = :8080'` | Stop the conflicting process or use another host port and update the login URL |
| `argocd-initial-admin-secret` missing | Initial secret was deleted after a password change, or install is incomplete | `kubectl -n argocd get secret argocd-initial-admin-secret`; `kubectl -n argocd get pods` | Use the current password; if unknown, ask the owner to reset it |
| Adoption fails on an immutable field or StatefulSet | Rendered StatefulSet differs in immutable fields from the live object | `argocd app get task-board`; `argocd app diff task-board` | Stop and ask the owner. Do not delete the PVC or run `helm uninstall` without approval |
| Minikube memory pressure, OOM, or eviction | The 4 GiB node is shared by Argo CD, the app, and system pods | `kubectl get events -A --sort-by=.lastTimestamp`; `kubectl top pods -n argocd` if available | Stop non-M5 workloads; patch resources only after measuring. Baseline: zero Argo restarts, no OOM events |
| Bot commit did not trigger a build | Expected: `[skip ci]` and `helm/**` paths-ignore both suppress it | `gh run list --commit <bot-sha>` | No action. Confirm Argo synced the bot commit instead |

Do not decode or print the admin secret while diagnosing; confirm existence
only. If login fails, verify the username and port-forward before retrying.

## 11. Cleanup

The manifest has no `resources-finalizer.argoproj.io`, so deleting the record
does not cascade. Remove only the record:

```bash
kubectl delete -f argocd/applications/task-board.yaml
# or, with a logged-in CLI:
argocd app delete task-board --cascade=false
kubectl -n argocd get applications.argoproj.io
kubectl -n task-board get deploy,statefulset,svc,pvc
```

Argo CD and the application are separate. Deleting the `task-board` namespace
also deletes the PVC and its data:

```bash
kubectl delete namespace argocd        # Argo CD only
kubectl delete namespace task-board    # app and PVC data
```

To keep data, delete individual workloads and leave `data-task-board-postgresql-0` in place.
Never delete a PVC for Argo CD cleanup unless data loss is intended.

## 12. Security and constraints

- Public repository, anonymous HTTPS clone; no Argo CD credential. The
  `GITOPS_DEPLOY_KEY` is only for the Actions `update-gitops` write path.
- The admin password stays in a variable, is never echoed or committed, and
  `--insecure` is limited to the local self-signed certificate.
- Port-forward only: no ingress, TLS certificate, load balancer, or paid
  resource. `kubectl port-forward` binds to localhost by default.
- Branch protection and the eight required checks are unchanged; the owner
  opens and merges pull requests, and the deploy-key bypass is not broadened.
- No cascading finalizer; namespace/PVC cleanup is explicit. No secrets in
  documentation, diffs, logs, or PR comments.

## 13. References

- [Milestone 5 execution plan](milestone-5-plan.md)
- [M5 validation record](m5-validation.md)
- [Argo CD install manifests and bootstrap notes](../argocd/README.md)
- [Argo CD v3.6.4 release](https://github.com/argoproj/argo-cd/releases/tag/v3.6.4)
- [Argo CD installation and compatibility matrix](https://argo-cd.readthedocs.io/en/stable/operator-manual/installation/)
- [Pinned upstream install manifest](https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml)
