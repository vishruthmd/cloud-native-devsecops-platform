# Milestone 6 — Prometheus and Grafana Execution Plan
Status: **complete locally (PR pending)** — implemented and locally validated on
2026-12-09; merge and post-merge verification pending
Date: 2026-12-10 · Branch: `m6/observability`

## Outcome (2026-12-09)

M6 was implemented and locally validated on `m6/observability`; the PR is
pending. The backend now exposes root `/metrics` through
`prometheus-fastapi-instrumentator` 8.1.1 with `handler`, `method`, and `status`
labels, excluding `/metrics` and both health probes; four metrics tests were
added and all 18 backend tests pass. In namespace `observability`, Helm
installed `prometheus` chart 31.0.2 (Prometheus v3.16.0, kube-state-metrics
9.1.1/v2.20.0, node-exporter 6.0.0/v1.13.1) and `grafana` chart 14.8.0
(Grafana 13.4.0) with no Alertmanager, Pushgateway, or PVC; all pods were Ready
with 0 restarts. The static `task-board-backend` target was UP during
local-image validation, and Grafana datasource `prometheus` plus dashboard
`task-board` (8 panels) returned real data.

An 86-iteration traffic run created and deleted 86 tasks with 0 errors and 0
leftovers. PromQL showed about 1.7 req/s, p95 0.095s, 4xx about 0.284/s, 0
restarts, backend pod memory about 181MB, and observability memory about 545MB.
The Minikube container measured 2.712GiB/4GiB during validation and
2.186GiB/4GiB final; node requests were 1290m/1244Mi and limits 2200m/2332Mi,
with no OOM and no observability PVCs. Local checks passed: `uv lock`, ruff,
18 pytest tests, Helm template/lint with `--kube-version 1.37.0`, dashboard
server dry-run, actionlint, Trivy filesystem and image scans (0 findings), and a
final CRUD smoke. The final local pre-merge Argo state, observed at
`2026-12-09T20:26:30Z`, is `Synced`/`Healthy` at `7bbcf94`, with
backend/frontend 1/1 on `sha-ac58968…` and the 1Gi PVC `Bound`.

Caveat: validation temporarily used local image `task-board-backend:m6-local`
with a live-only backend patch and Argo self-heal paused, then restored the
pre-M6 image and self-heal. The local tag was never committed, and the current
app metrics target is DOWN until the M6 image is published after merge.
Evidence: [m6-validation.md](m6-validation.md); operations guide:
[monitoring.md](monitoring.md).

Post-merge follow-up, not yet observed: after the M6 PR merges, confirm Build
and Publish publishes the backend image containing `/metrics`, the bot commit
updates `helm/task-board/values.yaml`, Argo CD syncs that commit, and the
`task-board-backend` target is UP with dashboard data. Do not treat this as
pre-merge evidence.

## Summary
This plan adds real observability to the running Task Board: a backend `/metrics`
endpoint, pinned Prometheus and Grafana charts in a new `observability`
namespace, application and cluster scraping, one provisioned dashboard, and a
bounded traffic script that cleans up after itself. Every validation statement
below is planned; observed evidence goes in `docs/m6-validation.md` only after
the commands run.

## 1. Goal and exit criteria (PRD M6 / FR-08)
Goal: make the running Task Board observable with real application and cluster
metrics, satisfying FR-08 without paid services.

> PRD M6: Install Prometheus and Grafana using maintained Helm charts. Configure
> scraping for available application and cluster metrics. Add a dashboard.
> Document local access and cleanup. Exit: Grafana displays real metrics from the
> running project.

> FR-08: Prometheus is healthy and scrapes configured targets. Grafana is
> accessible locally. At least one useful dashboard is provided. Dashboard panels
> show real collected data, not fabricated sample values.

| M6 / FR-08 requirement | Concrete M6 check | Planned evidence |
|---|---|---|
| Prometheus and Grafana deployed locally. | `helm list -n observability` shows the two releases; all observability pods Ready. | Release names, chart versions, pod readiness, timestamps. |
| Prometheus healthy and scraping. | `/-/healthy` and `/-/ready` return 200; targets API shows `task-board-backend` healthy; `up{job="task-board-backend"}` is 1. | HTTP status/body, target job/health/lastError, PromQL value. |
| Grafana accessible locally. | `GET /api/health` returns 200 through port-forward; login page loads at `http://localhost:3000`. | HTTP status/body, port-forward command, timestamp. |
| At least one useful dashboard. | Dashboard UID `task-board` is provisioned with application and workload panels. | `/api/search`, `/api/dashboards/uid/task-board`, panel list. |
| Panels show real collected data. | After traffic: request rate and p95 are non-zero, ready replicas 1/1, CPU/memory series exist, target up 1, 5xx observed (likely 0). | PromQL results and panel values at a UTC timestamp; M6 exit is met when Grafana renders them. |

