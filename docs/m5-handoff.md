# M5 Handoff — Argo CD GitOps

Status: handoff from the M4 session, 2026-12-09

## Post-handoff execution note (2026-12-09)

M5 was executed on `m5/argocd-gitops`: Argo CD v3.6.4 was installed and the
existing `task-board` release was adopted, and sync, drift/self-heal, and Git
rollback were validated locally. PR #6 merged at `ac58968` on
`2026-12-09T19:09:01Z`, and the post-merge publish-to-Argo loop is verified:
bot commit `7bbcf94` triggered zero workflow runs and synced as
`main (7bbcf94)`, leaving the Application `Synced`/`Healthy`. See
[milestone-5-plan.md](milestone-5-plan.md), [argocd-gitops.md](argocd-gitops.md),
and [m5-validation.md](m5-validation.md). The rest of this file is the historical
M4-to-M5 handoff and is unchanged.

Read this file first, then inspect the current repository state before changing
anything. This file is intentionally written as a handoff, not as the final M5
plan. It is currently untracked at handoff time: commit it with the M5 plan (or
fold its useful content into `docs/milestone-5-plan.md`) so it is not left
untracked. Create `docs/milestone-5-plan.md` as the first M5 commit.

## 1. Current state

- Repository: `/home/downforce/Projects/devsecops`
- Remote: `git@github.com:vishruthmd/cloud-native-devsecops-platform.git`
- Default branch: `main`
- Current `main` HEAD: `5f59a7e82445df2336eb446d504fb6f334778493`
  (`chore(gitops): update image tags for 29d01e4… [skip ci]`)
- M1–M4 are complete and validated.
- M5 is the next milestone: install Argo CD in Minikube, add an Application
  pointing at `helm/task-board`, demonstrate sync/drift/rollback, and document
  the image-tag update flow.
- Branch protection is active on `main` with eight required checks:
  `backend`, `backend-postgres`, `frontend`, `docker-build-scan (backend)`,
  `docker-build-scan (frontend)`, `compose-config`, `trivy-fs`, and `helm`.
- Do not push directly to `main`. Work on a branch and hand the PR to the owner.

## 2. GitOps automation is already active

The `update-gitops` job is no longer dormant. It works as follows:

- `build-publish.yaml` builds and scans the images, then `update-gitops` runs
  when `vars.GITOPS_UPDATE_ENABLED == 'true'`.
- It updates `.backend.image.tag` and `.frontend.image.tag` in
  `helm/task-board/values.yaml` to the full `sha-<main commit>`.
- It commits as `github-actions[bot]` with `[skip ci]` and pushes to `main`.
- A write deploy key is stored as the Actions secret `GITOPS_DEPLOY_KEY` and
  the ruleset bypass list contains **Deploy keys** with mode **Always**.
- The classic branch-protection rule was removed; the active rule is a ruleset.
- The bot commit does not trigger another build because of `[skip ci]` plus the
  `helm/**` paths-ignore.

Do not rotate, print, or commit the deploy key. Do not change the ruleset bypass
unless the owner explicitly asks.

### GitOps evidence already collected

- Manual Build and Publish run:
  <https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48364284636>
  — all four publish jobs, both manifest merges, and `update-gitops` passed.
- Bot commit `5f59a7e` updated the values to
  `sha-29d01e48b4a3c08a9084aa1cbbea1c314af9de40`.
- No workflow run was triggered by the bot commit, confirming loop prevention.
- The new images are multi-arch and anonymously pullable.
- The local Minikube release was upgraded to the new tags and passed the full
  CRUD smoke test.

## 3. Environment and current cluster

Host:

- Linux Mint 22.3, 15 GiB RAM, 20 CPUs, Docker Engine 29.10.0.
- Minikube v1.39.0, Kubernetes v1.37.0, kubectl v1.37.4, Helm v3.22.2.
- Minikube profile `minikube`: Docker driver, containerd 2.3.4, 2 CPUs,
  4096 MiB memory, 20 GB disk, default `standard` StorageClass.
- Minikube is currently running.
- Argo CD is **not installed yet**. `argocd/` does not exist yet.

Current app state:

- Helm release `task-board` in namespace `task-board`, revision 4.
- Chart `helm/task-board`, version `0.1.0`.
- Values point at `sha-29d01e4…` for both images.
- Pods are Ready; PostgreSQL PVC is Bound; smoke passed.
- Host access is `kubectl port-forward svc/task-board-frontend 8080:8080 -n task-board`.

Argo CD version to check/pin at M5 start:

