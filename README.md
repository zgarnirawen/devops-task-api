# DevOps Task API

A containerized REST API for task management, built with **FastAPI, Python 3.13 and PostgreSQL 17**. This repository demonstrates an end-to-end DevOps workflow: application development, automated testing, security scanning, Docker image publication, Kubernetes orchestration, AWS EC2 deployment, automatic health verification and rollback, and observability.

> **Deployment note:** the GitHub Actions workflow contains an EC2 deployment job using AWS Systems Manager (SSM). It requires valid, current AWS Academy temporary credentials in repository secrets and an online, SSM-managed EC2 instance. AWS Academy credentials expire; this is not a permanent unattended cloud credential arrangement. The EC2 environment used for the project was a learner lab, not a production service.

## Project at a glance

| Area | Implementation |
|---|---|
| API | FastAPI, Uvicorn, Pydantic |
| Language/runtime | Python 3.13 |
| Database | PostgreSQL 17, SQLAlchemy, psycopg |
| Local orchestration | Docker Compose |
| CI | GitHub Actions |
| Tests | pytest |
| Static security analysis | Bandit, pip-audit |
| Dynamic security analysis | OWASP ZAP API scan |
| Container registry | Docker Hub — `zgarnirawani/task-api` |
| Container orchestration | Kubernetes manifests tested with kind |
| Metrics | Prometheus |
| Dashboards | Grafana |
| Structured logs | JSON request logs with request IDs |
| Distributed tracing | OpenTelemetry, Jaeger, OTLP gRPC |
| Cloud VM | AWS EC2 (AWS Academy Learner Lab) |
| Remote operations | AWS Systems Manager Run Command and port forwarding |

## Main capabilities

- REST CRUD endpoints for task creation, retrieval, update and deletion.
- PostgreSQL-backed persistence, shared by API replicas.
- Input validation: task titles of 1–255 characters, null-byte rejection and positive signed 32-bit task IDs.
- Non-root API container execution.
- Docker Compose environment with PostgreSQL and the observability stack.
- CI pipeline for tests, SAST, DAST, image build and publication.
- Image tags using both `latest` and the immutable Git commit SHA.
- Kubernetes Deployment with two API replicas, health probes, resource settings, PostgreSQL StatefulSet, Secret and persistent storage.
- Prometheus metrics, Grafana dashboard, JSON logs and OpenTelemetry traces.
- EC2 deployment over SSM with a health-check gate and automatic rollback to the previously running API image if the new version fails verification.
- Secure local access to remote monitoring interfaces through SSM port-forwarding scripts.

## Architecture

### Application and observability

```text
                         HTTP client
                             |
                             v
                      FastAPI Task API
                       :8000 /health
                       :8000 /tasks
                       :8000 /metrics
                             |
                             v
                         PostgreSQL
                           :5432

       /metrics                    OTLP gRPC
          |                            |
          v                            v
     Prometheus                      Jaeger
       :9090                         :4317
          |                            |
          v                            v
       Grafana                    Trace interface
       :3000                       :16686
```

### Delivery workflow

```text
GitHub push to main
        |
        v
GitHub Actions
        |
        +--> build-test (PostgreSQL service, pytest, Docker build)
        |
        +--> sast (Bandit, pip-audit)
        |
        +--> dast (start API + PostgreSQL, OWASP ZAP)
        |
        v
All required validation jobs succeed
        |
        v
Publish Docker Hub image
  - latest
  - <commit-sha>
        |
        v
Deploy job (push to main)
        |
        v
AWS Systems Manager Run Command
        |
        v
Pull exact SHA image and recreate API only
        |
        v
GET /health
    |           |
  healthy     unhealthy
    |           |
 success      restore previous image
                |
             verify health
```

The workflow deploys only the API service. The EC2 PostgreSQL service, monitoring services, environment file and named volumes are intentionally left untouched by the deployment command.

## REST API

Base URL in the local Compose environment: `http://localhost:8000`.

| Method | Endpoint | Description | Expected success |
|---|---|---|---:|
| GET | `/health` | Application health check | 200 |
| GET | `/tasks` | List tasks | 200 |
| POST | `/tasks` | Create a task | 201 |
| GET | `/tasks/{task_id}` | Retrieve one task | 200 |
| PUT | `/tasks/{task_id}` | Update a task | 200 |
| DELETE | `/tasks/{task_id}` | Delete a task | 204 |
| GET | `/metrics` | Prometheus metrics | 200 |

Example request:

```json
{
  "title": "Document the deployment pipeline",
  "done": false
}
```

FastAPI's interactive documentation is available at `/docs`; the OpenAPI schema is available at `/openapi.json`.

## Run locally with Docker Compose

### Prerequisites

- Git
- Docker Desktop or Docker Engine with the Compose plugin

### 1. Clone

