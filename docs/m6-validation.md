# M6 Validation Record — Prometheus and Grafana Observability

Status: **complete locally — PR pending** (2026-12-09/10 UTC)

Branch: `m6/observability`

This record contains pre-merge local evidence for M6: the backend `/metrics`
endpoint and tests, pinned Prometheus/Grafana installations, scraping, the
dashboard, traffic, resources, and static checks. The M6 PR is not open; no PR
checks, merge, post-merge Build and Publish run, bot commit, or Argo CD sync of
an M6-published image has been observed. Those items are pending in section 14.

Related: [M6 execution plan](milestone-6-plan.md),
[monitoring guide](monitoring.md), [M5 validation record](m5-validation.md),
[Prometheus values](../observability/prometheus/values.yaml),
[Grafana values](../observability/grafana/values.yaml), and
[dashboard definition](../observability/grafana/dashboards/task-board.json).

## 1. Status, scope, and evidence boundary

| Phase | Scope | Status |
|---|---|---|
| Pre-merge local (this record) | Backend metrics, chart install, scrape configuration, dashboard, traffic, resources, static checks | Complete |
| Pull request | Open the M6 PR, run the eight required checks | Pending; no PR exists |
| Post-merge | Merge, publish the metrics-enabled backend image, bot commit, Argo sync, final target and dashboard confirmation | Pending; no evidence observed |

Final local application state was observed at `2026-12-09T20:26:30Z`: Argo CD
Application `task-board` was `Synced`/`Healthy` at
`7bbcf9489f96fedb61cbdb7d58c6a1a198397682`, self-heal was true, backend and
frontend were `1/1` on `sha-ac589686fc59ccfa1cbd1dbcde8e06a8acee7a35`, and PVC
`data-task-board-postgresql-0` was `Bound` at 1Gi. The final CRUD smoke passed
with task `9a75e2c5-08fd-4aed-b09d-b9866871044d`.

The observability stack is locally bootstrapped with Helm; it is not managed by
Argo CD in M6. There is no Alertmanager, Pushgateway, ingress, TLS, or paid
resource.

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
| Argo CD | v3.6.4, Application `task-board` |
| Application namespace | `task-board` |
| Observability namespace | `observability` (`observability/namespace.yaml`) |
| Repository | `https://github.com/vishruthmd/cloud-native-devsecops-platform.git` |
| Branch | `m6/observability` |
| Metrics API | Unavailable; `kubectl top` could not be used |
| Application access | `kubectl port-forward` only; no ingress or TLS |

`kubectl top` and the Metrics API were unavailable; resource evidence uses
`docker stats` and Prometheus cAdvisor metrics, with no `kubectl top` values claimed.

## 3. Versions and pins

| Artifact | Pin / observed value | Evidence |
|---|---|---|
| `prometheus-fastapi-instrumentator` | 8.1.1 | `uv.lock`; declared range `>=8.1.1,<9.0` in `application/backend/pyproject.toml` |
| `prometheus-client` | 0.26.0 | `uv.lock` |
| Prometheus Helm chart | `prometheus-community/prometheus` 31.0.2 | `helm list`: `prometheus-31.0.2`; chart digest not captured |
| Prometheus application | v3.16.0 | `helm list`; server image tag |
| Prometheus image | `quay.io/prometheus/prometheus:v3.16.0` | Running pod image |
| Prometheus subcharts | kube-state-metrics 9.1.1; prometheus-node-exporter 6.0.0 | Verified in the Prometheus render |
| kube-state-metrics image | `registry.k8s.io/kube-state-metrics/kube-state-metrics:v2.20.0` | Running pod image |
| node-exporter image | `quay.io/prometheus/node-exporter:v1.13.1` | Running pod image |
| Prometheus config-reloader image | `quay.io/prometheus-operator/prometheus-config-reloader:v0.95.2` | Running pod image |
| Grafana Helm chart | `grafana-community/grafana` 14.8.0 | `helm list`: chart `grafana-14.8.0` |
| Grafana application | 13.4.0 | `/api/health`; `helm list` |
| Grafana image | `docker.io/grafana/grafana:13.4.0-distroless` | Running pod image |
| Grafana chart OCI digest | `sha256:051ca58cc9fd1c3d6c431b9baa6e460fc254caec2dba46855bc1cc205327f068` | OCI pull/install output |
| Grafana dashboard sidecar image | `quay.io/kiwigrid/k8s-sidecar:2.14.3` | Running pod image |
| Dashboard UID / title | `task-board` / `Task Board — Application and Cluster` | Grafana API |

