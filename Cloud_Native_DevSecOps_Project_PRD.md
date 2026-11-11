# Project Proposal & Product Requirements Document (PRD)
# Cloud-Native DevSecOps Delivery Platform

**Document type:** Project proposal, product requirements, and implementation brief for a coding agent  
**Project status:** Proposed — ready for repository inspection and implementation planning  
**Primary constraint:** No paid cloud infrastructure or paid subscriptions  
**Target environments:** Linux (including Linux Mint) and macOS  
**Primary Kubernetes environment:** Minikube

---

## 1. Executive summary

Build an end-to-end Cloud-Native DevSecOps Delivery Platform that demonstrates how a software application moves from a developer's code change to a tested, security-scanned, containerized, deployed, and monitored workload.

The project has two deliverables:

1. **A small but functional application** consisting of a React frontend, a Python FastAPI service, and PostgreSQL.
2. **The DevOps platform around that application**, including automated CI, container image publishing, local Kubernetes deployment, GitOps-based continuous delivery, security scanning, and observability.

The project must be usable on both Linux and macOS. The default environment will use Docker and Minikube, with Helm for packaging Kubernetes resources and Argo CD for GitOps deployment.

The project is intended for a college DevOps course and should also be credible as a portfolio project. It should favor widely adopted, recognizable technologies over niche tools, while remaining achievable without a paid cloud account.

**The main learning outcome is to demonstrate a complete, reproducible software delivery lifecycle—not to build a complex business application.**

---

## 2. Problem statement

A software application is not production-ready merely because it runs on a developer's laptop. Teams need repeatable ways to:

- validate code changes;
- build consistent application artifacts;
- identify known security vulnerabilities;
- store and version container images;
- deploy applications consistently;
- keep deployed environments aligned with reviewed configuration;
- detect failures and understand application health.

This project demonstrates those practices using a local Kubernetes environment and free GitHub capabilities. It should make the relationship between CI, containerization, registries, Kubernetes, GitOps, security, and monitoring visible and demonstrable.

---

## 3. Goals and non-goals

### 3.1 Goals

- Build a working three-tier demo application.
- Containerize the frontend and backend with Docker.
- Run automated tests and builds through GitHub Actions.
- Scan source files and container images with Trivy.
- Publish versioned images to GitHub Container Registry (GHCR).
- Deploy the application to a local Kubernetes cluster managed by Minikube.
- Package application resources with Helm.
- Use Argo CD to deploy from Git and detect configuration drift.
- Monitor cluster and application metrics using Prometheus and Grafana.
- Support setup on Linux and macOS with documented, reproducible commands.
- Keep the default workflow free of paid cloud infrastructure.
- Provide clear documentation, diagrams, and demo scenarios suitable for course evaluation.

### 3.2 Non-goals for the first release

Do not make these prerequisites for the initial working platform:

- AWS EKS, EC2, load balancers, NAT gateways, or other billable cloud infrastructure.
- A production-grade, highly available multi-cluster environment.
- A complex frontend or elaborate business domain.
- A separate Jenkins server.
- A service mesh.
- A large collection of niche DevOps tools.
- Distributed tracing, policy engines, progressive delivery, or advanced secret-management systems before the core workflow works.
- Automatic creation of paid cloud resources.

Optional extensions may be documented after the core acceptance criteria are met.

---

## 4. Target users and use cases

### Primary user

A student/developer building and demonstrating a DevOps course project.

### Secondary users

- A course evaluator who wants to inspect the architecture and see the pipeline working.
- A teammate using a different operating system.
- A recruiter or engineer reviewing the repository as a portfolio project.

### Key use cases

1. A developer clones the repository and starts the application locally.
2. A developer opens a pull request and sees automated tests and security checks run.
3. A merge to the default branch creates and publishes versioned Docker images.
4. Argo CD notices a Git change to the deployment configuration and synchronizes the cluster.
5. A developer changes a deployment value in Git and observes Argo CD reconcile the cluster.
6. A developer opens Grafana and inspects application and Kubernetes metrics.
7. A developer intentionally breaks a Pod or deploys a bad version and demonstrates Kubernetes recovery or a documented rollback.