## 2. Scope and non-goals
In scope: backend `/metrics` and tests; Prometheus, kube-state-metrics,
node-exporter, and Grafana with pinned charts; app and cluster scraping; one
dashboard; bounded traffic generation; access/operations/cleanup docs; and
validation. Out of scope: Loki/logging/tracing; alerting/Alertmanager; ingress/
TLS/public exposure; HA, remote write, or long-term retention; paid services;
Task Board product changes beyond metrics; replacing Argo CD; and Argo-managed
observability in M6. Do not change the Minikube profile, metrics-server addon,
branch protection, or the eight required checks.

## 3. Current state and assumptions (verified)
Verified at plan time (2026-12-10):

| Area | State |
|---|---|
| Git | `main` HEAD `7bbcf9489f96fedb61cbdb7d58c6a1a198397682`; M5 merged as PR #6 at `ac589686fc59ccfa1cbd1dbcde8e06a8acee7a35`; bot commit `7bbcf94` set both images to `sha-ac589686fc59ccfa1cbd1dbcde8e06a8acee7a35`. |
| Argo CD | v3.6.4 Application `task-board` is `Synced`/`Healthy` at `7bbcf94`; backend/frontend 1/1; PVC `data-task-board-postgresql-0` Bound 1Gi; post-merge full CRUD smoke passed. |
| Cluster | Minikube v1.39.0, Kubernetes v1.37.0, kubectl v1.37.4, Helm v3.22.2, Docker driver, 2 CPUs, 4096 MiB, `standard` StorageClass. |
| Resources | Minikube container measured 1.627GiB / 4GiB (about 2.4GiB headroom); cluster requests about 1100m/796Mi and limits about 1300m/1372Mi. `kubectl top nodes` reports `Metrics API not available`, so use `docker stats` plus cAdvisor. |
| Backend | No `/metrics` route; `prometheus-fastapi-instrumentator` is absent from `pyproject.toml` and `uv.lock`. |
| Observability | `observability/` is empty; `argocd/applications/` contains only `task-board.yaml`. |
| Required checks | Eight, unchanged: `backend`, `backend-postgres`, `frontend`, `docker-build-scan (backend)`, `docker-build-scan (frontend)`, `compose-config`, `trivy-fs`, `helm`. |

Assumptions: pinned charts remain available and compatible; pre-merge validation
uses a local backend image and a temporary live-only patch because the M6 image
is not published until after merge; after merge the normal `build-publish` → bot
commit → Argo sync path applies the immutable image; ports 9090/3000 are free
(else 19090/13000); and the M5 docs are corrected on this branch.

## 4. Target topology
```text
Minikube v1.39.0 (single node, 2 CPU, 4 GiB)
├─ observability
│  ├─ prometheus-server :80
│  │  ├─ scrape task-board-backend.task-board.svc.cluster.local:8000/metrics
│  │  ├─ kube-state-metrics :8080
│  │  ├─ node-exporter :9100
│  │  └─ kubelet/cAdvisor (chart default, container CPU/memory)
│  ├─ grafana :80 + dashboard sidecar -> ConfigMap task-board-dashboard
│  └─ grafana-admin Secret (local only)
├─ task-board (Argo CD, unchanged)
│  ├─ backend 1/1 -> /metrics :8000
│  ├─ frontend 1/1
│  └─ PostgreSQL + PVC data-task-board-postgresql-0 (1Gi)
└─ argocd: Argo CD v3.6.4 -> task-board only

Host :9090 -> svc/prometheus-server:80; :3000 -> svc/grafana:80
Grafana -> Prometheus (datasource UID `prometheus`)
```
Human bootstrap owns the observability releases and dashboard ConfigMap; the
Task Board remains owned by Argo CD.