The chart templates were rendered with `--kube-version 1.37.0` during validation; both
subchart versions above were verified in that render. No `latest` tag was used.

## 4. Backend metrics implementation and tests

The dependency was added to `application/backend/pyproject.toml` as
`prometheus-fastapi-instrumentator>=8.1.1,<9.0` and locked at 8.1.1. The lock
also records `prometheus-client` 0.26.0.

Instrumentation is in `application/backend/app/main.py`, after the application
factory builds the FastAPI app:

```python
Instrumentator(
    excluded_handlers=["/metrics", "/api/health/live", "/api/health/ready"],
    should_instrument_requests_inprogress=True,
).instrument(app).expose(app, endpoint="/metrics", include_in_schema=False)
```

The endpoint is the root `/metrics`, not `/api/metrics`. Nginx does not proxy it;
Prometheus scrapes the backend Service directly. `/metrics` is excluded to avoid
self-counting, and both probe endpoints are excluded to avoid probe noise.

`uv lock --check` resolved 42 packages, `uv sync --frozen` audited 38, ruff
passed, and pytest passed 18 tests (14 existing plus 4 metrics tests). A
TestClient `GET /metrics` returned 200 with
`text/plain; version=1.0.0; charset=utf-8`; the body contained
`http_requests_total`, `http_request_duration_seconds_count`, and
`http_requests_inprogress`. Confirmed samples were
`http_requests_total{handler="/",method="GET",status="2xx"}`,
`http_request_duration_seconds_count{handler="/",method="GET"}`, and
`http_requests_inprogress 0.0`.

The excluded handlers `/metrics`, `/api/health/live`, and `/api/health/ready`
were absent from the instrumented handler labels. Status values were grouped as
`2xx`/`4xx`/`5xx`, not raw HTTP codes. The four tests in
`application/backend/tests/test_metrics.py` cover the content type and expected
families, counter increments for `/`, the three exclusions, and the duration
histogram count.

## 5. Local image caveat and restore

Because the M6 backend image is not published before the PR merges, validation
used a local image and a temporary live-only deployment override. This was an
aid, not the final application state.

| Step | Observed result |
|---|---|
| Local build and load | `task-board-backend:m6-local` built with Docker; `minikube image load` succeeded |
| Image scan | Trivy 0.77.0, HIGH/CRITICAL, ignore-unfixed: exit 0, 0 findings |
| Argo self-heal | Temporarily patched false on the live Application; never committed |
| Deployment override | Backend Deployment temporarily set to `task-board-backend:m6-local`; rollout succeeded |
| Metrics phase | `task-board-backend` target was up; PromQL and Grafana panel queries returned application data |
| Restore | Git-tracked `sha-ac589686fc59ccfa1cbd1dbcde8e06a8acee7a35` image restored; rollout succeeded; self-heal restored true |
| Final state | `Synced`/`Healthy` at `7bbcf94`; backend/frontend `1/1`; PVC `Bound` 1Gi; final CRUD smoke passed |

The local tag was never committed to `helm/task-board/values.yaml`, and the
temporary `selfHeal: false` patch was not committed. The final application state
therefore uses the M5-published image, which predates the M6 `/metrics` endpoint.

**Important consequence.** After the final restore, `up{job="task-board-backend"}`
returned 0; the dashboard's mapping turns 0 into `DOWN`. Request and latency
panels depend on `/metrics` and only have local-image data; CPU and memory come
from cAdvisor. This is expected until the M6 image is published, committed by
the bot, and synced by Argo CD. The application is healthy, but the metrics
target is intentionally down.

## 6. Observability install evidence

A server dry-run preceded creation; the namespace was then applied:

```bash
kubectl apply --dry-run=server -f observability/namespace.yaml
kubectl apply -f observability/namespace.yaml
```

A local Grafana admin Secret named `grafana-admin` was created from a generated
password. The password was never printed, pasted into this record, or committed;
Grafana reads it through `admin.existingSecret`.

