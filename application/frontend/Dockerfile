# syntax=docker/dockerfile:1.7
#
# Frontend image: production Vite build served by unprivileged Nginx.
# Build from application/frontend:
#   docker build -t task-board-frontend:local .

ARG NODE_VERSION=24.22.2
ARG NGINX_VERSION=1.31

FROM node:${NODE_VERSION}-alpine3.24 AS build

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

COPY . .
RUN npm run build

FROM nginxinc/nginx-unprivileged:${NGINX_VERSION}-alpine3.24 AS runtime

ARG GIT_SHA=local
ARG APP_VERSION=0.1.0

ENV BACKEND_UPSTREAM=backend:8000

# Apply Alpine security updates: the pinned base image still ships fixable
# CVEs, and Trivy re-scans every built image.
USER root
RUN apk upgrade --no-cache

COPY --from=build --chown=101:101 /app/dist /usr/share/nginx/html
COPY --chown=101:101 docker/nginx.conf.template /etc/nginx/templates/default.conf.template

LABEL org.opencontainers.image.title="DevOps Task Board Frontend" \
      org.opencontainers.image.description="React UI and API reverse proxy for the Cloud-Native DevSecOps delivery platform" \
      org.opencontainers.image.source="https://github.com/vishruthmd/cloud-native-devsecops-platform" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.version="${APP_VERSION}"

USER 101:101

EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=5 \
    CMD ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8080/healthz"]