## 5. Versions, pins, and deployment decision
| Component | Pin | Notes |
|---|---|---|
| `prometheus-fastapi-instrumentator` | 8.1.1 | Python >=3.10; backend is >=3.12,<3.14; resolves with `prometheus-client` and the Starlette 1.x stack. |
| Prometheus chart | `prometheus-community/prometheus` 31.0.2 | Prometheus v3.16.0; `kubeVersion: >=1.19.0-0`. |
| Grafana chart | `grafana-community/grafana` 14.8.0 | Grafana v13.4.0; OCI `oci://ghcr.io/grafana-community/helm-charts/grafana`; `kubeVersion: ^1.25.0-0`. Do not use deprecated `grafana/grafana` 10.5.15. |

Pin-review rule: recheck these pins at implementation start and record exact
chart/app versions and digests in the validation record.

Prometheus OCI subcharts: `alertmanager` 2.5.3 and `prometheus-pushgateway`
3.11.2 are disabled; `kube-state-metrics` 9.1.1 and
`prometheus-node-exporter` 6.0.0 are enabled. This saves memory and storage.

Kubernetes v1.37 caveat: both chart ranges include v1.37, but upstream CI may
not exercise that minor. Lint/template with `--kube-version 1.37.0`, dry-run,
and a real install are mandatory. If a chart rejects or misbehaves, stop and get
owner visibility before changing a pin; never use `latest`.

Deployment decision: bootstrap with Helm using the pinned values and dashboards
in Git; Argo CD remains the Task Board GitOps controller. This fits the 4GiB
profile and avoids Argo repo-server OCI/subchart handling; M6 only requires
maintained charts. The trade-off is manual reconciliation. Optional follow-up:
add Argo Applications after M6.

## 6. Resource budget and persistence
| Component | CPU request | Memory request | CPU limit | Memory limit | Storage |
|---|---:|---:|---:|---:|---|
| Prometheus server | 100m | 256Mi | 500m | 512Mi | emptyDir 1Gi, retention 24h |
| kube-state-metrics | 20m | 32Mi | 100m | 128Mi | None |
| node-exporter | 20m | 32Mi | 100m | 64Mi | None; one node |
| Grafana | 50m | 128Mi | 200m | 256Mi | emptyDir |
| **Total** | **190m** | **448Mi** | **900m** | **960Mi** | No PVCs |

Adding M6 gives roughly 1290m/1244Mi requests and 2200m/2332Mi limits. CPU
limits exceed the 2-CPU node as overcommit (burst ceilings, not reservations);
memory limits stay below 4GiB. The 1.627GiB measured usage leaves about 2.4GiB
headroom, so the budget fits but must be measured. The Prometheus config-reloader
and Grafana dashboard sidecar set no requests, so the table is the main-container
budget; actual pod usage is measured.

No persistence: Prometheus uses `server.persistentVolume.enabled=false`,
`server.emptyDir.sizeLimit=1Gi`, and `server.retention=24h`; Grafana uses
`persistence.enabled=false`; dashboards come from the ConfigMap. No
observability PVC is created; history is intentionally lost on restart.

## 7. Backend metrics design
Add `"prometheus-fastapi-instrumentator==8.1.1"` to
`application/backend/pyproject.toml`, run `uv lock`, and commit `uv.lock`.
Import `Instrumentator` at the top of `application/backend/app/main.py` and
instrument after the existing `app = create_app()`:
```python
Instrumentator(
    excluded_handlers=["/metrics", "/api/health/live", "/api/health/ready"],
    should_instrument_requests_inprogress=True,
).instrument(app).expose(app, endpoint="/metrics", include_in_schema=False)
```

The endpoint is `/metrics`, not `/api/metrics`; Nginx does not proxy it, so
Prometheus scrapes the backend Service directly. Exclude `/metrics` to avoid
self-counting and the live/ready probes to avoid probe noise; keep `/api/health`
and task routes instrumented. Keep default status grouping (`2xx`/`4xx`/`5xx`)
and handler templating. `should_instrument_requests_inprogress` adds the gauge.

Expected names: `http_requests_total` (`handler`, `method`, `status`),
`http_request_duration_seconds` (`handler`, `method`, plus `_bucket`/`_sum`/
`_count`), and `http_requests_inprogress` (no labels by default). It also
exposes size summaries and a high-resolution histogram; dashboard queries use
only the names above. Inspect actual labels with `curl` before finalizing;
adapt `status=~"5.."` if status is not grouped.

