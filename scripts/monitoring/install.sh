#!/usr/bin/env bash
source "$(dirname "$0")/../lib/lab.sh"
bind_lab
trap stop_forwards EXIT
# Upgrade existing Prometheus configuration without touching business Git or application Pods.
core_values=(--set-string "images.postgres=$POSTGRES_IMAGE" --set-string "images.wiremock=$WIREMOCK_IMAGE"
  --set-string "images.prometheus=$PROMETHEUS_IMAGE")
helm lint "$ROOT/infra/charts/lab-core" "${core_values[@]}" >"$STATE/helm-lint.log"
helm template lab-core "$ROOT/infra/charts/lab-core" -n platform "${core_values[@]}" >"$STATE/lab-core-render.yaml"
lab_helm upgrade --install lab-core "$ROOT/infra/charts/lab-core" -n platform "${core_values[@]}" --wait --timeout 5m >"$STATE/helm-core.log" 2>&1
source "$ROOT/scripts/lib/monitoring.sh"
install_monitoring
