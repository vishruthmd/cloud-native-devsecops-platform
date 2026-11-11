BACKEND_DIR := application/backend
FRONTEND_DIR := application/frontend
COMPOSE_FILE := docker/compose.yaml
COMPOSE := docker compose -f $(COMPOSE_FILE)
APP_PORT ?= 8080

.PHONY: help backend-install backend-lint backend-test backend-run backend-run-sqlite frontend-install frontend-lint frontend-test frontend-build frontend-run compose-config compose-build compose-up compose-down compose-reset compose-ps compose-logs smoke lint test clean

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

smoke: ## Run the API smoke test against the Compose frontend
	./scripts/smoke-api.sh http://localhost:$(APP_PORT)/api

lint: backend-lint frontend-lint ## Lint everything

test: backend-test frontend-test ## Test everything

clean: ## Remove local build/test artifacts (keeps node_modules and .venv)
	rm -rf $(FRONTEND_DIR)/dist $(FRONTEND_DIR)/coverage
	find $(BACKEND_DIR) -type d -name '__pycache__' -prune -exec rm -rf {} +
	rm -rf $(BACKEND_DIR)/.pytest_cache $(BACKEND_DIR)/.ruff_cache
