# M3 Validation Record

Status: **complete — validated end-to-end** (2026-12-09)

This record captures the evidence for Milestone 3: the GitHub Actions pull
request checks, the trusted `main` publish, the published multi-architecture
images, and the security results.

## 1. Change set

- Implementation branch: `m3/github-actions-ci`
- Pull request: [#1](https://github.com/vishruthmd/cloud-native-devsecops-platform/pull/1)
- Merge commit on `main`: `3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58`
- Workflows added: `ci.yaml`, `security-scan.yaml`, `build-publish.yaml`
- Runtime hardening: Debian and Alpine security updates applied in the backend
  and frontend runtime Dockerfiles
- Local tooling: `make ci-lint`, `make scan-fs`
- Documentation: CI/CD operations, security policy, architecture, README, setup
  guides, implementation plan, and the M3 execution plan

## 2. Local validation

All local checks ran on the amd64 Linux host. The local Buildx driver exposes
`linux/amd64`; arm64 is validated on the native GitHub runner.

| Check | Command | Result |
|---|---|---|
| Workflow syntax | `make ci-lint` | passed |
| Workflow YAML parse | PyYAML `safe_load` over `.github/workflows/*.yaml` | passed |
| Backend lint/format | `make lint` | passed |
| Backend tests | `make test` | 14 pytest tests passed |
| Frontend lint | `make lint` | passed |
| Frontend tests | `make test` | 4 Vitest tests passed |
| Frontend production build | `make frontend-build` | passed |
| Compose config | `docker compose -f docker/compose.yaml config --quiet` | passed |
| PostgreSQL 17.8 | `alembic upgrade head`, `alembic check`, readiness, smoke | passed |
| Filesystem scan | `make scan-fs` | 0 HIGH/CRITICAL, 0 secrets, 0 misconfigurations |
| Backend image build | `docker buildx build --platform linux/amd64 --load` | passed |
| Frontend image build | `docker buildx build --platform linux/amd64 --load` | passed |
| Backend image scan | Trivy v0.77.0, HIGH/CRITICAL, `--ignore-unfixed` | 0 fixable findings |
| Frontend image scan | Trivy v0.77.0, HIGH/CRITICAL, `--ignore-unfixed` | 0 fixable findings |
| Compose runtime | `make compose-up`, `make smoke`, `make compose-down` | passed |
| Runtime users | `id` inside both images | backend UID 10001, frontend UID 101 |

The initial image scans found fixable HIGH CVEs in the runtime base layers.
After adding the distribution security-update layers, both rebuilt images
reported zero fixable HIGH/CRITICAL findings.

## 3. Pull request validation

PR #1 at commit `534e9dc` was checked by:

| Workflow | Run | Result |
|---|---|---|
| CI | [48323307319](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48323307319) | success |
| Security Scan | [48323307350](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48323307350) | success |

CI jobs: `backend`, `backend-postgres`, `frontend`,
`docker-build-scan (backend)`, `docker-build-scan (frontend)`, and
`compose-config` all passed. Security Scan job `trivy-fs` passed, including the
blocking scan, SARIF generation, code-scanning upload, and artifact upload.

`build-publish.yaml` did not run on the PR. Neither PR workflow logged in to
GHCR or contained an image-push step. The PR was mergeable.

A second push at commit `b2614b3` repeated the same checks successfully:

- CI: [48324052469](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48324052469)
- Security Scan: [48324052573](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48324052573)

## 4. First trusted main publish

After PR #1 merged, `main` was at `3b6ba4b`. All three workflows passed:

| Workflow | Run | Result |
|---|---|---|
| CI | [48331015674](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48331015674) | success |
| Security Scan | [48331014869](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48331014869) | success |
| Build and Publish | [48331014817](https://github.com/vishruthmd/cloud-native-devsecops-platform/actions/runs/48331014817) | success |

Build and Publish jobs:

| Job | Result |
|---|---|
| Preflight | success (`chart_exists=false`) |
| Publish backend (amd64) | success |
| Publish backend (arm64) | success |
| Publish frontend (amd64) | success |
| Publish frontend (arm64) | success |
| Merge backend manifest | success |
| Merge frontend manifest | success |
| Update GitOps values | skipped (Helm chart absent in M3) |

CI's `docker-build-scan` job was skipped on the `main` push, as designed;
publishing owns image build and scan on `main`.

## 5. Published images

Both images are public and anonymously pullable. Tags are immutable
commit-based tags; no `latest` tag exists.

| Component | Final tag | Index digest | Platforms |
|---|---|---|---|
| Backend | `sha-3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58` | `sha256:74744ef65bd6c69490bc7464f3958ddefa8a28783bcf64b5725e14381b32acf3` | `linux/amd64`, `linux/arm64` |
| Frontend | `sha-3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58` | `sha256:3506520cd123495c6f1a6708324eaefcefb46a80cd6fad2dfadbf636872f55a6` | `linux/amd64`, `linux/arm64` |

Per-platform manifests:

| Component | Tag suffix | Manifest digest |
|---|---|---|
| Backend | `sha-3b6ba4b…-amd64` | `sha256:0ad233e3bd578a08e194589491193e1cb5d889942240a82504670ad060dd2a08` |
| Backend | `sha-3b6ba4b…-arm64` | `sha256:ac19f56ff83a2a5c08fd988ad489266a9342c1d904de075fd654fee8b9c0297c` |
| Frontend | `sha-3b6ba4b…-amd64` | `sha256:3c249e700407f4cbc64ee832e1e9cf11c8018a94e4a5bf532e3c0b28ad6833cb` |
| Frontend | `sha-3b6ba4b…-arm64` | `sha256:2d4c388eedfadfdf2ff6170179fadcae5d56c484688f0bbe2ea4f20f8b83c2d0` |

OCI labels on both images carry:

- `org.opencontainers.image.source=https://github.com/vishruthmd/cloud-native-devsecops-platform`
- `org.opencontainers.image.revision=3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58`
- `org.opencontainers.image.version=0.1.0`

Anonymous verification (empty Docker configuration, no GHCR login):

```bash
DOCKER_CONFIG=/tmp/empty \
  docker buildx imagetools inspect \
  ghcr.io/vishruthmd/cloud-native-devsecops-platform/backend:sha-3b6ba4bc2aa02587377dfa8ee91fb61e84c3ed58
```

The command succeeded for both components. The GitHub package pages show both
packages as **Public**.

## 6. Security evidence

- Filesystem/secret/misconfiguration scan: 0 HIGH/CRITICAL findings.
- Trivy image scans passed on all four native platform publish jobs before each
  push.
- The image scans blocked on fixable HIGH/CRITICAL findings only; no exception
  entries were required.
- SARIF upload succeeded on the pull request and on `main`.
- The full policy and exception process are in [security.md](security.md).

## 7. GitOps state

`update-gitops` was skipped because `helm/task-board/values.yaml` does not exist
yet. The job is implemented and will activate in M4 when the Helm chart lands.
It expects `.backend.image.tag` and `.frontend.image.tag` in that values file.

## 8. Remaining follow-ups

- Branch protection — complete: applied to `main` on 2026-12-09. `main` is
  protected, and the seven required checks documented in
  [ci-cd.md](ci-cd.md#6-required-checks-and-branch-protection) are registered
  with enforcement level `everyone`.
- The optional failed-check demonstration (Demo A) has not been performed.
- M4 is next: install Minikube, author the Helm chart, deploy the published
  images, and activate the guarded GitOps update.

Related: [M3 execution plan](milestone-3-plan.md), [CI/CD operations](ci-cd.md),
[security policy](security.md), and the [implementation plan](implementation-plan.md).