---

## 5. Proposed technology stack

Use stable, supported releases. Before pinning versions, the coding agent must check the official documentation and choose mutually compatible versions. Avoid floating `latest` tags in committed configuration.

| Layer | Selected technology | Responsibility |
|---|---|---|
| Frontend | React + Vite + TypeScript | Demo user interface |
| Backend | Python + FastAPI | REST API and business logic |
| Python package manager | uv | Fast dependency resolution, virtual environments, and reproducible lockfile-based installs |
| Database | PostgreSQL | Persistent application data |
| Source control | Git + GitHub | Source and deployment configuration |
| CI | GitHub Actions | Tests, builds, scans, and image publishing |
| Containerization | Docker | Build and run application containers |
| Registry | GitHub Container Registry (GHCR) | Store versioned container images |
| Local Kubernetes | Minikube | Run a local Kubernetes cluster |
| Kubernetes CLI | kubectl | Inspect and operate the cluster |
| Application packaging | Helm | Parameterized Kubernetes resources |
| Continuous delivery | Argo CD | GitOps reconciliation and deployment |
| IaC | Terraform | Optional, meaningful infrastructure module; not required to run the default local platform |
| Security scanning | Trivy | Scan source/dependencies and container images |
| Metrics | Prometheus | Collect metrics |
| Dashboards | Grafana | Visualize metrics and cluster health |
| Local development | Docker Compose | Run application dependencies locally |
| Optional logs | Grafana Loki | Centralized logs, after core monitoring works |

### 5.1 Python dependency management with uv

The backend must use **uv** for Python project and dependency management.

- Keep project metadata and dependency declarations in `application/backend/pyproject.toml`.
- Commit `application/backend/uv.lock`.
- Use `uv sync --frozen` in CI and Docker builds so the lockfile is respected.
- Use `uv run` for local development and project commands where appropriate.
- Document the supported Python version in `pyproject.toml` and the setup guide.
- Do not maintain a parallel `requirements.txt` workflow unless a specific deployment tool requires an exported requirements file.

### 5.2 Why these choices

- **GitHub Actions:** Native GitHub integration; avoids maintaining a separate Jenkins server. Public-repository usage and free-tier limits must be checked against current GitHub policy.
- **Docker:** Widely adopted container build and runtime tooling.
- **Minikube:** Cross-platform local Kubernetes environment with useful addons and a familiar Kubernetes workflow.
- **Helm:** Common Kubernetes packaging tool; keeps manifests configurable and reusable.
- **Argo CD:** Widely used GitOps controller that continuously compares Git-declared desired state with the cluster.
- **Terraform:** Mainstream Infrastructure as Code tool. Keep it only where it manages a genuine infrastructure concern; do not force it into the local Kubernetes deployment path.
- **Trivy:** Practical security scanning for source files, dependencies, configuration, and container images.
- **Prometheus + Grafana:** Established open-source monitoring and visualization tools.

### 5.3 Terraform scope decision

The default project must not need AWS or another paid cloud account. Terraform is therefore **not a mandatory dependency of the local deployment path**.

The coding agent should inspect whether there is a meaningful, cost-free infrastructure resource to manage. If there is, add a clearly isolated Terraform module with safe defaults. Otherwise:

- keep Terraform as a documented optional extension or separate example;
- do not create artificial resources just to claim Terraform usage;
- do not use Terraform to duplicate resources already managed naturally by Helm/Argo CD;
- never run a cloud `apply` as part of setup, CI, or the default workflow.

A future AWS example may be documented separately, but it must be opt-in and clearly warn that AWS resources can incur charges.

---

## 6. Application requirements

The application exists to provide a real workload for the DevOps platform. Keep the product domain simple. The backend is Python + FastAPI and its dependencies are managed with uv.

### 6.1 Suggested application: DevOps Task Board

Build a small task-management application with:

- a React UI;
- a Python FastAPI REST API;
- PostgreSQL persistence.

Use PostgreSQL for persistence with a documented schema and migrations. A task should contain:

- `id`
- `title`
- `description` (optional)
- `status` (for example: `todo`, `in-progress`, `done`)
- `createdAt`
- `updatedAt`

### 6.2 Required functionality

- List tasks.
- Create a task.
- Update a task's title, description, or status.
- Delete a task.
- Display useful loading and error states.
- Display API/backend health status.
- Persist tasks in PostgreSQL.

### 6.3 API requirements

Provide REST endpoints similar to:

| Method | Endpoint | Purpose |
|---|---|---|
| GET | `/api/health` | Health and dependency status |
| GET | `/api/tasks` | List tasks |
| POST | `/api/tasks` | Create task |
| GET | `/api/tasks/:id` | Fetch one task |
| PATCH | `/api/tasks/:id` | Update task |
| DELETE | `/api/tasks/:id` | Delete task |

Use FastAPI with Pydantic request/response models, appropriate HTTP status codes, and input validation. Keep API errors consistent and do not expose stack traces or secrets to the browser. Use FastAPI's generated OpenAPI documentation for the API.

### 6.4 Health endpoints

Provide separate endpoints where appropriate:

- **Liveness:** Is the API process alive?
- **Readiness:** Can the API serve traffic, including its required database dependency?
- **Application health:** A human-readable status for the demo UI.

Do not make liveness depend on PostgreSQL; a temporary database outage should not cause an endless restart loop. Readiness may check database connectivity.

### 6.5 Application quality

- Use TypeScript for the frontend and Python type hints for the backend.
- Use **uv** as the sole Python package and project manager; define backend dependencies in `pyproject.toml` and commit `uv.lock`.
- Use reproducible, lockfile-based dependency installation in local development, Docker builds, and CI (for example, `uv sync --frozen`).
- Do not mix pip, Poetry, Pipenv, or another Python package manager into the backend workflow unless explicitly approved.
- Include dependency lockfiles.
- Add unit/integration tests for important API behavior.
- Validate incoming request data.
- Use environment variables for configuration. Use `pyproject.toml` and `uv.lock` to make Python dependency installation reproducible.
- Include a sample `.env.example` with placeholders only.
- Never commit actual secrets or `.env` files.

---

## 7. System architecture and end-to-end workflow

### 7.1 CI and image publishing

```text
Developer
   |
   | Push / Pull Request
   v
GitHub Repository
   |
   v
GitHub Actions
   |
   +--> Install dependencies from lockfiles
   |
   +--> Lint and test
   |
   +--> Build frontend and backend
   |
   +--> Build Docker images
   |
   +--> Trivy scan
   |
   +--> Publish images to GHCR
        (trusted default-branch workflow only)
```

Requirements:

- Pull requests run validation, tests, builds, and appropriate security checks.
- Publishing must happen only from trusted events/branches.
- Use GitHub Actions permissions with least privilege.
- Use immutable image tags, preferably the full Git commit SHA.
- A human-readable release tag may also be added, but deployment should use an immutable tag.
- Do not use `latest` as the deployment's only image identifier.
- Do not expose registry credentials to untrusted pull-request workflows.
- For public repositories, use public images where suitable and follow current GHCR/GitHub policy.

### 7.2 GitOps deployment

```text
GitHub Actions
     |
     | Publish image
     v
GHCR
     |
     | New immutable image tag
     v
Git deployment configuration updated
     |
     v
Argo CD watches Git
     |
     | Detects desired-state change
     v
Minikube Kubernetes cluster
     |
     v
Helm-managed application resources
```

There must be a clear separation between:

- **Application source:** frontend and backend code.
- **Deployment source of truth:** Helm values and Argo CD application configuration.

For a student-sized repository, these may live in one Git repository under separate directories. A separate GitOps repository is optional, not required.

The image update workflow must avoid infinite CI loops. For example, a bot commit that changes only an image tag must not trigger another image build and publish cycle.

### 7.3 Runtime and monitoring

