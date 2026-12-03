#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"

"$ROOT/scripts/preflight.sh"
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

python3 "$ROOT/scripts/deadline.py" 600 ./gradlew --no-daemon --console=plain :apps:demo-app:bootJar :apps:config-server:bootJar >"$STATE/build.log" 2>&1 ||
  fail "JAR build failed (see $STATE/build.log)"
image_key=$(shasum -a 256 apps/demo-app/build/libs/production-config-demo.jar apps/demo-app/Dockerfile |
  shasum -a 256 | cut -c 1-20)
tag="lab-$image_key"
business_image="production-config-demo:$tag"
if ! docker image inspect "$business_image" >/dev/null 2>&1; then
  python3 "$ROOT/scripts/deadline.py" 600 docker build -f apps/demo-app/Dockerfile -t "$business_image" . >"$STATE/docker-build.log" 2>&1 ||
    fail "Image build failed (see $STATE/docker-build.log)"
fi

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
python3 "$ROOT/scripts/deadline.py" 180 kind load docker-image "$business_image" --name "$LAB_CLUSTER" >"$STATE/image-load.log" 2>&1 ||
  fail "Could not preload the business image (see $STATE/image-load.log)"
kube apply -f infra/bootstrap/namespaces.yaml

credentials="$STATE/credentials"
secret_file demo operator-api "$credentials/operator-api"
secret_file platform postgres-superuser "$credentials/postgres"
secret_file platform business-db "$credentials/business-db"
if [[ -z "$(kube -n demo get secret business-db --ignore-not-found -o name)" ]]; then
  kube -n demo create secret generic business-db --from-file="password=$credentials/business-db" >/dev/null
else
  kube -n demo get secret business-db -o json | jq -jer '.data.password | @base64d' |
    cmp -s "$credentials/business-db" - || fail "Existing demo DB Secret differs from the platform Secret"
fi
kube -n platform create configmap wiremock-mappings --from-file=infra/wiremock/mappings   --dry-run=client -o yaml | kube apply -f -

source "$ROOT/scripts/lib/github-repos.sh"

kubectl kustomize repo-seeds/gitops >"$STATE/gitops-seed-render.yaml"
seed_repository gitops-demo "$ROOT/repo-seeds/gitops"
seed_repository config-demo "$ROOT/repo-seeds/config"

core_values=(--set-string "images.postgres=$POSTGRES_IMAGE"
  --set-string "images.wiremock=$WIREMOCK_IMAGE" --set-string "images.prometheus=$PROMETHEUS_IMAGE")
helm show chart infra/charts/lab-core | grep -Fxq "version: $LAB_CHART_VERSION" ||
  fail "lab-core chart version differs from versions.env"
helm lint infra/charts/lab-core "${core_values[@]}" >"$STATE/helm-lint.log"
helm template lab-core infra/charts/lab-core --namespace platform --version "$LAB_CHART_VERSION"   "${core_values[@]}" >"$STATE/lab-core-render.yaml"
lab_helm upgrade --install lab-core infra/charts/lab-core --namespace platform --version "$LAB_CHART_VERSION"   "${core_values[@]}" --wait --timeout 5m >"$STATE/helm-core.log" 2>&1 ||
  fail "Core infrastructure failed to become Ready (see $STATE/helm-core.log)"

forward platform svc/wiremock 8080 "$STATE/forward-wiremock.log"
wiremock_files_current() {
  kube -n platform exec deploy/wiremock -- cat /home/wiremock/mappings/status.json |
    cmp -s "$ROOT/infra/wiremock/mappings/status.json" -
}
wait_until 100 "WireMock ConfigMap projection" wiremock_files_current
http --fail -X POST "$FORWARD_URL/__admin/mappings/reset" >/dev/null
source "$ROOT/scripts/lib/config-bus.sh"
install_config_bus
source "$ROOT/scripts/lib/monitoring.sh"
install_monitoring
# Promote only the owned prod manifests, preserving unrelated live Git content.
repo="$REPOS/gitops-demo"
[[ "$(git -C "$repo" branch --show-current)" == main && -z "$(git -C "$repo" status --porcelain)" ]] ||
  fail "Baseline requires a clean main live clone"
git -C "$repo" merge --ff-only --quiet origin/main
[[ "$(git -C "$repo" rev-parse HEAD)" == "$(git -C "$repo" rev-parse origin/main)" ]] ||
  fail "Live clone contains unpublished commits"
cp "$ROOT/repo-seeds/gitops/base/deployment.yaml" "$repo/base/deployment.yaml"
cp "$ROOT/repo-seeds/gitops/base/service.yaml" "$repo/base/service.yaml"
cp "$ROOT/repo-seeds/gitops/kustomization.yaml" "$repo/kustomization.yaml"
sed "s/^    newTag: bootstrap$/    newTag: $tag/" "$ROOT/repo-seeds/gitops/overlays/prod/kustomization.yaml" >"$repo/overlays/prod/kustomization.yaml"
kubectl kustomize "$repo" >"$STATE/gitops-render.yaml"
cp "$ROOT/repo-seeds/gitops/overlays/prod/bus-secret.yaml" "$repo/overlays/prod/bus-secret.yaml"
git -C "$repo" add overlays/prod/bus-secret.yaml base/deployment.yaml base/service.yaml kustomization.yaml overlays/prod/kustomization.yaml
if ! git -C "$repo" diff --cached --quiet; then
  git -C "$repo" -c user.name=config-lab -c user.email=config-lab@example.invalid -c commit.gpgSign=false commit -m 'Prepare v3 prod Config Client and Bus'
  assert_lab
  github_git -C "$repo" push "$GITOPS_REPO" HEAD:main
  github_git -C "$repo" fetch "$GITOPS_REPO" main:refs/remotes/origin/main
fi
git -C "$REPOS/gitops-demo" show origin/main:overlays/prod/kustomization.yaml |
  grep -Fxq "    newTag: $tag" ||
  fail "GitOps main pins a different business image. Existing Git history was preserved."
kubectl kustomize "$REPOS/gitops-demo" >"$STATE/gitops-render.yaml"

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

RUN_ID="boot-$(date -u +%Y%m%d%H%M%S)" "$ROOT/scripts/reset.sh"
"$ROOT/scripts/verify.sh"