```bash
git clone https://github.com/zgarnirawen/devops-task-api.git
cd devops-task-api
```

### 2. Configure environment

PowerShell:

```powershell
Copy-Item .env.example .env
```

Linux/macOS:

```bash
cp .env.example .env
```

Edit `.env` and set strong local values for PostgreSQL and Grafana. The API must use the Compose service hostname for its database connection (the database service is reachable internally as `db:5432`). Do not commit `.env`, paste secrets into issues, or publish credential values.

### 3. Start the stack

```bash
docker compose up -d --build
docker compose ps
```

### 4. Verify the API

```bash
curl http://localhost:8000/health
curl http://localhost:8000/tasks
```

Expected health response:

```json
{"status":"ok"}
```

### 5. Stop the stack

```bash
docker compose down
```

This preserves named volumes. `docker compose down -v` removes named volumes and their stored data; use it only when you intentionally want to delete the database and monitoring history.

## Local service endpoints

The following host mappings are used by the documented local Compose setup:

| Service | Local address | Purpose |
|---|---|---|
| Task API | http://localhost:8000 | REST API |
| API health | http://localhost:8000/health | Health check |
| API metrics | http://localhost:8000/metrics | Prometheus scrape endpoint |
| PostgreSQL | localhost:5434 | Local database port mapping |
| Prometheus | http://localhost:9091 | Metrics query interface |
| Prometheus targets | http://localhost:9091/targets | Scrape target status |
| Grafana | http://localhost:3301 | Dashboards |
| Jaeger | http://localhost:16686 | Trace UI |

Grafana uses username `admin`; its password is the local `GRAFANA_ADMIN_PASSWORD` value from `.env`.

## Run the test suite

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

The test suite covers health and response headers, CRUD behavior, invalid titles, null-byte rejection, task ID boundaries and error logging. The test configuration isolates the application database dependency for tests; the CI workflow also starts a PostgreSQL service as part of its build/test environment.

## CI, security and Docker image publication

Workflow definition: `.github/workflows/ci.yml`.

| Job | Purpose |
|---|---|
| `build-test` | Checks out the code, prepares Python 3.13, starts PostgreSQL, installs development dependencies, runs pytest and builds the Docker image. |
| `sast` | Runs Bandit against Python application modules and pip-audit against runtime dependencies. Reports are uploaded as workflow artifacts. |
| `dast` | Starts the API and database using Compose, waits for health and database-backed endpoint readiness, scans the OpenAPI definition with OWASP ZAP and uploads the HTML report. |
| `publish` | Runs after successful validation and publishes Docker Hub tags on pushes to `main`. |
| `deploy` | Runs after publication on pushes to `main`; authenticates to AWS, invokes SSM Run Command on EC2, deploys the exact commit-SHA image and verifies health. |

### Required GitHub Actions secrets

Docker Hub:

- `DOCKERHUB_USERNAME`
- `DOCKERHUB_TOKEN`

AWS Academy / EC2 deployment:

- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- `AWS_SESSION_TOKEN`

The AWS values are temporary Learner Lab credentials and must be refreshed while the lab is active. Do not commit them or put them in workflow files. If they expire, the deployment job cannot authenticate; CI validation and image publication are separate jobs and should be interpreted from their individual statuses.

### Image tags

The image is published to:

```text
zgarnirawani/task-api:latest
zgarnirawani/task-api:<full-git-commit-sha>
```

The SHA tag identifies the exact source revision. The `latest` tag is convenient but mutable; deployments should use the immutable SHA tag.

### Deployment and rollback behavior

The EC2 deployment job:

1. Authenticates to AWS using the configured temporary credentials.
2. Sends a shell command to the existing EC2 instance through AWS Systems Manager.
3. Captures the image used by the currently running API container.
4. Pulls the image identified by the current Git commit SHA.
5. Recreates only the API service using a temporary Compose override file.
6. Calls the local API health endpoint on the instance.
7. If deployment or health verification fails, attempts to recreate the API using the previously running image and verifies the rollback health.

The deployment script deliberately does not recreate PostgreSQL or the monitoring services and does not remove named volumes. Automatic rollback is a best-effort recovery path; it must not be described as a guarantee if the host, Docker daemon, SSM agent or previous image is unavailable.

**Credential and lifecycle constraint:** AWS Academy session credentials expire. The workflow is therefore dependent on refreshed credentials and the EC2 instance remaining available and SSM-managed. It is not an always-on production deployment service.

## Kubernetes with kind

The `k8s/` directory contains the Kubernetes manifests used for the local kind exercise:

- `deployment.yaml`: API Deployment with two replicas, PostgreSQL readiness wait, readiness and liveness probes, and resource requests/limits.
- `service.yaml`: API NodePort Service using node port `30080`.
- `postgres-statefulset.yaml`: PostgreSQL StatefulSet with persistent volume claim template.
- `postgres-service.yaml`: internal ClusterIP service for PostgreSQL.