Both releases were installed with the pinned values and `--wait --timeout 10m`:

```bash
helm upgrade --install prometheus prometheus-community/prometheus \
  --version 31.0.2 --namespace observability \
  -f observability/prometheus/values.yaml --wait --timeout 10m

helm upgrade --install grafana \
  oci://ghcr.io/grafana-community/helm-charts/grafana \
  --version 14.8.0 --namespace observability \
  -f observability/grafana/values.yaml --wait --timeout 10m
```

Both commands succeeded and deployed release revision 1.

| Release | Chart | App version | Revision | Status |
|---|---|---|---|---|
| `prometheus` | `prometheus-31.0.2` | `v3.16.0` | 1 | deployed |
| `grafana` | `grafana-14.8.0` | `13.4.0` | 1 | deployed |

| Pod | Ready | Restarts |
|---|---|---|
| `prometheus-server` | 2/2 | 0 |
| `prometheus-kube-state-metrics` | 1/1 | 0 |
| `prometheus-prometheus-node-exporter` | 1/1 | 0 |
| `grafana` | 2/2 | 0 |

`kubectl -n observability get pvc` returned no resources. No Alertmanager,
Pushgateway, or observability PVC was present. Chart rendering also produced
zero Alertmanager/Pushgateway occurrences in the Prometheus render and zero PVCs
in either render (section 11).

## 7. Prometheus evidence

Prometheus was reached only through port-forward:

```bash
kubectl -n observability port-forward svc/prometheus-server 9090:80
curl -fsS http://127.0.0.1:9090/-/healthy
curl -fsS http://127.0.0.1:9090/-/ready
```

`GET /-/healthy` returned 200 `Prometheus Server is Healthy.`; `GET /-/ready`
returned 200 `Prometheus Server is Ready.`

During the local-image phase, the target list was 9 jobs:
`kubernetes-api-servers`, `kubernetes-nodes-cadvisor`, `kubernetes-nodes`, four
`kubernetes-service-endpoints` targets, `prometheus`, and `task-board-backend`
(the last was up during that phase). At the final check after restoring the
pre-M6 image, the API reported 9 active targets: 8 up and 1 down;
`task-board-backend` was down with `server returned HTTP status 404 Not Found`.
Its static job scrapes `task-board-backend.task-board.svc.cluster.local:8000/metrics`
every 15 seconds; the chart defaults supplied the cluster and self targets.

Point-in-time PromQL results after traffic during the local-image phase:

| Observation | Value |
|---|---|
| `up{job="task-board-backend"}` | 1 |
| `sum(rate(http_requests_total{job="task-board-backend"}[5m]))` | 1.7054625 |
| p95 latency | 0.095 |
| 4xx request rate | 0.2836214 |
| 5xx request rate | No series returned; dashboard `or vector(0)` renders 0 |
| Ready replicas, backend / frontend | 1 each |
| Pod restarts over 1h | 0 |
| Pod CPU | 0.0262792 cores |
| Pod memory | 181096448 bytes |
| Observability memory | 545062912 bytes |
| Observability CPU | 0.0841733 cores |

These are point values, not benchmarks; application values were collected while
the local image served `/metrics`. After restore, `up` became 0.

Bounded traffic was generated through the frontend port-forward on host port
18080:

```bash
./scripts/generate-traffic.sh http://127.0.0.1:18080/api 60 0.5
# iterations=86 created=86 deleted=86 request_errors=0 cleanup_leftovers=0
```

The script exited 0, created and deleted 86 tasks, recorded no request errors,
and left no tasks behind. The observed 4xx rate is real request data; no server
fault was induced.

A separate Grafana `/api/ds/query` for the request-rate panel returned one frame
with value `2.0239588888888886`; it is separate from the PromQL value above and
not directly comparable.

## 8. Grafana evidence

Grafana was reached only through port-forward:

```bash
kubectl -n observability port-forward svc/grafana 3000:80
curl -fsS http://127.0.0.1:3000/api/health
```

`GET /api/health` returned 200 with version `13.4.0` and commit
`e360c799eda31299e1a21c9c4054af28750ded35`.

