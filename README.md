# From Code to Production – Task API

ESOF401 Software Deployment & Maintenance – Final Assignment.

A small REST API (FastAPI) that goes from `git push` to a running, monitored Kubernetes deployment with no manual step:

| Stage | Tool | Where it is configured |
|---|---|---|
| Package | **Docker** (multi-stage, non-root image) | `Dockerfile`, `.dockerignore` |
| Build, test & deliver | **GitHub Actions** → GitHub Container Registry | `.github/workflows/ci-cd.yml` |
| Observe | **Prometheus + Grafana** (kube-prometheus-stack) | `k8s/app/servicemonitor.yaml`, `prometheusrule.yaml`, `grafana-dashboard.yaml`, `k8s/monitoring/values.yaml` |
| Deploy (bonus 4th tool) | **Argo CD** (GitOps) on Kubernetes (kind) | `k8s/argocd/`, `k8s/app/kustomization.yaml`, `cluster/kind-config.yaml` |
| Maintain | Dependabot (weekly dependency PRs) | `.github/dependabot.yml` |

## Architecture

```mermaid
flowchart LR
    dev([Developer]) -- git push --> gh[(GitHub repo)]
    gh -- triggers --> ci

    subgraph ci [GitHub Actions]
        t[Lint + tests] --> b[Build image + smoke test] --> p[Push to GHCR] --> m[Commit new tag to k8s/app/kustomization.yaml]
    end

    p --> ghcr[(ghcr.io image registry)]
    m -- "[skip ci] commit" --> gh

    subgraph kind [Local Kubernetes cluster - kind]
        argo[Argo CD] -- sync --> app[taskapi Deployment x2]
        prom[Prometheus] -- scrape /metrics every 15s --> app
        prom --> graf[Grafana dashboard]
        prom --> alerts[Alert rules]
    end

    argo -- polls every 60s --> gh
    app -- pulls image --> ghcr
```

Every deployment is traceable by one commit SHA: workflow run → image tag `sha-xxxxxxx` → `GET /version` → "Running version" panel in Grafana.

## API

| Method | Path | Description |
|---|---|---|
| GET | `/health` | Liveness/readiness probe |
| GET | `/version` | Commit SHA the image was built from |
| GET | `/metrics` | Prometheus metrics |
| GET / POST | `/api/tasks` | List / create tasks (`{"title": "..."}`) |
| GET / PATCH / DELETE | `/api/tasks/{id}` | Read / mark done (`{"done": true}`) / delete |
| GET | `/debug/error` | Always returns 500 – used only to demonstrate alerting |

Interactive docs: `http://localhost:8080/docs`. Data is kept in memory on purpose (the subject is the pipeline, not persistence).

## Prerequisites

- 16 GB RAM recommended (the cluster uses about 4–6 GB). In Docker Desktop give Docker at least 6 GB.
- **macOS (Intel or Apple Silicon):** Docker Desktop, commands run in Terminal. The pipeline publishes both amd64 and arm64 images.
- **Windows:** Docker Desktop with *Settings → Resources → WSL integration* enabled for your Ubuntu distro. Run every command below inside the WSL Ubuntu terminal.
- **Linux:** Docker Engine or Docker Desktop.
- git and a GitHub account. `kind`, `kubectl` and `helm`: on macOS `brew install kind kubectl helm`; otherwise the bootstrap script installs pinned versions if they are missing.

## Run it

### 1. Push to your own public repository

```bash
git remote add origin https://github.com/<your-user>/code-to-production.git
git push -u origin main
```

The **CI/CD** workflow starts automatically (Actions tab). When it is green, it has pushed the image to GHCR and committed the new image tag to `k8s/app/kustomization.yaml`.

### 2. Make the container image public (one time)

GitHub creates new packages as private, and the local cluster has no credentials to pull them.
GitHub → your profile → **Packages** → `code-to-production` → **Package settings** → **Change visibility** → **Public**.

### 3. Start the platform

```bash
git pull                       # fetch the tag commit made by the pipeline
./scripts/bootstrap.sh         # ~5–10 minutes the first time
```

At the end the script prints:

| Service | URL | Login |
|---|---|---|
| Task API | http://localhost:8080/docs | – |
| Grafana | http://localhost:3000 | admin / admin → Dashboards → *Task API* |
| Prometheus | http://localhost:9090 | Status → Targets, Alerts |
| Argo CD | https://localhost:8443 | admin / printed password (accept the self-signed certificate) |

### 4. End-to-end demonstration

```bash
./scripts/demo.sh watch               # terminal 1: shows the running version, prints a line when it changes
./scripts/demo.sh traffic 600         # terminal 2: background traffic for the dashboard
```

Then change something visible, e.g. the `title` in `app/main.py`, and:

```bash
git commit -am "demo: change API title" && git push
```

Within about 3–5 minutes: the workflow turns green → Argo CD shows the new sync → terminal 1 prints the new SHA → Grafana's *Running version* panel switches to the same SHA.

Alerting demo: `./scripts/demo.sh errors 300` → after 1–2 minutes `TaskApiHighErrorRate` is *Firing* in Prometheus → Alerts.

### 5. Clean up

```bash
./scripts/teardown.sh
```

## Local development without Kubernetes

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
pytest -v && ruff check .
docker compose up --build             # http://localhost:8000/docs
```

## Repository layout

```
app/                  FastAPI application (main.py, metrics.py, store.py)
tests/                pytest unit tests
Dockerfile            multi-stage image build
compose.yaml          one-container local run
.github/workflows/    CI/CD pipeline
.github/dependabot.yml
cluster/              kind cluster definition (port mappings)
k8s/app/              Kubernetes manifests synced by Argo CD (Kustomize)
k8s/argocd/           Argo CD Application and small config patches
k8s/monitoring/       Helm values for kube-prometheus-stack
scripts/              bootstrap / demo / teardown
docs/                 design notes
```

## Troubleshooting

| Symptom | Fix |
|---|---|
| Pods in `ImagePullBackOff` | Step 2: make the GHCR package public. Check the tag in `k8s/app/kustomization.yaml` is not `not-built-yet`. |
| `docker info` fails in WSL | Docker Desktop → Settings → Resources → WSL integration → enable your distro, restart the terminal. |
| Port 8080/3000/9090/8443 already in use | Stop the other program, or change `hostPort` in `cluster/kind-config.yaml` and recreate the cluster. |
| Argo CD shows *OutOfSync* for a minute after a push | Normal: it checks Git every 60 s. Press *Refresh* in the UI to check immediately. |
| Helm install times out | Docker has too little memory; raise it to 6 GB+ and run the bootstrap script again. |

## Pinned versions

kind v0.33.0 (Kubernetes v1.37.0) · kubectl v1.36.1 · Helm v4.3.3 · Argo CD v3.6.7 · kube-prometheus-stack 96.3.0 · Python 3.13 · FastAPI 0.168.1
