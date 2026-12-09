# Prometheus and Grafana Monitoring Operations

This guide covers the M6 Prometheus and Grafana stack on local Minikube:
topology, pins, bootstrap, access, scraping, dashboard provisioning, traffic,
operations checks, cleanup, and constraints. The observability releases are
bootstrapped with Helm, not Argo CD; the Task Board remains Argo-owned and
unchanged.

> **Pre-merge caveat:** the Git-tracked backend image
> `sha-ac589686fc59ccfa1cbd1dbcde8e06a8acee7a35` predates M6 and has no
> `/metrics`. The `task-board-backend` target is therefore DOWN at the end of
> validation; see [section 9](#9-pre-merge-image-caveat-and-post-merge-expectation)
> before treating that as an installation failure.

## 1. Purpose and topology

Prometheus collects application and cluster metrics; Grafana reads Prometheus
through a provisioned datasource and renders one dashboard. Access is local only,
through `kubectl port-forward`.

```text
Minikube v1.39.0 (Kubernetes v1.37.0, single node, 2 CPU, 4 GiB)
├─ argocd
│  └─ Argo CD v3.6.4 -> Application task-board (GitOps owner; unchanged)
├─ task-board
│  ├─ task-board-frontend (Nginx) :8080
│  ├─ task-board-backend (FastAPI) :8000 -> /metrics
│  └─ PostgreSQL + PVC data-task-board-postgresql-0 (1Gi)
└─ observability
   ├─ prometheus-server :80
   │  ├─ scrape task-board-backend.task-board.svc.cluster.local:8000/metrics
   │  ├─ kube-state-metrics :8080
   │  ├─ node-exporter :9100
   │  └─ kubelet/cAdvisor (container CPU and memory)
   ├─ grafana :80 + dashboard sidecar -> ConfigMap task-board-dashboard
   └─ grafana-admin Secret (local only)

Host :9090 -> svc/prometheus-server:80
Host :3000 -> svc/grafana:80
Grafana -> Prometheus (datasource UID prometheus)
```

The namespace runs four pods: `prometheus-server` (2/2, server plus
config-reloader), `prometheus-kube-state-metrics` (1/1),
`prometheus-prometheus-node-exporter` (1/1 DaemonSet), and `grafana` (2/2, with
dashboard sidecar). Alertmanager, Pushgateway, and PVCs are intentionally absent.

## 2. Pinned versions and compatibility

| Pin | Version | Observed |
|---|---|---|
| Prometheus chart `prometheus-community/prometheus` | 31.0.2 | Release `prometheus`, revision 1, deployed |
| Prometheus application | v3.16.0 | `prometheus-server` 2/2, 0 restarts |
| Grafana chart `grafana-community/grafana` (OCI) | 14.8.0 | Release `grafana`, revision 1, deployed |
| Grafana application | 13.4.0 | `grafana` 2/2, 0 restarts |
| `prometheus-fastapi-instrumentator` | 8.1.1 | Root `/metrics` on the backend |

| Container | Image |
|---|---|
| Prometheus server | `quay.io/prometheus/prometheus:v3.16.0` |
| Prometheus config reloader | `quay.io/prometheus-operator/prometheus-config-reloader:v0.95.2` |
| kube-state-metrics | `registry.k8s.io/kube-state-metrics/kube-state-metrics:v2.20.0` |
| node-exporter | `quay.io/prometheus/node-exporter:v1.13.1` |
| Grafana | `docker.io/grafana/grafana:13.4.0-distroless` |
| Grafana dashboard sidecar | `quay.io/kiwigrid/k8s-sidecar:2.14.3` |

Use the community Grafana chart, not the deprecated `grafana/grafana` chart
10.5.15, and never `latest`. Both charts allow Kubernetes v1.37 and this stack
runs on v1.37.0, but upstream CI may not exercise that minor; before changing a
pin or rebuilding, lint/template with `--kube-version 1.37.0` and verify a real
install. Prometheus uses a 1Gi `emptyDir` with 24-hour retention; Grafana is
ephemeral, so history is lost on restart.

## 3. Bootstrap and install

Run from the repository root with the Minikube context selected. The namespace
and local Grafana Secret must exist before Grafana installs. Do not run the
Secret commands under `set -x`, and never echo the password.

```bash
kubectl apply -f observability/namespace.yaml

GRAFANA_ADMIN_PASSWORD="$(openssl rand -base64 24)"
kubectl -n observability create secret generic grafana-admin \
  --from-literal=admin-user=admin \
  --from-literal=admin-password="$GRAFANA_ADMIN_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -
unset GRAFANA_ADMIN_PASSWORD
```

Install both pinned charts. Prometheus values disable Alertmanager,
Pushgateway, and persistence and add the Task Board scrape job; Grafana reads
`grafana-admin` and provisions the `prometheus` datasource.

```bash
helm repo add prometheus-community \
  https://prometheus-community.github.io/helm-charts --force-update
helm upgrade --install prometheus prometheus-community/prometheus \
  --version 31.0.2 \
  --namespace observability \
  -f observability/prometheus/values.yaml \
  --wait --timeout 10m

helm upgrade --install grafana oci://ghcr.io/grafana-community/helm-charts/grafana \
  --version 14.8.0 \
  --namespace observability \
  -f observability/grafana/values.yaml \
  --wait --timeout 10m
```

Create the labeled dashboard ConfigMap, wait for the workloads, and inspect:

```bash
kubectl apply -k observability/grafana/dashboards
kubectl -n observability rollout status deployment/prometheus-server --timeout=300s
kubectl -n observability rollout status deployment/prometheus-kube-state-metrics --timeout=300s
kubectl -n observability rollout status daemonset/prometheus-prometheus-node-exporter --timeout=300s
kubectl -n observability rollout status deployment/grafana --timeout=300s
kubectl -n observability get pods,svc,pvc
helm list -n observability
```

Expected: both releases are `deployed` at revision 1; the four pods are Ready with zero restarts; no PVC is listed; ConfigMap `task-board-dashboard` exists.

## 4. Access and login

Keep each port-forward in its own terminal. Prometheus is unauthenticated;
Grafana requires the local admin login.

```bash
kubectl -n observability port-forward svc/prometheus-server 9090:80
kubectl -n observability port-forward svc/grafana 3000:80
```

Open <http://localhost:9090> and <http://localhost:3000>. If a port is occupied,
use `19090:80` or `13000:80` and update the URLs.

For Grafana, log in as `admin`. Retrieve the password into a variable only, and
never print, log, screenshot, or commit it:

```bash
GRAFANA_ADMIN_PASSWORD="$(kubectl -n observability get secret grafana-admin \
  -o jsonpath='{.data.admin-password}' | base64 --decode)"
# Paste the variable at the login prompt or use it for API calls.
unset GRAFANA_ADMIN_PASSWORD
```

The Secret is local to the cluster and is not in Git.

## 5. Metrics and scrape

The backend exposes `/metrics` at the application root, not under `/api`; Nginx
does not proxy it, so Prometheus scrapes the backend Service directly. The
instrumentator emits `http_requests_total` with `handler`, `method`, and grouped
`status` labels (`2xx`, `4xx`, `5xx`), plus `http_request_duration_seconds`
(`_bucket`, `_sum`, `_count`) and `http_requests_inprogress`. The excluded
handlers `/metrics`, `/api/health/live`, and `/api/health/ready` create no series.

`observability/prometheus/values.yaml` adds this static job:

```yaml
extraScrapeConfigs: |
  - job_name: task-board-backend
    metrics_path: /metrics
    scrape_interval: 15s
    static_configs:
      - targets: ["task-board-backend.task-board.svc.cluster.local:8000"]
```

The chart's default jobs scrape kube-state-metrics, node-exporter,
kubelet/cAdvisor, and annotated Service endpoints. A ServiceMonitor is not used
because this split chart has no Prometheus Operator CRDs.

With the Prometheus port-forward running, check health, targets, and `up`:

```bash
curl -fsS http://127.0.0.1:9090/-/healthy
curl -fsS http://127.0.0.1:9090/-/ready
curl -fsS 'http://127.0.0.1:9090/api/v1/targets?state=active' \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); [print(t["labels"].get("job"), t["health"], t.get("lastError", "")) for t in d["data"]["activeTargets"]]'
curl -fsSG 'http://127.0.0.1:9090/api/v1/query' \
  --data-urlencode 'query=up{job="task-board-backend"}'
```

Expected after the M6 image is deployed: the target shows `up` and the query
returns `1`. At the end of validation it showed `down` with `server returned
HTTP status 404 Not Found` and a value of `0`; that is the pre-merge caveat.
A 404 from the backend itself means the running image predates M6; the
troubleshooting table covers the direct check.

## 6. Dashboard

The dashboard has UID `task-board`, title `Task Board — Application and
Cluster`, a 30-second refresh, a one-hour default range, and datasource UID
`prometheus` on every panel. Its eight panels are:

| Panel | Type | Signal |
|---|---|---|
| Request rate by handler and method | Time series | `rate(http_requests_total[5m])` by handler and method |
| p95 latency by handler | Time series | p95 from `http_request_duration_seconds_bucket` |
| 5xx error ratio | Stat | 5xx request rate divided by total request rate |
| Ready replicas (task-board) | Stat | `kube_deployment_status_replicas_ready` |
| Scrape target | Stat | `up{job="task-board-backend"}` |
| Pod restarts (last 1h) | Time series | `kube_pod_container_status_restarts_total` increase |
| Pod CPU usage | Time series | container CPU rate for `task-board` pods |
| Pod memory working set | Time series | container working set for `task-board` pods |

The datasource URL is
`http://prometheus-server.observability.svc.cluster.local:80`. The sidecar
container `grafana-sc-dashboard` watches ConfigMaps labeled `grafana_dashboard=1`
in namespace `observability` and copies them into Grafana provisioning. The
Kustomize generator disables the name hash, so the ConfigMap stays
`task-board-dashboard`.

After editing `task-board.json`, re-apply and verify through the API rather than
the UI. Screenshots are not required.

```bash
kubectl apply -k observability/grafana/dashboards

GRAFANA_ADMIN_PASSWORD="$(kubectl -n observability get secret grafana-admin \
  -o jsonpath='{.data.admin-password}' | base64 --decode)"
curl -fsS -u "admin:$GRAFANA_ADMIN_PASSWORD" \
  http://127.0.0.1:3000/api/dashboards/uid/task-board \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["dashboard"]["uid"], d["dashboard"]["title"], len(d["dashboard"]["panels"]))'
curl -fsS -u "admin:$GRAFANA_ADMIN_PASSWORD" \
  http://127.0.0.1:3000/api/datasources/uid/prometheus
unset GRAFANA_ADMIN_PASSWORD
```

Expected: the dashboard API returns UID `task-board`, title `Task Board —
Application and Cluster`, and eight panels; the datasource API returns UID
`prometheus` with type `prometheus`. The sidecar normally detects a ConfigMap
update without a restart; section 10 covers stale dashboards and sidecar logs.

## 7. Traffic generation

`scripts/generate-traffic.sh` drives bounded CRUD traffic through the frontend,
so requests pass through Nginx to the backend. Each iteration creates a task,
lists tasks, updates and reads it, requests one missing UUID for a real 4xx, and
deletes the task. A trap deletes pending tasks on success, error, `INT`, or
`TERM`; cleanup failure exits non-zero.

```bash
kubectl -n task-board port-forward svc/task-board-frontend 8080:8080
./scripts/generate-traffic.sh http://localhost:8080/api 90
make traffic DURATION=90
```

`make traffic` defaults to `APP_PORT=8080`, `DURATION=60`, and `INTERVAL=0.5`;
override them, for example `make traffic DURATION=90 INTERVAL=0.25`. The script
also accepts base URL, duration, and interval arguments.

During validation the run reported 86 iterations, 86 tasks created, 86 deleted,
and `cleanup_leftovers=0`; no tasks were left behind. Application series appear
only when the deployed backend has `/metrics`; with the current image, cluster
panels update but backend request panels stay empty.

## 8. Operations checks

Releases, pods, and storage:

```bash
helm list -n observability
kubectl -n observability get pods -o wide
kubectl -n observability get deploy,daemonset,svc,pvc
```

Expected: two releases at revision 1, four Ready pods with zero restarts, and no
observability PVC. Prometheus health, targets, and `up` use the commands in
section 5; all default cluster jobs should be `up`, while `task-board-backend`
remains DOWN until the M6 image is published and synced.

Grafana health is `GET /api/health`; the authenticated datasource and dashboard
checks are in section 6. The health body reports `database: ok` and version
`13.4.0`.

`kubectl top` is not reliable here because the Metrics API is not installed. Use
Docker and cAdvisor:

```bash
docker stats --no-stream minikube
kubectl top pods -n observability   # may report: Metrics API not available
curl -fsSG 'http://127.0.0.1:9090/api/v1/query' --data-urlencode \
  'query=sum by (pod) (container_memory_working_set_bytes{namespace="observability", container!="", container!="POD"})'
curl -fsSG 'http://127.0.0.1:9090/api/v1/query' --data-urlencode \
  'query=sum by (pod) (rate(container_cpu_usage_seconds_total{namespace="observability", container!="", container!="POD"}[5m]))'
kubectl describe node minikube | sed -n '/Allocated resources/,/Events/p'
kubectl get events -A --field-selector reason=OOMKilling
```

Observed: 2.712GiB/4GiB during validation and 2.186GiB/4GiB after the image
restore; observability containers used about 545MB memory and 0.084 CPU cores;
node allocations were 1290m/1244Mi requests and 2200m/2332Mi limits; there were
no OOMKilling events and zero restarts. A 2.7GiB reading leaves little headroom
on a 4GiB node; stop unrelated workloads before load testing and do not change
limits or the Minikube profile without approval.

## 9. Pre-merge image caveat and post-merge expectation

The backend image recorded in Git at `7bbcf94` is
`sha-ac589686fc59ccfa1cbd1dbcde8e06a8acee7a35`. It predates the M6 backend
change, returns 404 for `/metrics`, and explains the current target state.

During validation, `task-board-backend:m6-local` was loaded into Minikube,
self-heal was paused, and only the live Deployment was patched. `/metrics`
worked and the target was UP. The image was restored to `sha-ac58968...`,
self-heal was re-enabled, and final Argo was `Synced`/`Healthy` at `7bbcf94`
with both Deployments 1/1, PVC Bound 1Gi, and CRUD smoke task
`9a75e2c5-08fd-4aed-b09d-b9866871044d`.

**Do not leave the local image patch in place.** The local tag is not a supported
deployment state and must never be committed. Confirm the restore:

```bash
kubectl -n task-board get deployment task-board-backend -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
kubectl -n argocd get application task-board -o jsonpath='{.status.sync.status} {.status.health.status} {.status.sync.revision}{"\n"}'
kubectl -n argocd get application task-board -o jsonpath='{.spec.syncPolicy.automated.selfHeal}{"\n"}'
```

Expected: the image ends in `sha-ac589686fc59ccfa1cbd1dbcde8e06a8acee7a35`,
Argo reports `Synced Healthy 7bbcf94...`, and self-heal is `true`. The target API
reported `task-board-backend down` with `server returned HTTP status 404 Not
Found`; this is expected before the merge.

After the M6 PR merges, the normal path applies: `build-publish` publishes an
immutable `sha-<merge SHA>` image, `update-gitops` creates a bot commit for the
chart values, and Argo CD syncs and rolls out the backend. The next 15-second
scrape should make the target UP:

```bash
kubectl -n argocd get application task-board -o jsonpath='{.status.sync.status} {.status.health.status} {.status.sync.revision}{"\n"}'
kubectl -n task-board rollout status deployment/task-board-backend --timeout=300s
kubectl -n task-board get deployment task-board-backend -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
curl -fsSG 'http://127.0.0.1:9090/api/v1/query' --data-urlencode 'query=up{job="task-board-backend"}'
```

Expected: Argo is `Synced`/`Healthy` at the new revision, the image is the newly
published SHA rather than `sha-ac58968...`, and the PromQL result is `1`. Then run
the traffic script and confirm that request and latency panels populate.

## 10. Troubleshooting

| Symptom | Likely cause | Check | Fix |
|---|---|---|---|
| `task-board-backend` target is DOWN | Expected before M6 is merged: the running image predates `/metrics` and returns 404 | Check the Deployment image; port-forward and `curl -i http://127.0.0.1:18000/metrics` | Merge M6 and let publish, bot commit, and Argo sync deploy the new image. Do not leave a local image patch behind |
| Grafana datasource errors | Wrong UID/URL, Prometheus pod or Service unavailable, or DNS failure | `curl .../api/datasources/uid/prometheus`; `kubectl -n observability get svc,pods`; check Prometheus health | Restore UID `prometheus` and URL `http://prometheus-server.observability.svc.cluster.local:80`; wait for Prometheus |
| Dashboard not loaded | Missing sidecar label or value, wrong namespace, or sidecar error | `kubectl -n observability get configmap task-board-dashboard --show-labels`; sidecar logs | Re-apply the dashboards; ensure label `grafana_dashboard=1` and namespace `observability`; restart Grafana if needed |
| Prometheus memory pressure, OOM, or eviction | The 4GiB node is shared by Argo CD, the app, and monitoring | `docker stats --no-stream minikube`; cAdvisor queries; OOMKilling events | Stop unrelated workloads and reduce traffic. Do not change limits or the Minikube profile without approval |
| Grafana admin Secret missing | Grafana was installed before the Secret, or the Secret was deleted | `kubectl -n observability get secret grafana-admin` | Recreate it with section 3, restart Grafana, and log in with the new password |
| Port-forward fails: address already in use | Host port 9090 or 3000 is occupied | `ss -ltnp 'sport = :9090'; ss -ltnp 'sport = :3000'` | Stop the conflicting process or forward `19090:80` / `13000:80` and update the URLs |
| `kubectl top` reports `Metrics API not available` | The metrics-server addon is not installed in this profile | `kubectl top pods -n observability` | Use `docker stats` and the cAdvisor queries in section 8 |
| Observability data disappears after restart | No PVC; Prometheus uses a 1Gi `emptyDir` with 24h retention and Grafana has no persistence | `kubectl -n observability get pvc`; pod restart count | Expected. Do not claim long-term retention; dashboards re-provision from the ConfigMap |

## 11. Cleanup

Uninstall the releases, remove the unmanaged dashboard ConfigMap, and delete the
namespace. The local Secret is removed with the namespace.

```bash
helm uninstall grafana -n observability
helm uninstall prometheus -n observability
kubectl -n observability delete configmap task-board-dashboard --ignore-not-found
kubectl delete namespace observability
```

Verify that monitoring is gone and the application is untouched:

```bash
kubectl get pvc -n observability
kubectl -n task-board get deploy,pods,pvc
kubectl -n argocd get application task-board
```

There is no observability PVC to preserve. The Task Board PVC
`data-task-board-postgresql-0` is in `task-board` and is not affected by these
commands. Do not delete it during monitoring cleanup; doing so destroys
application data. To remove only the dashboard, delete the
`task-board-dashboard` ConfigMap instead of the namespace.

## 12. Security and constraints

- The Grafana admin password exists only in the local `grafana-admin` Secret.
  Never echo it, place it in Git, or include it in logs or evidence.
- All images are public (`quay.io`, `registry.k8s.io`, and `docker.io`); no
  private registry credentials are required.
- There is no ingress, TLS, LoadBalancer, or NodePort, and no paid resource:
  Prometheus and Grafana are reached only through localhost port-forwards.
- Do not change branch protection or the eight required checks, and do not
  modify the Task Board Argo CD Application for observability work.
- Prometheus and Grafana use ephemeral storage; there is no observability PVC,
  backup, or long-term retention claim.

## 13. References

- [M6 execution plan](milestone-6-plan.md)
- [M6 validation record](m6-validation.md)
- [Prometheus values](../observability/prometheus/values.yaml)
- [Grafana values](../observability/grafana/values.yaml)
- [Dashboard JSON](../observability/grafana/dashboards/task-board.json)
- [Dashboard kustomization](../observability/grafana/dashboards/kustomization.yaml)
- [Traffic generation script](../scripts/generate-traffic.sh)
- [Argo CD operations](argocd-gitops.md)
- [Prometheus chart documentation](https://github.com/prometheus-community/helm-charts/tree/main/charts/prometheus)
- [Grafana community chart documentation](https://github.com/grafana-community/helm-charts/tree/main/charts/grafana)