Tests in `application/backend/tests/test_metrics.py`: (1) 200 with a
`text/plain` Prometheus content type; (2) body contains the three expected
families; (3) a `/api/tasks` request increases the matching
`http_requests_total{handler="/api/tasks",method="GET",status="2xx"}` sample;
(4) `/metrics`, `/api/health/live`, and `/api/health/ready` are absent from
instrumented handler labels. Parse with `prometheus_client.parser`; compare
counters before/after because they are process-global.

Pre-merge image path: tests and a local uvicorn/SQLite run prove the endpoint.
For pre-publication scraping, build the backend locally, load it into Minikube,
temporarily disable Argo self-heal, and patch only the live backend Deployment.
Restore the original image, re-enable self-heal, and never commit the local tag.
After merge, the published image and normal Argo sync replace this aid.

## 8. Scrape design
`observability/prometheus/values.yaml` uses the chart's root-level
`extraScrapeConfigs` string:
```yaml
extraScrapeConfigs: |
  - job_name: task-board-backend
    metrics_path: /metrics
    scrape_interval: 15s
    static_configs:
      - targets:
          - task-board-backend.task-board.svc.cluster.local:8000
```

The chart's default service-endpoint discovery scrapes KSM and node-exporter
through their `prometheus.io/scrape` annotations. Its default
`kubernetes-nodes-cadvisor` job supplies container CPU/memory; node-exporter
supplies node-level metrics and KSM supplies deployment, pod, and restart state.
No ServiceMonitor is used because the split chart has no Prometheus
Operator/CRDs; a static config is native.

## 9. Dashboard design
Files: `observability/grafana/dashboards/task-board.json` plus a Kustomize
generator that creates the ConfigMap with label `grafana_dashboard: "1"`:
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: observability
generatorOptions: {disableNameSuffixHash: true}
configMapGenerator:
  - name: task-board-dashboard
    files: [task-board.json]
    options:
      labels: {grafana_dashboard: "1"}
```

Grafana enables the sidecar and provisions a fixed datasource UID:
```yaml
sidecar:
  dashboards: {enabled: true, label: grafana_dashboard, labelValue: "1", searchNamespace: observability}
datasources:
  datasources.yaml:
    apiVersion: 1
    datasources:
      - {name: Prometheus, type: prometheus, uid: prometheus, access: proxy, url: http://prometheus-server.observability.svc.cluster.local:80, isDefault: true}
```
`task-board.json` uses UID `task-board`, title
`Task Board — Application and Cluster`, refresh `30s`, last-hour default range,
and `{"type":"prometheus","uid":"prometheus"}` on every target.

| Panel | Type | Representative PromQL |
|---|---|---|
| Request rate | Time series | `sum by (handler, method) (rate(http_requests_total{job="task-board-backend"}[5m]))` |
| p95 latency | Time series | `histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{job="task-board-backend"}[5m])))` |
| 5xx error rate | Stat/time series | `sum(rate(http_requests_total{job="task-board-backend", status=~"5.."}[5m])) / sum(rate(http_requests_total{job="task-board-backend"}[5m]))` |
| Ready replicas | Stat | `kube_deployment_status_replicas_ready{namespace="task-board", deployment=~"task-board-.*"}` |
| Pod restarts | Time series | `sum by (pod) (increase(kube_pod_container_status_restarts_total{namespace="task-board"}[1h]))` |
| Pod CPU | Time series | `sum by (pod) (rate(container_cpu_usage_seconds_total{namespace="task-board", container!="", container!="POD"}[5m]))` |
| Pod memory | Time series | `sum by (pod) (container_memory_working_set_bytes{namespace="task-board", container!="", container!="POD"})` |
| Target up | Stat | `up{job="task-board-backend"}` |

Verify actual labels before finalizing. `status=~"5.."` matches grouped `5xx`
and exact codes. Add `or vector(0)` to render zero instead of “No data”; do not
induce a database outage to fabricate a 5xx. The traffic script may request one
missing UUID to produce a real 4xx for the status label.

## 10. Grafana admin secret and access
Create the namespace and a local-only Secret; never echo or commit the password:
```bash
kubectl apply -f observability/namespace.yaml
GRAFANA_ADMIN_PASSWORD="$(openssl rand -base64 24)"
kubectl -n observability create secret generic grafana-admin \
  --from-literal=admin-user=admin \
  --from-literal=admin-password="$GRAFANA_ADMIN_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -
