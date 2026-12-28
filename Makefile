BACKEND_DIR := application/backend
FRONTEND_DIR := application/frontend
COMPOSE_FILE := docker/compose.yaml
COMPOSE := docker compose -f $(COMPOSE_FILE)
APP_PORT ?= 8080
DURATION ?= 60
INTERVAL ?= 0.5
ACTIONLINT_VERSION ?= 1.7.12
ACTIONLINT_DIR ?= /tmp/opencode/bin

.PHONY: help backend-install backend-lint backend-test backend-run backend-run-sqlite frontend-install frontend-lint frontend-test frontend-build frontend-run compose-config compose-build compose-up compose-down compose-reset compose-ps compose-logs helm-lint helm-template smoke traffic lint ci-lint scan-fs test clean

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-18s %s\n", $$1, $$2}'

backend-install: ## Install backend dependencies from uv.lock
	cd $(BACKEND_DIR) && uv sync --frozen

backend-lint: ## Lint and format-check the backend
	cd $(BACKEND_DIR) && uv run ruff check . && uv run ruff format --check .

backend-test: ## Run backend tests
	cd $(BACKEND_DIR) && uv run pytest

backend-run: ## Run the API on port 8000 (requires PostgreSQL or DATABASE_URL)
	cd $(BACKEND_DIR) && uv run uvicorn app.main:app --reload --port 8000

backend-run-sqlite: ## Docker-free API run using SQLite (temporary smoke path)
	cd $(BACKEND_DIR) && DATABASE_URL=sqlite+pysqlite:///./dev.db uv run alembic upgrade head
	cd $(BACKEND_DIR) && DATABASE_URL=sqlite+pysqlite:///./dev.db uv run uvicorn app.main:app --reload --port 8000

frontend-install: ## Install frontend dependencies from package-lock.json
	cd $(FRONTEND_DIR) && npm ci

frontend-lint: ## Lint the frontend
	cd $(FRONTEND_DIR) && npm run lint

frontend-test: ## Run frontend tests
	cd $(FRONTEND_DIR) && npm test

frontend-build: ## Type-check and build the frontend
	cd $(FRONTEND_DIR) && npm run build

frontend-run: ## Run the frontend dev server on port 5173
	cd $(FRONTEND_DIR) && npm run dev

compose-config: ## Validate the Docker Compose file
	$(COMPOSE) config --quiet

compose-build: ## Build the frontend and backend images
	$(COMPOSE) build --pull

compose-up: ## Build and start the full stack, waiting for health
	$(COMPOSE) up -d --build --wait --wait-timeout 180

compose-down: ## Stop the stack, preserving the PostgreSQL volume
	$(COMPOSE) down

compose-reset: ## Stop the stack and delete the PostgreSQL volume
	$(COMPOSE) down -v --remove-orphans

compose-ps: ## Show Compose service status
	$(COMPOSE) ps

compose-logs: ## Follow logs from all Compose services
	$(COMPOSE) logs -f --tail=100

helm-lint: ## Lint the Helm chart
	helm lint helm/task-board

helm-template: ## Render the Helm chart without printing the manifests
	helm template task-board helm/task-board --namespace task-board > /dev/null

smoke: ## Run the API smoke test against the Compose frontend
	./scripts/smoke-api.sh http://localhost:$(APP_PORT)/api

traffic: ## Generate bounded CRUD traffic through the frontend
	./scripts/generate-traffic.sh http://localhost:$(APP_PORT)/api $(DURATION) $(INTERVAL)

lint: backend-lint frontend-lint ## Lint everything

ci-lint: ## Lint GitHub Actions workflows with actionlint
	@mkdir -p "$(ACTIONLINT_DIR)"
	@if [ ! -x "$(ACTIONLINT_DIR)/actionlint" ]; then \
		os=$$(uname -s | tr '[:upper:]' '[:lower:]'); \
		case "$$os" in \
			linux) os=linux ;; \
			darwin) os=darwin ;; \
			*) echo "ci-lint: unsupported OS: $$os" >&2; exit 1 ;; \
		esac; \
		arch=$$(uname -m); \
		case "$$arch" in \
			x86_64) arch=amd64 ;; \
			aarch64|arm64) arch=arm64 ;; \
			*) echo "ci-lint: unsupported architecture: $$arch" >&2; exit 1 ;; \
		esac; \
		url="https://github.com/rhysd/actionlint/releases/download/v$(ACTIONLINT_VERSION)/actionlint_$(ACTIONLINT_VERSION)_$${os}_$${arch}.tar.gz"; \
		tmp=$$(mktemp); \
		echo "Downloading actionlint v$(ACTIONLINT_VERSION) ($${os}/$${arch})..."; \
		curl -fsSL "$$url" -o "$$tmp"; \
		tar -xz -f "$$tmp" -C "$(ACTIONLINT_DIR)" actionlint; \
		rm -f "$$tmp"; \
	fi
	"$(ACTIONLINT_DIR)/actionlint" .github/workflows/*.yaml

scan-fs: ## Scan the repository for vulnerabilities, secrets, and misconfigurations with Trivy
	docker run --rm \
		-v "$(CURDIR)":/src \
		-w /src \
		aquasec/trivy:0.77.0 fs \
		--scanners vuln,secret,misconfig \
		--severity HIGH,CRITICAL \
		--ignore-unfixed \
		--skip-dirs .git \
		--skip-dirs node_modules \
		--skip-dirs application/frontend/node_modules \
		--skip-dirs application/backend/.venv \
		--skip-dirs application/frontend/dist \
		.

test: backend-test frontend-test ## Test everything

clean: ## Remove local build/test artifacts (keeps node_modules and .venv)
	rm -rf $(FRONTEND_DIR)/dist $(FRONTEND_DIR)/coverage
	find $(BACKEND_DIR) -type d -name '__pycache__' -prune -exec rm -rf {} +
	rm -rf $(BACKEND_DIR)/.pytest_cache $(BACKEND_DIR)/.ruff_cache
