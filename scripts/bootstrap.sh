#!/usr/bin/env bash
# One-command setup of the whole local platform:
#   kind cluster -> Prometheus + Grafana -> Argo CD -> Argo CD Application for this repository.
# Safe to run again: every step is idempotent.
# Requirements: Docker running (Docker Desktop on Windows/macOS with WSL2 integration, or Docker Engine on Linux).
set -euo pipefail

KIND_VERSION="v0.33.0"
KUBECTL_VERSION="v1.36.1"
HELM_VERSION="v4.3.3"
ARGOCD_VERSION="v3.6.7"
KPS_CHART_VERSION="96.3.0"
CLUSTER_NAME="code-to-production"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN_DIR="${HOME}/.local/bin"
export PATH="${BIN_DIR}:${PATH}"

log()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m[x] %s\033[0m\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------- prerequisites
log "Checking Docker"
docker info >/dev/null 2>&1 || die "Docker is not running. Start Docker Desktop (enable WSL integration on Windows) and retry."

os="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$(uname -m)" in
  x86_64|amd64) arch=amd64 ;;
  arm64|aarch64) arch=arm64 ;;
  *) die "Unsupported CPU architecture: $(uname -m)" ;;
esac
mkdir -p "${BIN_DIR}"

install_tool() { # name url
  log "Installing $1 into ${BIN_DIR}"
  curl -fsSL "$2" -o "${BIN_DIR}/$1"
  chmod +x "${BIN_DIR}/$1"
}

command -v kind >/dev/null || install_tool kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-${os}-${arch}"
command -v kubectl >/dev/null || install_tool kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/${os}/${arch}/kubectl"
if ! command -v helm >/dev/null; then
  log "Installing helm into ${BIN_DIR}"
  tmp="$(mktemp -d)"
  curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-${os}-${arch}.tar.gz" | tar -xz -C "${tmp}"
  mv "${tmp}/${os}-${arch}/helm" "${BIN_DIR}/helm"
  rm -rf "${tmp}"
fi

# ---------------------------------------------------------------- repository URL for Argo CD
REPO_URL="$(git -C "${ROOT}" remote get-url origin 2>/dev/null || true)"
[[ -n "${REPO_URL}" ]] || die "No git remote 'origin'. Push this project to a public GitHub repository first."
if [[ "${REPO_URL}" =~ ^git@github\.com:(.+)$ ]]; then
  REPO_URL="https://github.com/${BASH_REMATCH[1]}"
fi
REPO_URL="${REPO_URL%.git}"
log "Argo CD will track ${REPO_URL} (branch main, path k8s/app)"

if grep -q "not-built-yet" "${ROOT}/k8s/app/kustomization.yaml"; then
  warn "k8s/app/kustomization.yaml still has no image tag."
  warn "Push to main, wait for the CI/CD workflow to finish, then 'git pull' before relying on the deployment."
fi

# ---------------------------------------------------------------- cluster
if grep -qx "${CLUSTER_NAME}" <<< "$(kind get clusters 2>/dev/null)"; then
  log "kind cluster '${CLUSTER_NAME}' already exists"
else
  log "Creating kind cluster '${CLUSTER_NAME}'"
  kind create cluster --config "${ROOT}/cluster/kind-config.yaml" --wait 120s
fi
kubectl config use-context "kind-${CLUSTER_NAME}" >/dev/null

# ---------------------------------------------------------------- Prometheus + Grafana
log "Installing kube-prometheus-stack ${KPS_CHART_VERSION} (Prometheus, Alertmanager, Grafana)"
helm upgrade --install monitoring oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  --version "${KPS_CHART_VERSION}" \
  --namespace monitoring --create-namespace \
  --values "${ROOT}/k8s/monitoring/values.yaml" \
  --wait --timeout 10m

# ---------------------------------------------------------------- Argo CD
log "Installing Argo CD ${ARGOCD_VERSION}"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply --server-side --force-conflicts -n argocd \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml" >/dev/null
kubectl -n argocd patch configmap argocd-cm --type merge --patch-file "${ROOT}/k8s/argocd/argocd-cm-patch.yaml"
kubectl -n argocd patch service argocd-server --patch-file "${ROOT}/k8s/argocd/argocd-server-service-patch.yaml"
kubectl -n argocd rollout restart statefulset/argocd-application-controller deployment/argocd-repo-server >/dev/null
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout 5m
for d in argocd-server argocd-repo-server argocd-redis; do
  kubectl -n argocd rollout status "deployment/${d}" --timeout 5m
done

log "Registering the taskapi Application"
sed "s|REPO_URL|${REPO_URL}|" "${ROOT}/k8s/argocd/application.yaml" | kubectl apply -f -

# ---------------------------------------------------------------- wait for the app
log "Waiting for Argo CD to deploy taskapi (up to 5 minutes)"
for _ in $(seq 1 60); do
  kubectl -n taskapi get deployment taskapi >/dev/null 2>&1 && break
  sleep 5
done
if kubectl -n taskapi rollout status deployment/taskapi --timeout 3m; then
  curl -fs http://localhost:8080/version && echo
else
  warn "taskapi is not ready yet. Check: kubectl -n taskapi get pods ; kubectl -n argocd get application taskapi"
  warn "If pods show ImagePullBackOff, make the GHCR package public (see README, step 3)."
fi

ARGO_PWD="$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 --decode)"
cat <<EOF

------------------------------------------------------------------
 Task API     http://localhost:8080/docs
 Grafana      http://localhost:3000   (admin / admin) -> Dashboards -> "Task API"
 Prometheus   http://localhost:9090   (Status -> Targets, Alerts)
 Argo CD      https://localhost:8443  (admin / ${ARGO_PWD})
------------------------------------------------------------------
EOF
