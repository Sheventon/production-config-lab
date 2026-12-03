#!/usr/bin/env bash
# Sourced by bootstrap or monitoring/install.sh; the caller owns its port forwards.
install_monitoring() {
  local chart="$ROOT/infra/charts/monitoring"
  secret_file monitoring grafana-admin "$STATE/credentials/grafana-admin"
  local values=(--set-string "images.grafana=$GRAFANA_IMAGE" --set-string "images.kubeStateMetrics=$KSM_IMAGE"
    --set-string "images.alertmanager=$ALERTMANAGER_IMAGE")
  helm show chart "$chart" | grep -Fxq "version: $MONITORING_CHART_VERSION" || fail 'Monitoring chart version mismatch'
  helm lint "$chart" "${values[@]}" >"$STATE/monitoring-lint.log"
  helm template lab-monitoring "$chart" -n monitoring "${values[@]}" >"$STATE/monitoring-render.yaml"
  lab_helm upgrade --install lab-monitoring "$chart" -n monitoring "${values[@]}" \
    --wait --timeout 5m >"$STATE/monitoring-helm.log" 2>&1 || fail 'Monitoring install failed; see monitoring-helm.log'
  forward monitoring svc/grafana 3000 "$STATE/monitoring-grafana-forward.log"
  "$ROOT/scripts/monitoring/credentials.py" "$FORWARD_URL"
}
