#!/usr/bin/env bash
source "$(dirname "$0")/../lib/lab.sh"
bind_lab
[[ "${RUN_ID:-}" =~ ^[a-z0-9-]{1,40}$ ]] || fail 'Set RUN_ID'
E="$ROOT/artifacts/$RUN_ID/monitoring"
mkdir -p "$E"
trap stop_forwards EXIT
kube -n demo get pods -l app.kubernetes.io/name=production-config-demo -o json >"$E/business-inventory.json"
auth=$(mktemp "$STATE/monitoring-auth.XXXXXX")
trap 'rm -f "$auth"; stop_forwards' EXIT
printf 'header = "Authorization: Bearer %s"\n' "$(cat "$STATE/credentials/operator-api")" >"$auth"
while read -r pod; do
  forward demo "pod/$pod" 8080 "$E/forward-$pod.log"
  http --fail "$FORWARD_URL/actuator/prometheus" >"$E/metrics-$pod.txt"
  http --fail --config "$auth" "$FORWARD_URL/internal/demo/state" >"$E/state-$pod.json"
done < <(jq -r '.items[].metadata.name' "$E/business-inventory.json")
kube -n platform get pods -o json >"$E/platform-inventory.json"
kube -n monitoring get pods -o json >"$E/monitoring-inventory.json"
kube -n monitoring exec deploy/alertmanager -- amtool check-config /etc/alertmanager/alertmanager.yml >"$E/amtool.log" 2>&1
kube -n monitoring logs deploy/kube-state-metrics --since=15m >"$E/ksm.log"