| Item | Observed value |
|---|---|
| Datasource name | `Prometheus` |
| Datasource type / UID | `prometheus` / `prometheus` |
| Datasource URL | `http://prometheus-server.observability.svc.cluster.local:80` |
| Datasource API | Returned 200 |
| Dashboard UID / title | `task-board` / `Task Board — Application and Cluster` |
| Panels | 8 |
| Dashboard API | Returned 200 |

The dashboard is provisioned from the `task-board-dashboard` ConfigMap generated
by `observability/grafana/dashboards/kustomization.yaml`. The sidecar logged
`Writing /tmp/dashboards/task-board.json (ascii)`, and the reload request after
applying the ConfigMap returned 200 `Dashboards config reloaded`.

Per-panel query checks through the Grafana API produced:

| Panel | API query result |
|---|---|
| Request rate by handler and method | 6 frames with non-zero values |
| p95 latency by handler | 3 frames; value 0.095 |
| 5xx error ratio | 1 frame; value 0 |
| Ready replicas (task-board) | 1 frame; value 2 after the stat fix |
| Scrape target | 1 frame; value 1 after the stat fix |
| Pod restarts (last 1h) | 4 frames; value 0 |
| Pod CPU usage | 4 frames with non-zero values |
| Pod memory working set | 4 frames with non-zero values |

The two stat panels were made single-valued for the checked expressions:

```text
max(up{job="task-board-backend"}) or vector(0)
# one frame; 1 during validation, 0 after the pre-M6 image restore
sum(kube_deployment_status_replicas_ready{namespace="task-board",deployment=~"task-board-.*"})
# one frame; 2 during validation (backend and frontend)
```

The 5xx panel uses `or vector(0)` so a missing `5xx` series displays 0; that is
rendering behavior, not an observed 5xx. Panel checks are API results, not a
browser screenshot or visual inspection.

## 9. FR-08 acceptance mapping

| FR-08 acceptance point | Observed evidence | Result |
|---|---|---|
| Prometheus is healthy. | `/-/healthy` and `/-/ready` both returned 200 with the expected healthy/ready bodies. | Pass |
| Prometheus scrapes configured targets. | 9 active targets observed: 8 up and 1 down. All cluster and self targets were up; `task-board-backend` was up during the local-image phase and is 0 after the pre-M6 image restore. | Pass locally, with the pending post-merge target caveat |
| Grafana is accessible locally. | `GET /api/health` returned 200 on version 13.4.0 through port-forward; no ingress or TLS was created. | Pass |
| At least one useful dashboard is provided. | Dashboard UID `task-board` has 8 application and workload panels; the dashboard API returned 200 and the sidecar loaded it from the ConfigMap. | Pass |
| Dashboard panels show real collected data, not fabricated values. | After 86 traffic iterations: request rate 6 non-zero frames, p95 3 frames at 0.095, CPU and memory 4 non-zero frames each, ready replicas 2, restarts 0. The 5xx panel rendered 0 with no `5xx` series; the target stat was 1 during the local-image phase. | Pass for the local-image validation phase; post-merge data pending |
| Grafana displays real metrics from the running project. | Grafana API panel queries and `/api/ds/query` returned values sourced from the running Prometheus and backend during the local-image phase. The final local state has the application target DOWN because the Git-tracked image predates M6. | Pass locally; post-merge confirmation pending |

The local M6 exit is evidenced by real Grafana data during validation. It is not
claimed as a post-merge or steady-state pass until the published metrics image is
running and the target is up again.

## 10. Resource and health evidence

| Measurement | Observed value |
|---|---|
| Minikube container memory during validation | 2.712GiB / 4GiB (67.8%) |
| Minikube container memory after app image restore | 2.186GiB / 4GiB (54.64%) |
| Node allocated requests | 1290m CPU / 1244Mi memory |
| Node allocated limits | 2200m CPU / 2332Mi memory |
| `OOMKilling` events | None observed |
| Observability pod restarts / PVCs | 0 for all four pods / None |
| Final Argo, workloads, PVC | `Synced`/`Healthy` at `7bbcf94` observed `2026-12-09T20:26:30Z`; backend/frontend `1/1` on `sha-ac589686…`; `data-task-board-postgresql-0` `Bound` 1Gi |
| Final CRUD smoke | Passed; task `9a75e2c5-08fd-4aed-b09d-b9866871044d` created and deleted |