The API expects a Kubernetes Secret named `postgres-secret`. Create it in the cluster before deploying the API; never commit real database credentials. The PostgreSQL workload should be made available before the API Deployment.

In the kind setup used for validation, the cluster had one node. The NodePort was mapped to host port `8081`, allowing access at `http://localhost:8081`. Two API pods were observed Running and the health endpoint responded successfully. Deleting/replacing an API pod does not delete task records because application state is stored in PostgreSQL, not in pod memory.

A one-node kind cluster is useful for local orchestration practice but does not demonstrate multi-node Kubernetes high availability.

## Observability

The project implements the three common observability signals: metrics, logs and traces.

### Prometheus

FastAPI exposes HTTP metrics through `/metrics`. Prometheus scrapes the API using the internal Compose hostname at a five-second interval, as configured in `monitoring/prometheus/prometheus.yml`.

### Grafana

The Prometheus datasource and dashboard are provisioned from repository configuration. The **Task API - Monitoring** dashboard includes:

1. HTTP request rate.
2. Requests grouped by HTTP status.
3. 95th-percentile request latency.
4. Requests grouped by endpoint.

The `/metrics` handler is excluded from request instrumentation to avoid the periodic scrape requests dominating application traffic measurements.

### Structured JSON logs

Request logs include structured fields such as UTC timestamp, severity, HTTP method, path, status, request duration, request ID and exception details when applicable. The request ID is returned in the `X-Request-ID` response header and can be used to correlate a client request with application logs.

### OpenTelemetry and Jaeger

`tracing.py` configures OpenTelemetry tracing with an OTLP gRPC exporter. FastAPI and SQLAlchemy are instrumented, so traces can include HTTP request spans and database-related spans. Jaeger provides the trace search and inspection interface.

Metrics describe aggregate behavior over time, logs describe individual events, and traces help follow the sequence and duration of instrumented operations.

## AWS EC2 environment and remote monitoring

The cloud exercise used an Ubuntu 24.04 EC2 instance in AWS Academy Learner Lab, in region `us-east-1`. Docker Compose ran the API, PostgreSQL, Prometheus, Grafana and Jaeger. The API health endpoint returned `{"status":"ok"}` during the recorded validation.

The PostgreSQL container used a named Docker volume mounted at `/var/lib/postgresql/data`. A database-container restart test was performed: an existing task remained available, a new task could be created after restart, and the sequence advanced. This validates persistence across the tested PostgreSQL container restart; it is not evidence of disaster recovery or backup restoration after loss of the EC2 host or its storage.

### SSM monitoring tunnels (Windows PowerShell)

The repository includes:

- `scripts/set-aws-credentials.ps1`: interactively loads temporary AWS Academy credentials into the current PowerShell process and verifies the AWS identity.
- `scripts/start-monitoring.ps1`: starts SSM port-forwarding sessions for Prometheus, Grafana and Jaeger.

Prerequisites: Windows PowerShell 5.1, AWS CLI v2, Session Manager plugin, an online SSM-managed EC2 instance and current AWS Academy credentials.

From the repository root:

```powershell
. .\scripts\set-aws-credentials.ps1
.\scripts\start-monitoring.ps1
```

Local tunnel addresses:

| Service | Local URL | Remote EC2 port |
|---|---|---:|
| Prometheus | http://localhost:9091 | 9091 |
| Grafana | http://localhost:3301 | 3301 |
| Jaeger | http://localhost:16686 | 16686 |

Use `-NoBrowser` to start tunnels without opening browser tabs. Keep the SSM session windows open while using the interfaces. Stop the tunnels by closing those windows or pressing Ctrl+C. Credentials expire with the lab session.

After verifying SSM access, remove public inbound security-group rules for monitoring ports `9091`, `3301` and `16686`; do not replace them with `0.0.0.0/0`. SSM port forwarding uses the instance's outbound SSM connectivity and does not require inbound SSH for the tunnel itself.

## Project management: GitHub Issues, Pull Requests and Projects

The implementation was tracked as small, reviewable work items rather than one large change.

- **GitHub Issues** described objectives, scope, acceptance criteria and completion state.
- **GitHub Projects** provided a consolidated view of work progress and priorities.
- **Branches** isolated implementation changes.
- **Pull Requests** documented the change summary, validation evidence and the issue being closed.
- **CI checks** supplied repeatable feedback before changes were merged.

Selected issue/PR history:

| Workstream | Issue | Pull request / result |
|---|---:|---|
| REST API and health endpoint | [#1](https://github.com/zgarnirawen/devops-task-api/issues/1) | [PR #13](https://github.com/zgarnirawen/devops-task-api/pull/13) |
| Pytest tests | [#2](https://github.com/zgarnirawen/devops-task-api/issues/2) | Tracked in the initial implementation/CI work |
| Dockerfile and Compose | [#3](https://github.com/zgarnirawen/devops-task-api/issues/3) | Initial containerization work |
| CI build and tests | [#4](https://github.com/zgarnirawen/devops-task-api/issues/4) | [PR #16](https://github.com/zgarnirawen/devops-task-api/pull/16) |
| SAST with Bandit and pip-audit | [#5](https://github.com/zgarnirawen/devops-task-api/issues/5) | [PR #17](https://github.com/zgarnirawen/devops-task-api/pull/17) |
| Docker Hub publication | [#6](https://github.com/zgarnirawen/devops-task-api/issues/6) | [PR #18](https://github.com/zgarnirawen/devops-task-api/pull/18) |
| Kubernetes manifests | [#7](https://github.com/zgarnirawen/devops-task-api/issues/7) | [PR #19](https://github.com/zgarnirawen/devops-task-api/pull/19), image update [PR #24](https://github.com/zgarnirawen/devops-task-api/pull/24) |
| OWASP ZAP DAST | [#8](https://github.com/zgarnirawen/devops-task-api/issues/8) | [PR #23](https://github.com/zgarnirawen/devops-task-api/pull/23) |
| Prometheus and Grafana | [#9](https://github.com/zgarnirawen/devops-task-api/issues/9) | [PR #27](https://github.com/zgarnirawen/devops-task-api/pull/27) |
| Structured JSON logs | [#10](https://github.com/zgarnirawen/devops-task-api/issues/10) | [PR #28](https://github.com/zgarnirawen/devops-task-api/pull/28) |
| OpenTelemetry and Jaeger | [#11](https://github.com/zgarnirawen/devops-task-api/issues/11) | [PR #29](https://github.com/zgarnirawen/devops-task-api/pull/29) |
| PostgreSQL persistence | [#20](https://github.com/zgarnirawen/devops-task-api/issues/20) | [PR #22](https://github.com/zgarnirawen/devops-task-api/pull/22) |
| EC2 cloud deployment | [#26](https://github.com/zgarnirawen/devops-task-api/issues/26) | [PR #31](https://github.com/zgarnirawen/devops-task-api/pull/31), correction [PR #32](https://github.com/zgarnirawen/devops-task-api/pull/32) |
| SSM monitoring access scripts | Tracked in the project follow-up | [PR #33](https://github.com/zgarnirawen/devops-task-api/pull/33) |
| Documentation and report | [#12](https://github.com/zgarnirawen/devops-task-api/issues/12) | Documentation PR [#30](https://github.com/zgarnirawen/devops-task-api/pull/30) |

The issue numbers above are the actual GitHub identifiers; issue titles sometimes contain a separate workstream number. PRs make the implementation history auditable and show how requirements were translated into code and validation.

## Repository structure

```text
.github/workflows/ci.yml
k8s/
  deployment.yaml
  service.yaml
  postgres-statefulset.yaml
  postgres-service.yaml
monitoring/
  prometheus/
  grafana/
scripts/
  set-aws-credentials.ps1
  start-monitoring.ps1
database.py
Dockerfile
docker-compose.yml
logging_config.py
main.py
models.py
tracing.py
requirements.txt
requirements-dev.txt
test_main.py
.env.example
README.md
REPORT.md
```

## Known limitations and next steps

- AWS Academy temporary credentials expire and require refresh; the EC2 deployment workflow is dependent on the active lab and SSM availability.
- The lab instance and its public endpoint should not be treated as a permanent production service.
- HTTPS/TLS, a production reverse proxy/domain, and stricter public API access controls remain production-hardening priorities.
- PostgreSQL persistence across the tested container restart was validated, but a complete backup/restore and host-loss recovery plan is still needed.
- kind ran as a single-node local cluster; this does not demonstrate multi-node high availability.
- Security scanner results apply to the tested code and scanner/database versions; they do not prove the absence of all vulnerabilities.
- Deployment rollback is implemented as a workflow step, but its success depends on the EC2 host, SSM, Docker and the previous image being available.

## Technical report

See **[REPORT.md](REPORT.md)** for the detailed French report, including architecture, implementation choices, CI/CD, security, Kubernetes, AWS EC2, observability, persistence tests, project management, difficulties and perspectives.

## Links

- [GitHub repository](https://github.com/zgarnirawen/devops-task-api)
- [Docker Hub image](https://hub.docker.com/r/zgarnirawani/task-api)
- [GitHub Actions workflows](https://github.com/zgarnirawen/devops-task-api/actions)
- [GitHub Issues](https://github.com/zgarnirawen/devops-task-api/issues)
- [GitHub Pull Requests](https://github.com/zgarnirawen/devops-task-api/pulls)