```text
                    Minikube
                       |
           +-----------+-----------+
           |           |           |
        Frontend     Backend     PostgreSQL
                       |
                /metrics endpoint
                       |
                   Prometheus
                       |
                    Grafana
```

Prometheus should scrape the application metrics endpoint and the available Kubernetes/node metrics sources. Grafana should include dashboards for:

- Pod readiness and restarts;
- CPU and memory usage;
- application request count and latency, if instrumented;
- API health and error rate, if instrumented.

Do not claim application-level metrics exist until the backend actually exposes them and Prometheus successfully scrapes them.

---

## 8. Platform and operating-system requirements

### 8.1 Supported developer environments

- Linux distributions supported by Minikube and Docker Engine, including Linux Mint.
- macOS on supported Intel and Apple Silicon hardware.

### 8.2 Container runtime

Use the Minikube Docker driver as the preferred path:

- **Linux:** Docker Engine.
- **macOS:** Docker Desktop with its Docker engine, subject to its current licensing terms. An alternative Docker-compatible runtime may be documented if it is tested and supported.

The setup guide must clearly distinguish OS-specific installation steps from shared project commands.

### 8.3 Cross-platform requirement

The same application code, Dockerfiles, Helm chart, Kubernetes resources, and Argo CD configuration should work on both platforms.

Only host setup, Docker runtime installation, and occasional filesystem/networking details should differ.

Do not put OS-specific paths or shell assumptions into the application or Kubernetes manifests. Prefer portable shell commands or provide separate Linux/macOS instructions where unavoidable.

### 8.4 Minikube expectations

- Use a documented, supported Minikube release.
- Start with a single-node cluster to conserve laptop resources.
- Document optional multi-node setup only as an extension.
- Use `kubectl` for cluster interaction.
- Use a documented method to expose the frontend/API to the host, such as port forwarding or a tested ingress configuration.
- Do not assume a cloud LoadBalancer implementation exists locally.
- Document how to enable any required addons.
- Include cleanup commands for the cluster and local resources.

---

## 9. Detailed functional requirements

### FR-01: Local application development

A developer must be able to start the frontend, FastAPI backend, and PostgreSQL locally using documented commands. Docker Compose should provide a repeatable local development path.

**Acceptance:** A clean checkout can start the application and perform task CRUD operations using the documented setup.

### FR-02: Container image builds

Frontend and backend must each have a Dockerfile.

**Acceptance:**
- Images build successfully.
- Images use sensible, supported base images.
- Multi-stage builds are used where appropriate.
- Runtime containers run as non-root where practical.
- Build context excludes unnecessary files.
- Image tags are traceable to source commits.

### FR-03: Automated CI

GitHub Actions must run on pull requests and pushes to the default branch.

**Acceptance:**
- Dependencies install reproducibly from lockfiles.
- Lint and tests run.
- Frontend and backend build.
- A failed required check fails the workflow.
- Workflows use pinned action versions and least-privilege permissions.

### FR-04: Security scanning

Trivy must scan application/container artifacts.

**Acceptance:**
- CI produces readable scan output.
- The team documents the severity threshold that blocks a release.
- Findings are not silently ignored.
- Any exception is documented with a reason and scope.
- Do not claim a scan makes an image vulnerability-free.

### FR-05: Image publishing

Successful trusted builds publish images to GHCR.

**Acceptance:**
- Frontend and backend images are published.
- Tags include an immutable commit identifier.
- The deployment configuration references the published image.
- Pull requests from untrusted contexts cannot publish images.

### FR-06: Kubernetes deployment

Deploy the application to Minikube through Helm.

**Acceptance:**
- Frontend and backend Deployments become Ready.
- Services route traffic correctly.
- PostgreSQL has a persistent volume claim if hosted in the cluster.
- Readiness and liveness probes are configured appropriately.
- Resource requests and limits are set.
- Configuration is externalized.
- The app can be reached from the host using documented commands.

### FR-07: GitOps continuous delivery

Argo CD must deploy the desired state from Git.