The memory figures are host-container measurements from `docker stats`, not
Kubernetes Metrics API values. The node request/limit totals include the M6
observability stack and the existing application and Argo CD workloads. CPU
limits exceed the two CPUs on the single node by design (burst ceilings, not
reservations). No OOM kill or observability restart was observed.

## 11. Static and local checks

| Check | Command | Result |
|---|---|---|
| Workflow lint | `make ci-lint` | Exit 0; actionlint 1.7.12 |
| Filesystem scan | `make scan-fs` | Exit 0; Trivy 0.77.0 vuln/secret/misconfig, HIGH/CRITICAL, ignore-unfixed; 0 findings |
| Local image scan | Trivy image scan of `task-board-backend:m6-local` | Exit 0; 0 findings |
| Namespace dry-run | `kubectl apply --dry-run=server -f observability/namespace.yaml` | Succeeded before the namespace was created |
| Dashboard dry-run | `kubectl apply --dry-run=server -k observability/grafana/dashboards` | `unchanged` |
| Prometheus chart render | `helm template` with `--kube-version 1.37.0` | Succeeded; includes the static `task-board-backend` job; 0 Alertmanager/Pushgateway occurrences; 0 PVCs |
| Grafana chart render | `helm template` with `--kube-version 1.37.0` | Succeeded; 0 PVCs |
| Whitespace | `git diff --check` | Passed |

The chart renders were the pre-install compatibility check for Kubernetes
v1.37.0. No chart pin was changed during validation.

## 12. Constraints and security

| Constraint | Evidence |
|---|---|
| No secrets in Git, logs, or captured output | The Grafana admin password was generated locally and never printed or committed; no Secret value, token, kubeconfig, or password appears in this record. |
| Local-only Grafana credential | Secret `grafana-admin` exists only in the local `observability` namespace; Grafana uses `admin.existingSecret`. |
| No ingress or TLS | Services were reached through `kubectl port-forward`; the Grafana Service is `ClusterIP`; no ingress or certificate resource was created. |
| No paid resource | Minikube, public chart/image registries, and local port-forward only. |
| No branch-protection or required-check change | The branch diff contains no `.github/` changes and no required-check or ruleset change was made by this work. |
| No application PVC deletion | `data-task-board-postgresql-0` remained `Bound` at 1Gi; no PVC was deleted. |
| No local image tag committed | `task-board-backend:m6-local` was used only for the live validation override; `helm/task-board/values.yaml` was restored to the Git-tracked tag. |
| No committed self-heal override | The live `selfHeal: false` patch was temporary; the final Application had self-heal true. |
| No Task Board chart or Argo CD Application change | The branch diff contains no `helm/` or `argocd/` changes. |
| No alerting stack | Alertmanager and Pushgateway are disabled; no alert delivery or alert rules are claimed. |
| No observability persistence | Prometheus uses `emptyDir` with 24h retention; Grafana persistence is disabled; no observability PVC exists. |

## 13. Known limitations and caveats

- **Pre-merge image path.** The validating backend image is local, not published.
  The final live Deployment was restored to the Git-tracked M5 image, which does
  not expose `/metrics`.
- **Final application target DOWN.** `up{job="task-board-backend"}` is 0 after
  the restore; the dashboard's value mapping turns 0 into `DOWN`. This is
  expected until the post-merge image is published and synced.
- **Post-merge evidence is absent.** No M6 PR, PR checks, merge commit, Build and
  Publish run, bot commit, or Argo sync of an M6 image is claimed.
- **`kubectl top` unavailable.** The Metrics API was not available; memory and
  CPU evidence comes from `docker stats` and Prometheus cAdvisor metrics.
- **Metrics history is ephemeral.** Prometheus uses `emptyDir` with a 1Gi size
  limit and 24h retention; Grafana has no persistence. History is lost on pod
  restart, and no long-term retention is claimed.
- **No screenshots.** Dashboard evidence is from Grafana API queries and sidecar
  logs, not a captured browser view; visual layout and rendering were not
  independently verified.