unset GRAFANA_ADMIN_PASSWORD
```

Grafana uses `admin.existingSecret: grafana-admin`. Access is port-forward only;
there is no ingress, TLS, LoadBalancer, or public exposure:
```bash
kubectl -n observability port-forward svc/prometheus-server 9090:80
kubectl -n observability port-forward svc/grafana 3000:80
```
Prometheus is at <http://localhost:9090>; Grafana at <http://localhost:3000>.
For login, read the Secret's `admin-password` into a variable or clipboard; never echo it.

## 11. Traffic generation
Add executable `scripts/generate-traffic.sh` and a `make traffic` target. It
accepts a base URL and bounded duration:
```bash
./scripts/generate-traffic.sh http://localhost:8080/api 90
make traffic DURATION=90
```

Defaults: `http://localhost:8080/api`, 60 seconds, 0.5-second interval;
`DURATION`/`INTERVAL` are overridable. Use the frontend port-forward so traffic
exercises Nginx and the backend. Each iteration creates, lists, updates, and
deletes a task; IDs are removed in an `EXIT`/`INT`/`TERM` trap, including on
failure. One missing-UUID request produces a real 4xx and creates no data.
Print counts and leftover IDs; exit non-zero on setup/cleanup failure.
```make
DURATION ?= 60

traffic: ## Generate bounded CRUD traffic through the frontend
	./scripts/generate-traffic.sh http://localhost:$(APP_PORT)/api $(DURATION)
```

## 12. Validation and evidence plan
All commands are planned; record exit status and UTC timestamps, not invented
results. Evidence goes in `docs/m6-validation.md` only after observation.

Backend dependency, lint, tests, and local endpoint:
```bash
cd application/backend
uv lock && uv lock --check && uv sync --frozen
uv run ruff check . && uv run ruff format --check . && uv run pytest
# terminal 1: make backend-run-sqlite
curl -fsS http://127.0.0.1:8000/metrics | \
  grep -E '^http_(requests_total|request_duration_seconds|requests_inprogress)' | head
```

Charts, templates, and server dry-runs:
```bash
mkdir -p /tmp/opencode/charts
helm pull oci://ghcr.io/prometheus-community/charts/prometheus \
  --version 31.0.2 --untar --untardir /tmp/opencode/charts
helm pull oci://ghcr.io/grafana-community/helm-charts/grafana \
  --version 14.8.0 --untar --untardir /tmp/opencode/charts
helm lint /tmp/opencode/charts/prometheus --kube-version 1.37.0 \
  -f observability/prometheus/values.yaml && \
helm template prometheus /tmp/opencode/charts/prometheus -n observability \
  --kube-version 1.37.0 -f observability/prometheus/values.yaml > /tmp/opencode/prometheus-render.yaml
helm lint /tmp/opencode/charts/grafana --kube-version 1.37.0 \
  -f observability/grafana/values.yaml && \
helm template grafana /tmp/opencode/charts/grafana -n observability \
  --kube-version 1.37.0 -f observability/grafana/values.yaml > /tmp/opencode/grafana-render.yaml
kubectl apply --dry-run=server -f observability/namespace.yaml
kubectl apply -f observability/namespace.yaml
kubectl apply --dry-run=server -k observability/grafana/dashboards
```

Install, wait, and inspect:
```bash
helm repo add prometheus-community \
  https://prometheus-community.github.io/helm-charts --force-update
helm upgrade --install prometheus prometheus-community/prometheus \
  --version 31.0.2 --namespace observability \
  -f observability/prometheus/values.yaml --wait --timeout 10m
helm upgrade --install grafana oci://ghcr.io/grafana-community/helm-charts/grafana \
  --version 14.8.0 --namespace observability \
  -f observability/grafana/values.yaml --wait --timeout 10m
kubectl apply -k observability/grafana/dashboards
for r in deployment/prometheus-server deployment/prometheus-kube-state-metrics \
  deployment/grafana; do kubectl -n observability rollout status "$r" --timeout=300s; done
kubectl -n observability rollout status daemonset/prometheus-prometheus-node-exporter --timeout=300s
kubectl -n observability get pods,svc,pvc
helm list -n observability
```