**Acceptance:**
- Argo CD reports the application and its resources.
- A committed deployment change is detected.
- The cluster synchronizes with Git.
- Manual drift is detected and can be reconciled.
- Rollback is demonstrated using a Git revert or a previously published image tag.

### FR-08: Monitoring

Prometheus and Grafana must be deployed locally.

**Acceptance:**
- Prometheus is healthy and scrapes configured targets.
- Grafana is accessible locally.
- At least one useful dashboard is provided.
- Dashboard panels show real collected data, not fabricated sample values.

### FR-09: Documentation and reproducibility

**Acceptance:**
- A new developer can follow the setup guide from a clean checkout.
- Linux and macOS prerequisites are clearly separated.
- The README includes architecture, component responsibilities, commands, troubleshooting, and cleanup.
- Important design decisions and known limitations are documented.

---

## 10. Non-functional requirements

### Cost

The default workflow must not create paid cloud infrastructure or require paid subscriptions.

- No AWS EKS/EC2, cloud load balancers, NAT gateways, or managed databases in the default setup.
- Use local Minikube and local open-source components.
- Use GitHub free-tier capabilities within current limits.
- Prefer a public repository and public GHCR images where appropriate.
- State clearly that GitHub quotas and policies can change.
- Do not promise unlimited free hosted CI or registry usage.

“Zero cost” means no planned paid cloud infrastructure or subscriptions. Local compute, power, disk usage, and applicable third-party usage policies still apply.

### Performance and resource use

- Keep the application lightweight.
- Start with a single-node Minikube cluster.
- Provide a minimal profile for laptops with limited RAM.
- Avoid starting every observability component unless needed.
- Document approximate resource requirements only after testing them.

### Security

- Never commit credentials, tokens, kubeconfigs, private keys, or real `.env` files.
- Use GitHub Actions least-privilege permissions.
- Avoid privileged containers unless essential and documented.
- Use non-root containers where practical.
- Use Kubernetes Secrets only as runtime configuration; explain that base64 encoding is not encryption.
- Do not expose Argo CD, Grafana, PostgreSQL, or other admin interfaces publicly.
- Use placeholder credentials for local demos and document their limitations.
- Pin action and image versions where practical.

### Maintainability

- Keep configuration readable and modular.
- Avoid duplicate Kubernetes manifests when Helm can provide a clear single source.
- Avoid unnecessary abstractions.
- Document why each tool exists.
- Prefer official, maintained projects and documentation.

---

## 11. Proposed repository structure

The coding agent may adjust this structure if a simpler layout is justified. Do not create empty directories or unnecessary abstractions.

```text
cloud-native-devsecops-platform/
├── application/
│   ├── frontend/
│   └── backend/
├── docker/
│   └── compose.yaml
├── .github/
│   └── workflows/
│       ├── ci.yaml
│       ├── security-scan.yaml
│       └── build-publish.yaml
├── helm/
│   └── task-board/
│       ├── Chart.yaml
│       ├── values.yaml
│       └── templates/
├── argocd/
│   └── applications/
├── observability/
│   ├── prometheus/
│   └── grafana/
├── terraform/                 # optional; only if a meaningful use is identified
├── docs/
│   ├── architecture.md
│   ├── setup-linux.md
│   ├── setup-macos.md
│   ├── ci-cd.md
│   ├── gitops.md
│   ├── monitoring.md
│   ├── security.md
│   └── troubleshooting.md
├── .gitignore
└── README.md
```

---

## 12. Implementation plan and milestones

Implement in small, verifiable milestones. Do not scaffold the entire platform before validating the basics.

### Milestone 0 — Repository and design inspection

- Inspect the current repository and existing files.
- Identify whether it is empty or contains an existing application.
- Confirm the default branch and current tooling.
- Propose the application design and directory structure.
- Identify host prerequisites for Linux and macOS.
- Present a short plan and assumptions before broad changes.

**Exit criteria:** Approved implementation plan and no destructive changes.

### Milestone 1 — Application baseline