- **5xx zero is not a failure injection.** The `5xx` panel rendered 0 because no
  `5xx` series existed and the query uses `or vector(0)`; no database outage or
  server failure was induced.
- **Port-forward and non-HA.** Prometheus and Grafana are single-instance local
  services with port-forward access; no ingress, TLS, HA, SSO, remote write, or
  production hardening is claimed.
- **Point-in-time values.** Traffic, resource, and PromQL values are single
  observations during validation, not benchmarks or guarantees.

## 14. Follow-ups and definition of done

Completed locally:

- [x] `prometheus-fastapi-instrumentator` is locked at 8.1.1 with
  `prometheus-client` 0.26.0; `uv lock --check` and `uv sync --frozen` pass.
- [x] Root `/metrics` excludes `/metrics`, `/api/health/live`, and
  `/api/health/ready`, with in-progress tracking enabled; 18 pytest tests and
  ruff pass; the endpoint returns 200 with the expected families.
- [x] The local image `task-board-backend:m6-local` builds, loads into Minikube,
  and scans with 0 HIGH/CRITICAL findings.
- [x] Prometheus 31.0.2 and Grafana 14.8.0 are installed at revision 1 with all
  four pods Ready and 0 restarts; no Alertmanager, Pushgateway, or PVC exists.
- [x] Prometheus health and readiness return 200; cluster targets are up and the
  application target was up during the local-image phase.
- [x] The traffic run completed 86 iterations, created and deleted 86 tasks,
  recorded no request errors, left no cleanup leftovers, and exited 0.
- [x] Grafana health, datasource, and dashboard APIs return 200; panel checks
  returned real request-rate, p95, CPU, memory, replica, and restart data; the
  5xx stat and target stat render 0/1 as expected for the validation phase.
- [x] The local image and self-heal override were removed; final Argo state is
  `Synced`/`Healthy` at `7bbcf94` with both workloads `1/1`, PVC `Bound`, and a
  passing final CRUD smoke.
- [x] No OOMKilling event or observability pod restart was observed.
- [x] `make ci-lint`, `make scan-fs`, the server dry-runs, both chart renders,
  and `git diff --check` pass.
- [x] No secret, paid resource, ingress/TLS, app PVC deletion, required-check
  change, or Task Board chart/Argo change was introduced.

Post-merge, pending:

- [ ] Open the M6 pull request and run the eight required checks. No PR or check
  run exists yet.
- [ ] Merge the PR and record the merge commit. No merge SHA is claimed.
- [ ] Build and publish the backend image containing the M6 `/metrics` endpoint;
  record the Build and Publish run and published image tag.
- [ ] Observe the bot commit updating `helm/task-board/values.yaml` and Argo CD
  syncing the new image; record the revision and rollout.
- [ ] Confirm `up{job="task-board-backend"}` is 1 and re-run the dashboard panel
  checks against the published image; record real post-merge request, latency,
  CPU, and memory data and capture a screenshot if required.
- [ ] Delete the `m6/observability` branch after merge.

## 15. References

| Reference | Location |
|---|---|
| M6 plan and monitoring guide | [milestone-6-plan.md](milestone-6-plan.md), [monitoring.md](monitoring.md) |
| M5 validation record and post-merge loop | [m5-validation.md](m5-validation.md) |
| Prometheus values | [observability/prometheus/values.yaml](../observability/prometheus/values.yaml) |
| Grafana values and datasource | [observability/grafana/values.yaml](../observability/grafana/values.yaml) |
| Dashboard definition and ConfigMap generator | [task-board.json](../observability/grafana/dashboards/task-board.json), [kustomization.yaml](../observability/grafana/dashboards/kustomization.yaml) |
| Traffic generator | [scripts/generate-traffic.sh](../scripts/generate-traffic.sh) |
| Backend instrumentation and metrics tests | [main.py](../application/backend/app/main.py), [test_metrics.py](../application/backend/tests/test_metrics.py) |
| Prometheus chart | `prometheus-community/prometheus` 31.0.2, app `v3.16.0` |
| Grafana chart | `oci://ghcr.io/grafana-community/helm-charts/grafana` 14.8.0, app `13.4.0`, digest `sha256:051ca58cc9fd1c3d6c431b9baa6e460fc254caec2dba46855bc1cc205327f068` |
