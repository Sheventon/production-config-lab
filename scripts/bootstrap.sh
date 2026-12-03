#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"

source "$ROOT/scripts/lib/registry.sh"
source "$ROOT/scripts/lib/local-access.sh"
source "$ROOT/scripts/lib/github-repos.sh"
source "$ROOT/scripts/lib/http-env.sh"
source "$ROOT/scripts/lib/pause.sh"
check_access_lock
resume_nodes
SKIP_JAVA=1 "$ROOT/scripts/preflight.sh"
mkdir -p "$STATE"/{charts,credentials} "$REPOS"
lock="$STATE/bootstrap.lock"
mkdir "$lock" 2>/dev/null || fail "Another bootstrap is active (lock $lock)"
cleanup() {
  stop_forwards
  rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cd "$ROOT"

ensure_registry
read_release
# Only read/fast-forward existing remotes; seeding and promotion are explicit release operations.
sync_repository gitops-demo
sync_repository config-demo
kubectl kustomize "$REPOS/gitops-demo" >"$STATE/gitops-render.yaml"
# Rendered application must refer to a digest available on this machine.
current_image=$(awk '/^[[:space:]]*image: localhost:5001\/production-config-demo@sha256:/ {print $2}' "$STATE/gitops-render.yaml")
registry_has "$current_image" || fail 'Live GitOps image is not available in local Registry. Run make release explicitly.'

if [[ ! -e "$LAB_KUBECONFIG" ]]; then
  kind get clusters >"$STATE/existing-kind-clusters.txt"
  if grep -Fxq "$LAB_CLUSTER" "$STATE/existing-kind-clusters.txt"; then
    fail "Refusing to attach to an existing cluster without its dedicated kubeconfig"
  fi
  docker_memory=$(docker info --format '{{.MemTotal}}')
  kind_config=infra/kind/cluster.yaml
  if (( docker_memory < 12884901888 )); then
    kind_config=infra/kind/cluster-single.yaml
  fi
  printf 'Creating dedicated cluster %s from %s\n' "$LAB_CLUSTER" "$kind_config"
  python3 "$ROOT/scripts/deadline.py" 600 kind create cluster --name "$LAB_CLUSTER" --config "$kind_config" --image "$KIND_NODE_IMAGE"     --kubeconfig "$LAB_KUBECONFIG" --wait 150s >"$STATE/kind.log" 2>&1 ||
    fail "kind bootstrap failed (see $STATE/kind.log)"
fi
bind_lab
assert_lab
connect_registry
kube apply -f infra/bootstrap/namespaces.yaml

credentials="$STATE/credentials"
secret_file demo operator-api "$credentials/operator-api"
install_http_environment
secret_file platform postgres-superuser "$credentials/postgres"
secret_file platform business-db "$credentials/business-db"
if [[ -z "$(kube -n demo get secret business-db --ignore-not-found -o name)" ]]; then
  kube -n demo create secret generic business-db --from-file="password=$credentials/business-db" >/dev/null
else
  kube -n demo get secret business-db -o json | jq -jer '.data.password | @base64d' |
    cmp -s "$credentials/business-db" - || fail "Existing demo DB Secret differs from the platform Secret"
fi
kube -n platform create configmap wiremock-mappings --from-file=infra/wiremock/mappings   --dry-run=client -o yaml | kube apply -f -

core_values=(--set-string "images.postgres=$POSTGRES_IMAGE"
  --set-string "images.wiremock=$WIREMOCK_IMAGE" --set-string "images.prometheus=$PROMETHEUS_IMAGE")
helm show chart infra/charts/lab-core | grep -Fxq "version: $LAB_CHART_VERSION" ||
  fail "lab-core chart version differs from versions.env"
helm lint infra/charts/lab-core "${core_values[@]}" >"$STATE/helm-lint.log"
helm template lab-core infra/charts/lab-core --namespace platform --version "$LAB_CHART_VERSION"   "${core_values[@]}" >"$STATE/lab-core-render.yaml"
lab_helm upgrade --install lab-core infra/charts/lab-core --namespace platform --version "$LAB_CHART_VERSION"   "${core_values[@]}" --wait --timeout 5m >"$STATE/helm-core.log" 2>&1 ||
  fail "Core infrastructure failed to become Ready (see $STATE/helm-core.log)"

# Do not reset WireMock on up: fault restoration belongs to demo cleanup/reset.
source "$ROOT/scripts/lib/config-bus.sh"
install_config_bus
source "$ROOT/scripts/lib/monitoring.sh"
install_monitoring
# Public GitHub repositories are read anonymously. Remove old password keys too.
printf '%s' "$GITOPS_REPO" >"$credentials/gitops-url"
kube -n argocd create secret generic gitops-repository \
  --from-file="url=$credentials/gitops-url" --dry-run=client -o yaml |
  kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml |
  kube apply -f - >/dev/null
kube -n argocd patch secret gitops-repository --type=merge \
  -p '{"data":{"username":null,"password":null}}' >/dev/null
kube apply -f infra/bootstrap/argo-access.yaml

argo_chart="$STATE/charts/argo-cd-$ARGO_CHART_VERSION.tgz"
if [[ ! -f "$argo_chart" ]]; then
  curl -q -fsSL --max-time 90 -o "$argo_chart.part" \
    "https://github.com/argoproj/argo-helm/releases/download/argo-cd-$ARGO_CHART_VERSION/argo-cd-$ARGO_CHART_VERSION.tgz"
  mv "$argo_chart.part" "$argo_chart"
fi
printf '%s  %s\n' "$ARGO_CHART_SHA256" "$argo_chart" | shasum -a 256 -c
helm lint "$argo_chart" -f infra/charts/argo-cd-values.yaml >>"$STATE/helm-lint.log"
helm template argocd "$argo_chart" -n argocd --include-crds -f infra/charts/argo-cd-values.yaml \
  >"$STATE/argo-render.yaml"
lab_helm upgrade --install argocd "$argo_chart" --namespace argocd -f infra/charts/argo-cd-values.yaml \
  --wait --wait-for-jobs --timeout 6m >"$STATE/helm-argo.log" 2>&1 ||
  fail "Argo CD install failed (see $STATE/helm-argo.log)"
kube -n argocd apply -f infra/bootstrap/argo-application.yaml

expected=$(git -C "$REPOS/gitops-demo" rev-parse HEAD)
argo_current() {
  kube -n argocd get application production-config-demo -o json | jq -e --arg sha "$expected" '
    .status.sync.revision==$sha and .status.sync.status=="Synced" and .status.health.status=="Healthy"' >/dev/null
}
wait_until 240 'Argo CD Synced/Healthy at current Git SHA' argo_current
kube -n demo --request-timeout=180s rollout status deploy/production-config-demo --timeout=160s
install_local_services
start_access
printf 'Lab ready. App http://127.0.0.1:18080 | Grafana http://127.0.0.1:13000 | Argo https://127.0.0.1:18443 | Config http://127.0.0.1:18888\n'