Prometheus health, targets, and PromQL:
```bash
kubectl -n observability port-forward svc/prometheus-server 9090:80
curl -fsS http://127.0.0.1:9090/-/healthy
curl -fsS http://127.0.0.1:9090/-/ready
curl -fsS 'http://127.0.0.1:9090/api/v1/targets?state=active' \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); [print(t["labels"].get("job"), t["health"], t.get("lastError","")) for t in d["data"]["activeTargets"]]'
for q in 'up{job="task-board-backend"}' \
  'sum(rate(http_requests_total{job="task-board-backend"}[5m]))' \
  'histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{job="task-board-backend"}[5m])))'; do
  curl -fsSG 'http://127.0.0.1:9090/api/v1/query' --data-urlencode "query=$q"
done
```

Grafana health, datasource, and dashboard:
```bash
kubectl -n observability port-forward svc/grafana 3000:80
curl -fsS http://127.0.0.1:3000/api/health
GRAFANA_ADMIN_PASSWORD="$(kubectl -n observability get secret grafana-admin \
  -o jsonpath='{.data.admin-password}' | base64 --decode)"
curl -fsS -u "admin:$GRAFANA_ADMIN_PASSWORD" \
  http://127.0.0.1:3000/api/datasources/uid/prometheus
curl -fsS -u "admin:$GRAFANA_ADMIN_PASSWORD" \
  http://127.0.0.1:3000/api/dashboards/uid/task-board
unset GRAFANA_ADMIN_PASSWORD
```

Traffic, resources, Argo, and static checks:
```bash
kubectl -n task-board port-forward svc/task-board-frontend 8080:8080
make traffic DURATION=90
# Optional task count; the script itself reports any leftover IDs.
curl -fsS http://localhost:8080/api/tasks | python3 -c \
  'import json,sys; print(len(json.load(sys.stdin)))'
docker stats --no-stream minikube
kubectl -n observability top pods   # only if the Metrics API is available
kubectl describe node minikube | sed -n '/Allocated resources/,/Events/p'
kubectl get events -A --field-selector reason=OOMKilling
kubectl -n argocd get application task-board \
  -o jsonpath='{.status.sync.status}{" "}{.status.health.status}{" "}{.status.sync.revision}{"\n"}'
kubectl -n task-board get deploy,pods,pvc
make ci-lint && make scan-fs
git diff --check
```

If `kubectl top` remains unavailable, use `docker stats` plus
`sum by (pod) (container_memory_working_set_bytes{namespace="observability",container!=""})`.
Planned evidence: lock/test results, lint/template output, dry-runs, releases
and pod readiness, no Alertmanager/Pushgateway/PVC, healthy targets, non-empty
PromQL after traffic, Grafana health/datasource/dashboard, traffic cleanup,
resource use, no OOM events, task-board still `Synced`/`Healthy` with 1/1 and
PVC Bound, and passing static checks. Redact secrets; separate pre-merge local
evidence from post-merge GitHub/Argo evidence.

## 13. Risks, owner actions, and definition of done
| Risk | Mitigation |
|---|---|
| 4GiB memory pressure/OOM. | Split stack, disable Alertmanager/Pushgateway, emptyDir + 24h retention, measure before/after, check OOM events; stop and ask before changing the Minikube profile. |
| Chart drift, unavailable pin, or v1.37 incompatibility. | Pin exact versions/digests, recheck at start, lint/template with `--kube-version 1.37.0`, dry-run, real install; record failures and stop before repinning; never use `latest`. |
| Grafana chart deprecation. | Use `grafana-community/grafana` 14.8.0, not `grafana/grafana` 10.5.15. |
| Datasource, target, or label drift. | Fixed UID `prometheus`; verify the datasource API, target health/RBAC, and live `handler`/`method`/`status`/`container`/`pod` labels before finalizing queries. |
| Ephemeral Prometheus data. | emptyDir 1Gi + 24h retention; document history loss; claim no long-term retention. |
| No ingress/TLS or port-forward conflict. | Port-forward only; document 19090/13000 fallbacks; do not change Service ports. |
| Secret exposure. | Local generated password, `existingSecret`, no echo/commit/log, redact evidence. |
| No paid resources. | Local Minikube/open-source charts/GHCR/port-forward only. |
| Pre-merge image unpublished. | Local image + temporary live-only patch with self-heal paused; restore image and self-heal. |
| Sidecar/target/cAdvisor missing. | Check label/value/namespace, sidecar logs, target health/RBAC; never claim pod CPU/memory until observed. |

