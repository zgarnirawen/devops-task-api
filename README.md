# DevOps Task API

A containerized task-management REST API built with FastAPI and PostgreSQL. The repository demonstrates automated testing, security checks, Docker image publication, Kubernetes manifests, and application observability.

> **Deployment scope:** the current GitHub Actions workflow tests, scans, builds, and publishes the image. It does not yet deploy the application to a remote VM or cloud environment.

## Features

- FastAPI REST API with task CRUD operations and Pydantic validation.
- PostgreSQL persistence through SQLAlchemy and psycopg.
- Docker image running Uvicorn as a non-root user.
- Docker Compose stack with PostgreSQL, Prometheus, Grafana, and Jaeger.
- pytest suite using an isolated SQLite test database.
- GitHub Actions pipeline with Bandit, pip-audit, OWASP ZAP, and Docker Hub publication.
- Kubernetes Deployment, Service, PostgreSQL StatefulSet, and internal Service manifests.
- Prometheus metrics and a provisioned Grafana dashboard.
- Structured JSON request logs with an `X-Request-ID` correlation header.
- OpenTelemetry instrumentation for FastAPI and SQLAlchemy, exported to Jaeger over OTLP gRPC.

## Architecture

The local Compose environment contains:

| Service | Host URL / port | Purpose |
|---|---|---|
| FastAPI | `http://localhost:8000` | REST API |
| PostgreSQL | `localhost:5434` | Persistent relational data |
| Prometheus | `http://localhost:9091` | Metrics collection and query UI |
| Grafana | `http://localhost:3301` | Monitoring dashboards |
| Jaeger | `http://localhost:16686` | Distributed trace UI |

Inside the Compose network, the API connects to PostgreSQL through `db:5432`, Prometheus scrapes `api:8000/metrics`, Grafana queries `http://prometheus:9090`, and the API exports traces to `jaeger:4317`.

## REST API

Base URL: `http://localhost:8000`

| Method | Endpoint | Description | Success |
|---|---|---|---:|
| GET | `/health` | Health check | 200 |
| GET | `/tasks` | List tasks | 200 |
| POST | `/tasks` | Create a task | 201 |
| GET | `/tasks/{task_id}` | Retrieve a task | 200 |
| PUT | `/tasks/{task_id}` | Update a task | 200 |
| DELETE | `/tasks/{task_id}` | Delete a task | 204 |
| GET | `/metrics` | Prometheus metrics | 200 |

Example request body:

```json
{
  "title": "Document the deployment pipeline",
  "done": false
}
```

Titles must contain 1–255 characters and cannot contain null bytes. Task IDs are constrained to the positive signed 32-bit integer range. Missing tasks return 404 and invalid request data is rejected with 422. Interactive API documentation is available at `/docs`.

## Run locally with Docker Compose

### Prerequisites

- Git
- Docker Desktop, or Docker Engine with the Compose plugin

### 1. Clone the repository

```bash
git clone https://github.com/zgarnirawen/devops-task-api.git
cd devops-task-api
```

### 2. Configure environment variables

PowerShell:

```powershell
Copy-Item .env.example .env
```

Linux/macOS:

```bash
cp .env.example .env
```

Edit `.env`. Replace example PostgreSQL and Grafana passwords with strong local values. Do not commit `.env` or share its contents. The API's `DATABASE_URL` must use the Compose hostname `db:5432`; port `5434` is the host mapping.

### 3. Build and start

```bash
docker compose up -d --build
docker compose ps
```

### 4. Verify

```bash
curl http://localhost:8000/health
curl http://localhost:8000/tasks
```

Expected health response:

```json
{"status":"ok"}
```

Open the service interfaces listed in the architecture table. Grafana username is `admin`; its password is the value of `GRAFANA_ADMIN_PASSWORD` in your local `.env`.

### 5. Stop

```bash
docker compose down
```

This preserves named volumes. `docker compose down -v` also deletes PostgreSQL and monitoring data; use it only when you intentionally want to remove that data.

## Run tests

Python 3.13 is used by the project workflow.

PowerShell:

```powershell
py -3.13 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements-dev.txt
pytest -v
```

Linux/macOS:

```bash
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
pip install -r requirements-dev.txt
pytest -v
```

Tests cover health and response headers, CRUD operations, invalid titles, null-byte rejection, ID boundaries, and HTTP 500 logging. The test setup uses an isolated in-memory SQLite database and FastAPI dependency overrides.

## CI and security

Workflow: `.github/workflows/ci.yml`.

| Job | Responsibility |
|---|---|
| `build-test` | Starts PostgreSQL, installs dependencies, runs pytest, authenticates to Docker Hub, and builds the image |
| `sast` | Runs Bandit and pip-audit; uploads reports as workflow artifacts |
| `dast` | Starts the API/database stack, waits for readiness, runs OWASP ZAP against `/openapi.json`, uploads the HTML report, and tears down the CI stack |
| `publish` | On a push to `main`, after the preceding jobs succeed, publishes `latest` and the commit-SHA image tags |

Configure the GitHub Actions secrets `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`. Never store registry credentials in source files.

A clean scan is useful evidence, but it is not a guarantee that the application is free of vulnerabilities.

## Kubernetes

The `k8s/` directory contains:

- `deployment.yaml`: two API replicas, PostgreSQL init-container wait, readiness/liveness probes, resource requests and limits.
- `service.yaml`: NodePort API Service on node port `30080`.
- `postgres-statefulset.yaml`: one PostgreSQL replica with a 1 GiB persistent volume claim template.
- `postgres-service.yaml`: internal ClusterIP Service for PostgreSQL.

The API Deployment expects a Kubernetes Secret named `postgres-secret`. Create it in the target namespace before applying the workloads; do not commit actual credentials. Apply PostgreSQL resources before the API Deployment.

The API manifest pins a specific image reference. Update it deliberately to the intended published tag when deploying a newer revision. The presence of Kubernetes manifests does not by itself mean that a public cloud deployment or remote rollout is configured.

## Observability

### Prometheus and Grafana

The API exposes `/metrics`. Prometheus scrapes `api:8000` every five seconds using `monitoring/prometheus/prometheus.yml`. Grafana's datasource and dashboard are provisioned from repository files.

The dashboard **Task API - Monitoring** contains four panels:

1. HTTP requests per second.
2. Requests grouped by HTTP status.
3. 95th-percentile request latency.
4. Requests grouped by endpoint.

The `/metrics` handler is excluded from request instrumentation to prevent Prometheus scrapes from dominating application traffic metrics.

### Structured logs

HTTP request logs are emitted as JSON with UTC timestamp, severity, method, path, status, duration, request ID, and exception details when applicable. Each response includes an `X-Request-ID` header to help correlate client responses with application logs.

### OpenTelemetry and Jaeger

`tracing.py` configures an OpenTelemetry TracerProvider, batch span processor, and OTLP gRPC exporter. FastAPI and SQLAlchemy are instrumented. In Compose, the exporter endpoint is `http://jaeger:4317`; Jaeger's UI is available at `http://localhost:16686`. Health and metrics endpoints are excluded from FastAPI tracing to reduce noise.

Metrics show aggregate trends, logs describe individual events, and traces show the sequence and timing of instrumented operations.

## Repository structure

```text
.github/workflows/ci.yml
k8s/
monitoring/
  prometheus/prometheus.yml
  grafana/dashboards/
  grafana/provisioning/
database.py
Dockerfile
docker-compose.yml
logging_config.py
main.py
models.py
requirements.txt
requirements-dev.txt
test_main.py
tracing.py
```

## Operational notes and limitations

- Docker Compose is the documented local environment, not a hardened public deployment.
- PostgreSQL is mapped to host port 5434 for local access; it should not be exposed publicly in production.
- CI publishes an image but currently has no remote VM/cloud deployment job.
- A production deployment still needs a controlled deployment/rollback process, reverse proxy, TLS, DNS, secure secret management, and database backup/restore procedures.
- Monitoring, logging, and tracing do not replace alerting, retention planning, access controls, or operational runbooks.