- Build React + Vite + TypeScript frontend.
- Build Python + FastAPI API.
- Connect API to PostgreSQL.
- Implement task CRUD and health/readiness endpoints.
- Add tests and lint scripts.
- Document local development.

**Exit criteria:** App runs locally and CRUD works.

### Milestone 2 — Docker and Compose

- Add frontend and backend Dockerfiles.
- Use uv and the committed lockfile in the backend image build; do not install backend dependencies with an unpinned `pip install` workflow.
- Add Docker Compose for frontend, backend, and PostgreSQL.
- Add health checks and persistent local PostgreSQL storage.
- Validate non-root execution and production builds.

**Exit criteria:** Full application works through Docker Compose.

### Milestone 3 — GitHub Actions CI

- Add pull-request validation.
- Run lint, tests, and production builds.
- Build Docker images.
- Add Trivy scanning.
- Publish images to GHCR only from trusted default-branch events.

**Exit criteria:** A pull request gets meaningful automated checks; a trusted merge publishes traceable images.

### Milestone 4 — Minikube and Helm

- Document Docker runtime installation for Linux and macOS.
- Install and start Minikube using the Docker driver.
- Add Helm chart for application services.
- Configure Services, probes, resource requests/limits, ConfigMaps, Secret references, and PostgreSQL persistence.
- Verify host access.

**Exit criteria:** Application deploys successfully to Minikube using Helm.

### Milestone 5 — Argo CD GitOps

- Install Argo CD in Minikube.
- Add Argo CD Application configuration.
- Connect Argo CD to the deployment configuration in Git.
- Demonstrate synchronization and drift correction.
- Document rollback.

**Exit criteria:** A Git configuration change results in the expected cluster state.

### Milestone 6 — Prometheus and Grafana

- Install Prometheus and Grafana using maintained Helm charts.
- Configure scraping for available application and cluster metrics.
- Add a dashboard.
- Document local access and cleanup.

**Exit criteria:** Grafana displays real metrics from the running project.

### Milestone 7 — Hardening and course presentation

- Review CI permissions and secrets handling.
- Review image tags and vulnerability scan behavior.
- Verify resource constraints and health probes.
- Test clean setup and cleanup.
- Complete architecture diagrams and demo instructions.
- Prepare a short demonstration script.

**Exit criteria:** All required acceptance criteria are demonstrably met.

### Optional extensions — Only after the core project is complete

- Loki for centralized logs.
- OpenTelemetry and Tempo for distributed tracing.
- Argo Rollouts for canary or blue/green releases.
- Kyverno for Kubernetes policy enforcement.
- SOPS for encrypted configuration.
- An opt-in Terraform cloud module with explicit cost warnings.

Do not add these extensions at the expense of completing the core requirements.

---

## 13. Demonstration scenarios for course evaluation

The final project should support these repeatable demonstrations:

### Demo A — CI validation

1. Make a small backend code change.
2. Open a pull request.
3. Show GitHub Actions running lint, tests, build, and security checks.
4. Show a failed check preventing the change from being treated as ready.

### Demo B — Container image release

1. Merge a valid change to the default branch.
2. Show GitHub Actions building the Docker images.
3. Show Trivy scan output.
4. Show images published to GHCR with commit-based tags.

### Demo C — GitOps deployment

1. Update the image tag in the deployment configuration.
2. Show Argo CD detecting the Git change.
3. Synchronize the application.
4. Show the updated Pods and running application.

### Demo D — Kubernetes self-healing

1. Delete one application Pod.
2. Show Kubernetes creating a replacement.
3. Explain the desired replica count and controller reconciliation.

### Demo E — Drift detection and rollback

1. Make a controlled manual change to a Kubernetes resource.
2. Show Argo CD detecting the difference from Git.
3. Reconcile the cluster.
4. Revert a deployment change in Git and demonstrate rollback to a known-good image.

### Demo F — Monitoring

1. Open the Grafana dashboard.
2. Generate application traffic.
3. Show actual CPU, memory, Pod health, and available application metrics.
4. Explain what the dashboard tells an operator.

