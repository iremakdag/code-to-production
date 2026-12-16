# Design: From Code to Production (ESOF401 Final)

## Intent
Package, deploy and observe a small application with a fully automated,
reproducible pipeline, so that a single `git push` results in a new version
running on Kubernetes and visible in the monitoring dashboard.
Success = every row of the grading table is covered with evidence (100/100),
plus the optional 4th tool as a safety margin.

## Goals
- Small but real REST API with tests, health and metrics endpoints.
- Three graded tools, each with a non-default, explained configuration:
  1. **Docker** – packaging (multi-stage, non-root, pinned base image).
  2. **GitHub Actions** – CI/CD (lint, test, build, push to GHCR, update deploy manifest).
  3. **Prometheus + Grafana** – observability (custom metrics, dashboard, alert rules).
- Bonus 4th tool: **Argo CD** on Kubernetes (kind) – GitOps deployment.
- One end-to-end demo traceable by a single commit SHA (pipeline log → image tag → `/version` → Grafana).
- Anyone can reproduce the setup with one bootstrap script on a laptop.

## Non-goals
- Persistent database, authentication, public internet exposure.
- Production-grade HA / multi-node cluster.

## Constraints
- Free: no cloud account or credit card.
- Runs on a Windows laptop with Docker Desktop + WSL2 (also works on Linux/macOS).
- Public GitHub repository (required by the assignment).

## Approaches considered
| Approach | Trade-off | Decision |
|---|---|---|
| A. Local Kubernetes (kind) + Argo CD (GitOps) | Free, fully reproducible, no public URL, needs ~8 GB free RAM | **Chosen** |
| B. Free cloud VM (Azure for Students) + docker compose, deploy over SSH | Public URL, but needs an account and secrets; harder for the grader to reproduce | Rejected |
| C. PaaS (Render/Railway) | Simplest deploy, but Prometheus cannot scrape it; observability weak | Rejected |

## Architecture (summary)
Developer → `git push` → GitHub Actions (lint, test → build image → push `ghcr.io/<owner>/<repo>:sha-xxxxxxx`
→ commit new tag to `k8s/app/kustomization.yaml`) → Argo CD (polls repo, syncs) → kind cluster
(namespace `taskapi`, 2 replicas) → Prometheus (ServiceMonitor scrapes `/metrics`) → Grafana dashboard + alert rules.

## Left to the builder
Exact metric names, dashboard panels, local ports.