Owner actions: merge the M6 PR after all eight required checks pass; no
credential/admin action is expected (the Grafana Secret is local and the
repository is public); decide later whether observability moves under Argo CD;
confirm the post-merge publish/bot commit/Argo sync as post-merge evidence; and
delete `m6/observability` after merge.

Definition of done:
- [x] Plan committed; M5 post-merge status corrected in `README.md`,
      `docs/architecture.md`, `docs/implementation-plan.md`,
      `docs/milestone-5-plan.md`, `docs/m5-validation.md`, `docs/argocd-gitops.md`,
      and `docs/m5-handoff.md` using PR #6 / `ac58968` / `7bbcf94`.
- [x] Instrumentator dependency/`uv.lock`, root `/metrics` with probe/metrics
      exclusions, metrics tests, backend lint, and pytest are complete.
- [x] Observability namespace/values/dashboard/kustomization are committed;
      chart lint/template and server dry-runs pass.
- [x] Prometheus/KSM/node-exporter/Grafana are Ready; Alertmanager/Pushgateway
      absent; Prometheus healthy; cluster targets up and the app target up during
      local-image validation. The app target is DOWN after restoring the pre-M6
      image until the post-merge image is published.
- [x] Grafana accessible; datasource `prometheus` and dashboard `task-board`
      provisioned.
- [x] Traffic yields non-zero rate/latency; workload panels show real data; the
      5xx panel rendered 0 with no 5xx series while real 4xx traffic was
      observed; resource budget measured with no OOM.
- [x] Access/ops/cleanup docs and `docs/m6-validation.md` contain observed
      evidence; pre/post-merge separated; static checks pass; no secrets, paid
      resources, ingress/TLS, or Task Board Argo changes.
- [ ] PR open/merge and post-merge verification: published metrics image, bot
      commit, Argo sync, app target UP, and dashboard data.
- [ ] Branch `m6/observability` deleted after merge.

## 14. Commit sequence
Flexible; more commits are allowed. Keep each commit atomic and secret-free.

| # | Commit | Files | Timing |
|---|---|---|---|
| 1 | `docs: add the M6 Prometheus and Grafana execution plan` | `docs/milestone-6-plan.md` | First |
| 2 | `docs: record the M5 post-merge state` | `README.md`, `docs/architecture.md`, `docs/implementation-plan.md`, `docs/milestone-5-plan.md`, `docs/m5-validation.md`, `docs/argocd-gitops.md`, `docs/m5-handoff.md` | Before M6 evidence |
| 3 | `feat(backend): add the Prometheus instrumentator dependency` | `application/backend/pyproject.toml`, `application/backend/uv.lock` | After `uv lock` |
| 4 | `feat(backend): expose Prometheus metrics at /metrics` | `application/backend/app/main.py` | After dependency |
| 5 | `test(backend): cover the metrics endpoint and exclusions` | `application/backend/tests/test_metrics.py` | After instrumentation |
| 6 | `feat(observability): add pinned Prometheus and Grafana values` | `observability/namespace.yaml`, `observability/prometheus/values.yaml`, `observability/grafana/values.yaml` | After chart lint |
| 7 | `feat(observability): provision the Task Board dashboard` | `observability/grafana/dashboards/task-board.json`, `observability/grafana/dashboards/kustomization.yaml` | After dry-run |
| 8 | `feat(scripts): add bounded traffic generation` | `scripts/generate-traffic.sh`, `Makefile` | After cleanup test |
| 9 | `docs: add the monitoring operations guide` | `docs/monitoring.md` | After access/cleanup exercise |
| 10 | `docs: add the M6 validation record` | `docs/m6-validation.md` | Only after observation |
| 11 | `docs: finalize README, architecture, and implementation plan` | `README.md`, `docs/architecture.md`, `docs/implementation-plan.md` | After validation |
| 12 | PR `m6/observability` → `main` | All above | Owner opens/merges |

## 15. Assumptions and open questions
- Split charts fit the 4GiB profile; Helm bootstrap is an M6 trade-off, and
  moving observability under Argo CD is a follow-up, not an FR-08 blocker.
- Dashboard queries depend on actual instrumentator labels; the JSON is not
  final until live `/metrics` is inspected. The Grafana password is local only;
  rotate the Secret if lost.
- Pre-merge evidence uses a local image; post-merge evidence is pending.
  `kubectl top` may stay unavailable, so use `docker stats` plus cAdvisor.
- No ingress/TLS, Minikube profile, metrics-server addon, required-check, or
  branch-protection change is planned.
