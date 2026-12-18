# DevOps Task API

A FastAPI-based task management API with PostgreSQL persistence and containerized monitoring using Prometheus and Grafana.

## Features

- REST API built with FastAPI.
- PostgreSQL database with SQLAlchemy.
- Docker Compose-based deployment.
- HTTP metrics instrumentation using `prometheus-fastapi-instrumentator`.
- Prometheus metrics collection.
- Grafana dashboard provisioned from repository files.

## Architecture

```text
                 +----------------------+
                 |        Client        |
                 +----------+-----------+
                            |
                            v
                 +----------------------+
                 |      FastAPI         |
                 |      Task API        |
                 |       :8000          |
                 +----------+-----------+
                            |
                 +----------+-----------+
                 |                      |
                 v                      v
        +----------------+     +------------------+
        |   PostgreSQL   |     |     /metrics     |
        |     :5432      |     |  FastAPI endpoint|
        +----------------+     +--------+---------+
                                        |
                                        | Scrape every 5 seconds
                                        v
                              +----------------------+
                              |     Prometheus       |
                              |        :9090         |
                              +----------+-----------+
                                         |
                                         | PromQL queries
                                         v
                              +----------------------+
                              |       Grafana        |
                              |        :3000         |
                              +----------------------+

```
## Monitoring configuration

The API exposes its Prometheus metrics through:

```text
http://localhost:8000/metrics
```

Prometheus scrapes the API using the internal Docker Compose hostname:

```text
api:8000
```

The scrape interval is configured to 5 seconds in `monitoring/prometheus/prometheus.yml`.

Grafana connects to Prometheus through the internal Docker network using:

```text
http://prometheus:9090
```

### Exposed metrics

The instrumentation library exposes metrics including:

| Metric | Description |
|---|---|
| `http_requests_total` | Total HTTP requests, labeled by method, status and handler |
| `http_request_duration_seconds` | Request duration histogram |
| `http_request_duration_highr_seconds` | Higher-resolution request duration histogram |
| `http_request_size_bytes` | Incoming request size |
| `http_response_size_bytes` | Outgoing response size |

### Grafana dashboard

The dashboard is provisioned automatically from:

```text
monitoring/grafana/dashboards/task-api-dashboard.json
```

It includes:

- HTTP requests per second.
- Requests grouped by HTTP status.
- 95th-percentile request latency.
- Requests grouped by endpoint.

The dashboard and its Prometheus datasource are configured through the repository's Grafana provisioning files. No manual dashboard import is required.

## Environment variables

Create a local `.env` file using `.env.example` as a reference.

Configure:

| Variable | Purpose |
|---|---|
| `POSTGRES_USER` | PostgreSQL username |
| `POSTGRES_PASSWORD` | PostgreSQL password |
| `POSTGRES_DB` | PostgreSQL database name |
| `DATABASE_URL` | SQLAlchemy database connection URL |
| `GRAFANA_ADMIN_PASSWORD` | Local Grafana administrator password |

Set a strong Grafana password in `.env`. Do not commit `.env` or publish its contents.

## Start the services

After configuring `.env`, build and start the stack:

```powershell
docker compose up -d --build
```

Check service status:

```powershell
docker compose ps
```

## Access the services

| Service | URL |
|---|---|
| Task API | http://localhost:8000 |
| API health check | http://localhost:8000/health |
| Prometheus metrics | http://localhost:8000/metrics |
| Prometheus UI | http://localhost:9091 |
| Prometheus targets | http://localhost:9091/targets |
| Grafana | http://localhost:3301 |

Grafana credentials:

- Username: `admin`
- Password: the value configured in `GRAFANA_ADMIN_PASSWORD` in your local `.env`.

Open the **Task API - Monitoring** dashboard in the **Task API** folder.

## Verification

1. Open `/metrics` and confirm that Prometheus metrics are exposed.
2. Open the Prometheus targets page and confirm that the `task-api` target is `UP`.
3. Open Grafana and verify that the provisioned dashboard is available.
4. Generate API traffic and check that the dashboard panels display metrics.

## Prometheus pull model

Prometheus uses a pull-based monitoring model.

Instead of the API continuously sending metrics to Prometheus, Prometheus periodically sends HTTP requests to the API's `/metrics` endpoint.

The API exposes the current metric values, and Prometheus collects and stores them as time-series data.

Grafana queries Prometheus to visualize these measurements through dashboards.

This separates the responsibilities:

- **FastAPI:** exposes application metrics.
- **Prometheus:** collects and stores metrics.
- **Grafana:** queries and visualizes metrics.

## Repository monitoring structure

```text
monitoring/
â”œâ”€â”€ prometheus/
â”‚   â””â”€â”€ prometheus.yml
â””â”€â”€ grafana/
    â”œâ”€â”€ dashboards/
    â”‚   â””â”€â”€ task-api-dashboard.json
    â””â”€â”€ provisioning/
        â”œâ”€â”€ datasources/
        â”‚   â””â”€â”€ prometheus.yml
        â””â”€â”€ dashboards/
            â””â”€â”€ dashboards.yml
```

## Secure remote monitoring access (AWS Academy)

For the EC2 deployment, Prometheus, Grafana, and Jaeger are accessed through AWS Systems Manager (SSM) port forwarding rather than public monitoring ingress rules. This avoids depending on a changing client public IP and keeps the monitoring interfaces off the public internet.

### Prerequisites

- Windows PowerShell 5.1.
- AWS CLI v2 and the AWS Session Manager plugin installed.
- The EC2 instance is running and managed by Systems Manager.
- Current AWS Academy temporary credentials are available in the PowerShell process as environment variables:
  - `AWS_ACCESS_KEY_ID`
  - `AWS_SECRET_ACCESS_KEY`
  - `AWS_SESSION_TOKEN`

Do not put temporary credentials in the script, repository, or command history. Obtain current credentials from AWS Academy and set them in the PowerShell window before launching the tunnels. Credentials expire with the lab session.

For an interactive setup that avoids typing secret values directly into PowerShell commands, dot-source the helper:

```powershell
. .\\scripts\\set-aws-credentials.ps1
```

It prompts for the access key, secret access key, and session token (the secret fields are hidden), validates the AWS identity, and stores the credentials only in the current PowerShell process. It does not write credentials to a file. After successful verification, launch the monitoring tunnels in the same window.

### Start all monitoring tunnels

From the repository root, run:

```powershell
.\scripts\start-monitoring.ps1
```

The script verifies the AWS identity and expected Learner Lab account, then starts one SSM port-forwarding session for each service:

| Service | Local URL | EC2 host port |
|---|---|---:|
| Prometheus | http://localhost:9091 | 9091 |
| Grafana | http://localhost:3301 | 3301 |
| Jaeger | http://localhost:16686 | 16686 |

Keep the three AWS CLI session windows open while using the dashboards. Close each session window or press `Ctrl+C` in it to stop its tunnel. Run the script again after a tunnel is stopped or the AWS credentials expire.

To launch the tunnels without automatically opening browser tabs:

```powershell
.\scripts\start-monitoring.ps1 -NoBrowser
```

### Network security

After confirming all three SSM tunnels work, remove the EC2 Security Group inbound rules for TCP ports `9091`, `3301`, and `16686`. Do not replace them with `0.0.0.0/0` rules. Keep only the inbound rules required by the application and your chosen administration method. SSM port forwarding uses the SSM agent's outbound connectivity and does not require inbound SSH.

