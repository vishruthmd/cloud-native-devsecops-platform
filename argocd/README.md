# Argo CD (GitOps)

This directory contains the reproducible Argo CD installation for the local
Minikube cluster:

- `install/` — pinned Argo CD install, applied with Kustomize.
- `applications/task-board.yaml` — the bootstrap Application for the Task
  Board. It targets `main` and is applied once by a human.

Operational procedures — access, sync, drift, rollback, and troubleshooting —
are documented in [`docs/argocd-gitops.md`](../docs/argocd-gitops.md).

## Pinned version

Argo CD **v3.6.4** (released 2026-12-02), non-HA, installed in the `argocd`
namespace. The upstream manifest is referenced by tag, not `stable`:

```text
https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
```

Argo CD 3.6 is listed as tested on Kubernetes v1.37 in the official support
matrix, which matches this Minikube cluster (Kubernetes v1.37.0). Review the
matrix again before changing the pin.

## Bootstrap

From the repository root:

```bash
kubectl apply --server-side --force-conflicts -k argocd/install
```

Server-side apply is required because the upstream manifest is large and
otherwise exceeds the client-side annotation limit. Do not install with an
unpinned `stable` manifest.

## Admin login

Keep the port-forward running in a separate terminal:

```bash
kubectl port-forward svc/argocd-server -n argocd 8081:443
```

Read the initial password into a shell variable only. Never echo it, paste it
into a ticket, or commit it:

```bash
ARGOCD_ADMIN_PASSWORD="$(kubectl get secret argocd-initial-admin-secret -n argocd -o jsonpath='{.data.password}' | base64 -d)"
argocd login localhost:8081 --username admin --password "$ARGOCD_ADMIN_PASSWORD" --insecure
unset ARGOCD_ADMIN_PASSWORD
```

`--insecure` skips certificate verification for the local self-signed
certificate; it does not send the password over plaintext to a remote host.

## Bootstrap the Application

Apply the Application manifest once, after Argo CD is healthy:

```bash
kubectl apply -f argocd/applications/task-board.yaml
```

Applying the whole directory (`kubectl apply -f argocd/applications/`) is also
valid. The Application tracks `main`, uses release name `task-board`, and adopts
the existing Helm resources in the `task-board` namespace.

It deliberately has no cascading finalizer, so deleting the Application record
does not delete the workloads or the PVC. After adoption, do not run
`helm upgrade`, `helm rollback`, or `helm uninstall` without owner approval;
Argo CD owns reconciliation from then on.

## Cleanup

Deleting the `argocd` namespace removes Argo CD and its Application objects, but
not the workloads it manages:

```bash
kubectl delete namespace argocd
```

The `task-board` namespace and its PostgreSQL PVC are independent and remain.
Do not delete application PVCs as part of Argo CD cleanup unless data loss is
intended.
