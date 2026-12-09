# Security Policy

This document is the security policy for the Milestone 3 delivery pipeline. It
defines what blocks a pull request or image publish, how exceptions are handled,
and what the scans do not prove.

## 1. Scope

Trivy scans three layers:

| Layer | Where | Command |
|---|---|---|
| Repository | `security-scan.yaml` on PRs, `main`, weekly, and manual runs | `trivy fs` |
| Pull-request images | `ci.yaml` `docker-build-scan` on amd64 | `trivy image` |
| Publish images | `build-publish.yaml` per native amd64/arm64 image | `trivy image` |

The filesystem scan covers source, `uv.lock`, `package-lock.json`, Dockerfiles,
Compose, and repository configuration. Images are scanned after they are built
and before any per-platform tag is pushed.

## 2. Blocking threshold

The gate is:

- `HIGH` and `CRITICAL` vulnerabilities;
- fixable findings only (`--ignore-unfixed`);
- `exit-code: 1` for the blocking table scan;
- secrets and misconfigurations at the same severity threshold.

A finding that meets the policy fails the job. Pull requests cannot merge while
a required scan is failing, and a failing image scan stops the publish before
anything reaches GHCR for that platform.

`--ignore-unfixed` is an explicit policy choice, not a claim that unfixed
findings are harmless. It keeps the gate actionable: the pipeline blocks on
findings that have an available fix rather than on findings the project cannot
remediate. Unfixed findings still appear in the non-blocking SARIF report when
they match the severity filter.

## 3. Secret scanning

Any detected secret is treated as a release blocker.

- `.env.example` files contain demo placeholders and are not secrets.
- The repository must never contain real credentials, tokens, kubeconfigs, or
  private keys.
- If a scanner reports a false positive, add a narrowly scoped exception with a
  comment explaining what the value is, why it is not a secret, who owns the
  exception, and when it should be reviewed.
- Never disable secret scanning to make a run pass.

## 4. Misconfiguration scanning

Trivy's misconfiguration checks cover Dockerfiles, Compose, and repository
configuration. `HIGH` and `CRITICAL` findings block the pipeline. Prefer fixing
the configuration:

- run containers as non-root where practical;
- avoid privileged mode and unnecessary capabilities;
- keep base images pinned and refreshed;
- avoid secrets in environment defaults or build arguments.

If a finding cannot be fixed in M3, use the exception process in section 6.

## 5. Image scanning and base-image updates

Both runtime images are scanned for both architectures before publish:

- `backend` runs on Debian bookworm;
- `frontend` runs on Alpine.

During M3 validation, the pinned base images still contained fixable `HIGH`
CVEs in distribution packages. The runtime Dockerfiles therefore apply the
distribution's security updates at build time:

```dockerfile
# backend runtime
RUN apt-get update \
    && apt-get -y upgrade \
    && rm -rf /var/lib/apt/lists/*
```

```dockerfile
# frontend runtime
USER root
RUN apk upgrade --no-cache
```

After the update layers were added, the local amd64 scans of both images
reported zero fixable `HIGH`/`CRITICAL` findings. This is build-time patching,
not a blanket ignore.

The first trusted `main` publish repeated the image scans natively on amd64 and
arm64 runners; all four publish jobs passed their gate before pushing. See
[m3-validation.md](m3-validation.md) for the run evidence.

Trade-off: package versions inside the image can drift between builds even
though the base image tag is pinned. Every build is re-scanned, and base images
must still be refreshed deliberately. A clean scan means the scanner found no
matching fixable findings at that moment; it does not mean the image is
vulnerability-free.

## 6. Exceptions

Prefer fixing a finding. If an exception is unavoidable:

1. Add a scoped entry to `.trivyignore` (or `.trivyignore.yaml`) for the exact
   vulnerability or check.
2. Include a comment with the reason, owner, and review date.
3. Keep the scope as narrow as possible: one CVE, one package, or one check.
4. Record the exception in the milestone or implementation notes.
5. Re-check it at the review date and remove it when the fix is available.

Blanket ignores, severity-wide ignores, and comments without an owner/date are
not acceptable. Do not add an exception merely to make a first CI run green.

## 7. SARIF and code scanning

`security-scan.yaml` runs the filesystem scan twice:

- a blocking table scan for the release gate;
- a SARIF scan with `exit-code: 0` for GitHub code scanning.

SARIF is uploaded for pushes and same-repository pull requests. Fork pull
requests receive a read-only token, so they skip the upload and keep the SARIF
file as the `trivy-fs-results` workflow artifact. The blocking table scan still
runs for every pull request.

The `trivy-fs` category is fixed so re-runs replace earlier results instead of
creating duplicates.

## 8. Local reproduction

```bash
# Filesystem, secret, and misconfiguration scan with the CI policy
make scan-fs

# Workflow syntax and expressions
make ci-lint

# Compose configuration
docker compose -f docker/compose.yaml config --quiet
```

Image scans:

```bash
docker buildx build --platform linux/amd64 --load \
  -t task-board-backend:local application/backend
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0 image \
  --severity HIGH,CRITICAL --ignore-unfixed task-board-backend:local

docker buildx build --platform linux/amd64 --load \
  -t task-board-frontend:local application/frontend
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0 image \
  --severity HIGH,CRITICAL --ignore-unfixed task-board-frontend:local
```

Local validation covers amd64. The arm64 images are built and scanned natively
on `ubuntu-24.04-arm` during `build-publish.yaml`.

## 9. Credentials

M3 and M4 require no repository secrets. The workflows use the built-in
`GITHUB_TOKEN` with least-privilege permissions:

- PR workflows request `contents: read` only;
- `security-scan.yaml` adds `security-events: write` for SARIF upload;
- `publish` and `merge` add `packages: write` for GHCR;
- `update-gitops` adds `contents: write` only for the guarded values commit.

The optional M5 GitOps push adds one repository-scoped write deploy key, stored
as the Actions secret `GITOPS_DEPLOY_KEY` and listed in the ruleset bypass.
Do not add Docker Hub, GHCR, cloud, or account-wide SSH credentials. Do not
print tokens or environment files in logs. The demo database credentials are
local-only defaults, not production secrets.

## 10. Limitations

- A passing scan does not make an image or repository vulnerability-free.
- The vulnerability database changes over time; a previously clean image can
  become failing when a new CVE is disclosed.
- `--ignore-unfixed` intentionally leaves some findings out of the blocking
  gate.
- Secret and misconfiguration scanners are pattern-based and can miss issues or
  report false positives.
- Local scans cover amd64 only unless an arm64 host or emulation is used; the
  publish workflow scans each architecture natively.
- This policy covers application and delivery artifacts, not the security of
  the developer host, GitHub account, or Minikube cluster.

## 11. Review cadence

- Triage the weekly `security-scan.yaml` result.
- Review open `.trivyignore` exceptions at their recorded dates.
- Refresh pinned base images when a new patch release is available.
- Re-run the image scans after any Dockerfile, dependency, or base-image change.
- Keep the Trivy action and scanner versions pinned and review upgrades
  deliberately.
