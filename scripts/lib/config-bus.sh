#!/usr/bin/env bash
# Sourced after lab-core and the GitHub repositories are ready.
install_config_bus() {
  secret_file platform rabbit-bus "$credentials/rabbit-bus"
  kube -n platform create secret generic config-operator --from-file="password=$credentials/operator-api" \
    --dry-run=client -o yaml | kube apply -f - >/dev/null
  if [[ -z "$(kube -n demo get secret rabbit-bus --ignore-not-found -o name)" ]]; then
    kube -n demo create secret generic rabbit-bus --from-file="password=$credentials/rabbit-bus" >/dev/null
  else
    kube -n demo get secret rabbit-bus -o json | jq -jer '.data.password | @base64d' |
      cmp -s "$credentials/rabbit-bus" - || fail "RabbitMQ Secret mismatch between namespaces"
  fi
  local chart=infra/charts/config-bus key server_image
  key=$(shasum -a 256 apps/config-server/build/libs/config-server.jar apps/config-server/Dockerfile |
    shasum -a 256 | cut -c 1-20)
  server_image="config-lab-server:lab-$key"
  if ! docker image inspect "$server_image" >/dev/null 2>&1; then
    python3 "$ROOT/scripts/deadline.py" 600 docker build -f apps/config-server/Dockerfile -t "$server_image" . >"$STATE/config-server-image.log" 2>&1
  fi
  assert_lab
  python3 "$ROOT/scripts/deadline.py" 180 kind load docker-image "$server_image" --name "$LAB_CLUSTER" >"$STATE/config-server-load.log" 2>&1
  helm show chart "$chart" | grep -Fxq "version: $CONFIG_BUS_CHART_VERSION" || fail "Unexpected Config Bus chart version"
  local values=(--set-string "images.rabbitmq=$RABBITMQ_IMAGE" --set-string "images.configServer=$server_image")
  helm lint "$chart" "${values[@]}" >"$STATE/config-bus-lint.log"
  helm template config-bus "$chart" --namespace platform "${values[@]}" >"$STATE/config-bus-render.yaml"
  lab_helm upgrade --install config-bus "$chart" --namespace platform "${values[@]}" \
    --wait --timeout 5m >"$STATE/config-bus-helm.log" 2>&1 ||
    fail "Config Server or RabbitMQ did not become Ready (see $STATE/config-bus-helm.log)"
  forward platform svc/config-server 8888 "$STATE/config-server-forward.log"
  http --fail "$FORWARD_URL/production-config-demo/prod/main" |
    jq -e 'select(.version|test("^[a-f0-9]{40}$")) |
      {version,revision:[.propertySources[].source["demo.status-policy.revision"] | select(. != null)][0]}' \
    >"$STATE/config-server-baseline.json"
}