---

## 14. Acceptance checklist

The project is ready for final evaluation when:

- [ ] React frontend and Python FastAPI service work with PostgreSQL.
- [ ] CRUD operations work and are covered by tests.
- [ ] Local Docker Compose setup works.
- [ ] Frontend and backend Docker images build successfully.
- [ ] GitHub Actions runs lint, tests, and builds.
- [ ] Trivy scans are part of the CI workflow.
- [ ] Trusted builds publish commit-tagged images to GHCR.
- [ ] The application deploys to Minikube with Helm.
- [ ] Linux and macOS setup instructions are documented.
- [ ] Argo CD deploys from Git.
- [ ] Argo CD detects and reconciles drift.
- [ ] Kubernetes probes, resource requests, and limits are configured.
- [ ] Prometheus collects real metrics.
- [ ] Grafana displays a working dashboard.
- [ ] Rollback and Pod self-healing can be demonstrated.
- [ ] No secrets are committed.
- [ ] Default setup does not provision paid cloud resources.
- [ ] Cleanup instructions are tested.
- [ ] A clean-checkout setup has been verified.

---

## 15. Risks and design notes

| Risk | Mitigation |
|---|---|
| Laptop runs out of RAM | Start with a minimal single-node Minikube profile; enable monitoring only when needed |
| Linux/macOS differences | Keep shared manifests portable and maintain separate host setup guides |
| GHCR image pull failures | Document package visibility and image-pull authentication; prefer public images for the demo |
| GitOps update loop | Ensure deployment-only commits do not trigger another image build/publish cycle |
| Local LoadBalancer does not work like cloud | Use port-forwarding or a tested local ingress approach |
| PostgreSQL data disappears | Use a PVC for cluster deployment and document local volume cleanup |
| Security scanner finds vulnerabilities | Define a severity policy, review findings, and document justified exceptions |
| Tool versions drift | Pin versions and periodically validate compatibility against official documentation |
| Terraform adds complexity without value | Keep it optional unless a meaningful infrastructure use case exists |

---

## 16. Coding agent operating instructions

Act as a senior DevOps engineer and implementation partner. The goal is a working, understandable, reproducible project—not a large collection of generated configuration files.

### Required working style

1. **Inspect before editing.** Read the existing repository, current README, package files, workflows, and infrastructure configuration before proposing changes.
2. **Do not overwrite existing work blindly.** Identify what can be reused and explain any proposed replacement.
3. **Plan first.** Start by summarizing the repository state, assumptions, proposed architecture, and Milestone 1 tasks. Wait for approval before broad implementation changes.
4. **Work milestone by milestone.** Do not generate all components at once.
5. **Validate every milestone.** Run the relevant tests, lint, builds, Docker builds, Helm lint/template checks, Kubernetes validation, and workflow checks where available.
6. **Use official documentation.** Check current supported installation methods and compatibility before selecting versions.
7. **Prefer mainstream tools.** Do not add niche tools or dependencies without a clear requirement.
8. **Keep the default path free.** Never create cloud resources or incur charges without explicit approval.
9. **Do not fabricate validation.** Clearly distinguish implemented, tested, and not-yet-tested functionality.
10. **Keep docs synchronized.** Update setup instructions, architecture, and troubleshooting as implementation changes.
11. **Protect secrets.** Never print, commit, or embed real credentials.
12. **Keep changes reviewable.** Explain important files and decisions; avoid unnecessary abstractions.

### First task for the coding agent

Do not begin by implementing the entire platform.

First:

1. Inspect the repository and report its current state.
2. Confirm whether an application already exists and whether it should be reused.
3. Propose the minimal application structure for the DevOps Task Board.
4. Identify Linux and macOS prerequisites for Docker and Minikube.
5. Present a Milestone 1 implementation plan, including files to create or modify and how it will be tested.
6. List any decisions that require the project owner's approval.

**Stop after presenting this initial plan. Do not make broad code or infrastructure changes until the plan is approved.**