- Latest seen on 2026-12-09: `v3.6.4`
  (<https://github.com/argoproj/argo-cd/releases/tag/v3.6.4>)
- Confirm Kubernetes v1.37 compatibility against the Argo CD support matrix
  before pinning. Do not use an unpinned `stable` manifest.

## 4. M5 scope

From the PRD:

- Install Argo CD in Minikube.
- Add `argocd/applications` with an Application pointing at `helm/task-board`.
- Connect Argo CD to the deployment configuration in Git.
- Demonstrate sync, drift detection, reconciliation, and Git rollback.
- Document the image-tag update flow and loop prevention.
- Exit criteria: a Git change results in the expected cluster state; FR-07.

Out of scope for M5:

- Prometheus/Grafana (M6).
- Ingress/TLS or paid load balancers.
- App feature changes.
- Replacing the deploy-key GitOps automation unless a defect requires it.

## 5. Required M5 plan content

Create `docs/milestone-5-plan.md` covering:

1. Goal and exit criteria mapped to PRD M5 / FR-07.
2. Scope/non-goals.
3. Current state and assumptions (copy the accurate facts above).
4. Target topology: Minikube → Argo CD → Git `helm/task-board` → `task-board`
   namespace → published images.
5. Argo CD installation method and pinned version; port-forward access; admin
   credential retrieval without leaking the password.
6. Application manifest design:
   - `argocd/applications/task-board.yaml`
   - repo URL, revision `main`, path `helm/task-board`
   - destination `task-board`
   - automated sync policy with prune/self-heal for drift demonstration
     (or a documented manual-sync alternative)
   - `CreateNamespace=true`
7. Adoption/clean-install decision:
   - The app is currently a manual Helm release in `task-board`.
   - Recommended: `helm uninstall task-board -n task-board` (keeps the PVC),
     then let the Argo CD Application own the install, or explicitly document
     adoption if Argo CD can reconcile the existing release cleanly.
   - Do not delete the PVC unless the owner agrees.
8. Drift and rollback demos:
   - manual change (for example scale the frontend or patch an image) → Argo
     OutOfSync → self-heal or manual sync.
   - Git rollback: revert the Helm values tag commit or use a previous Argo
     revision; show the app returns to a known-good image.
9. Image-tag loop:
   - `update-gitops` bot commit → Argo sync → no rebuild because `[skip ci]`
     and `helm/**` paths-ignore.
10. Validation commands and evidence plan.
11. Risks/mitigations and owner actions.
12. Definition of done.

## 6. Working rules for the new chat

These are mandatory unless the owner explicitly changes them.

1. **Pull latest `main` first** and create a new branch, for example
   `m5/argocd-gitops`. Do not work on `main`.
2. **Plan first.** Write and commit `docs/milestone-5-plan.md` before broad
   implementation. The owner wants a detailed, mapped-out plan.
3. **Use a fresh subagent for each small change.** Give each subagent:
   - the exact repository path and branch;
   - the exact file(s) it may modify;
   - a strict instruction not to switch branches, commit, stage, or push;
   - the validation command it should run, if any.
   The parent reviews the diff and makes the commit. Use parallel subagents only
   for disjoint files.
4. **Commit every small step separately** with a conventional commit message,
   so each change can be reverted independently.
5. **Do not push to `main`.** Push the M5 branch and give the owner the PR link.
   The owner opens/merges PRs because `main` is protected.
6. **Validate every step locally.** At minimum:
   - `helm lint helm/task-board`
   - `helm template task-board helm/task-board --namespace task-board`
   - `kubectl apply --dry-run=server` for Argo CD manifests
   - `make ci-lint`, workflow YAML parsing, and `make scan-fs` when workflows
     change
   - Argo CD Application health/sync status
   - full CRUD smoke through the frontend port-forward
7. **Update the docs as part of M5.** Specifically, the current docs still
   describe `update-gitops` as dormant in places. Update all of:
   - `docs/ci-cd.md` (active GitOps, deploy key, loop prevention, checks)
   - `docs/architecture.md` (Argo CD reconciliation/topology)
   - `docs/implementation-plan.md` (M5 decisions/status/validation)
   - `README.md` (status, Argo CD usage, docs links)
   - `docs/m4-validation.md` / `docs/milestone-4-plan.md` only where they
     incorrectly call the GitOps job dormant or pending
   - new `docs/argocd-gitops.md` (install, access, sync, drift, rollback,
     troubleshooting)
   - new `docs/m5-validation.md` (evidence)
   Do not make a separate PR just for the `update-gitops` doc correction; fold
   it into the M5 branch/PR.
8. **Do not fabricate validation.** Record run IDs, Argo sync status, revisions,
   image tags, and smoke results only after observing them.
9. **No secrets in Git.** Argo CD admin password and deploy key stay out of the
   repo and logs.
10. **No paid resources.** Minikube, public GHCR, Argo CD, and port-forward only.
11. **Stop and ask the owner** if:
    - Argo CD needs an account/token or a repository setting;
    - an existing release must be deleted in a way that could lose data;
    - a chart/CRD change could break the running app;
    - a required check or branch-protection setting must change.

## 7. Suggested commit sequence

1. `docs: add the M5 Argo CD execution plan`
2. `docs: mark update-gitops active and document the deploy-key flow`
3. `feat(argocd): add the Argo CD installation runbook/manifests`
4. `feat(argocd): add the task-board Application`
5. `docs: add the Argo CD operations and rollback guide`
6. `docs: add the M5 validation record`
7. `docs: update README and architecture for M5`
8. `docs: finalize M5 status and evidence`
9. PR: `m5/argocd-gitops` → `main`

The exact split can change after the plan, but keep each commit atomic and
revertible.

## 8. Immediate next actions

1. Read this handoff and verify `git status`, `git log -3`, and the files under
   `helm/task-board`.
2. Pull `origin/main`; create `m5/argocd-gitops`.
3. Spawn a subagent to write `docs/milestone-5-plan.md`.
4. Verify the Argo CD version compatibility and record the pinned version.
5. Install Argo CD, then add the Application, then do the sync/drift/rollback
   demos.
6. Update all docs and record evidence.
7. Push the branch and send the owner the PR link.

## 9. Quick reference

```bash
# repo
cd /home/downforce/Projects/devsecops
git fetch origin
git switch main
git pull --ff-only origin main
git switch -c m5/argocd-gitops

# current cluster
minikube status
kubectl get pods,pvc -n task-board
helm history task-board -n task-board

# chart
helm lint helm/task-board
helm template task-board helm/task-board --namespace task-board

# app access
kubectl port-forward svc/task-board-frontend 8080:8080 -n task-board
./scripts/smoke-api.sh http://localhost:8080/api
```

Do not run `helm uninstall` without first confirming the PVC retention and the
owner's intent; the existing PostgreSQL data lives on
`data-task-board-postgresql-0`.
