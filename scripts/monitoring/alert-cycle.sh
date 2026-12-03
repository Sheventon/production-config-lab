#!/usr/bin/env bash
source "$(dirname "$0")/../lib/lab.sh"
bind_lab
[[ "${RUN_ID:-}" =~ ^[a-z0-9-]{1,40}$ ]] || fail 'Set RUN_ID'
E="$ROOT/artifacts/$RUN_ID/monitoring/alert-cycle"
mkdir -p "$E"
restored=false
cleanup() {
  if [[ "$restored" == false ]]; then kube -n platform exec rabbitmq-0 -- rabbitmqctl start_app >>"$E/emergency-recovery.log" 2>&1 || true; fi
  stop_forwards
}
trap cleanup EXIT
forward monitoring svc/prometheus 9090 "$E/prometheus-forward.log"
prom=$FORWARD_URL
forward monitoring svc/alertmanager 9093 "$E/alertmanager-forward.log"
am=$FORWARD_URL
http --fail "$am/api/v2/alerts" >"$E/before.json"
http --fail "$am/metrics" >"$E/metrics-before.txt"
kube -n platform get pod rabbitmq-0 -o json | jq '{uid:.metadata.uid,restarts:.status.containerStatuses[0].restartCount}' >"$E/rabbit-before.json"
printf '%s\n' "$(jq -n now)" >"$E/fault-at.json"
kube -n platform exec rabbitmq-0 -- rabbitmqctl stop_app >"$E/stop-app.log" 2>&1
firing() {
  http --fail "$prom/api/v1/alerts" >"$E/prometheus-firing.json"
  http --fail "$am/api/v2/alerts" >"$E/alertmanager-firing.json"
  jq -e 'any(.data.alerts[];.labels.alertname=="LabRabbitUnavailable" and .state=="firing")' "$E/prometheus-firing.json" >/dev/null &&
    jq -e 'any(.[];.labels.alertname=="LabRabbitUnavailable" and .status.state=="active")' "$E/alertmanager-firing.json" >/dev/null
}
wait_until 90 'real RabbitMQ alert firing in Prometheus and Alertmanager' firing
printf '%s\n' "$(jq -n now)" >"$E/firing-observed-at.json"
kube -n platform exec rabbitmq-0 -- rabbitmqctl start_app >"$E/start-app.log" 2>&1
restored=true
printf '%s\n' "$(jq -n now)" >"$E/recovered-at.json"
resolved() {
  http --fail "$prom/api/v1/alerts" >"$E/prometheus-recovered.json"
  http --fail "$am/api/v2/alerts" >"$E/alertmanager-recovered.json"
  jq -e 'all(.data.alerts[];.labels.alertname!="LabRabbitUnavailable")' "$E/prometheus-recovered.json" >/dev/null &&
    jq -e 'all(.[];.labels.alertname!="LabRabbitUnavailable")' "$E/alertmanager-recovered.json" >/dev/null
}
wait_until 90 'alert recovery in both Prometheus and Alertmanager' resolved
http --fail "$am/metrics" >"$E/metrics-after.txt"
kube -n platform get pod rabbitmq-0 -o json | jq '{uid:.metadata.uid,restarts:.status.containerStatuses[0].restartCount}' >"$E/rabbit-after.json"
cmp -s "$E/rabbit-before.json" "$E/rabbit-after.json" || fail 'RabbitMQ Pod replaced/restarted during the controlled fault'
jq -n --slurpfile start "$E/fault-at.json" --slurpfile firing "$E/firing-observed-at.json" --slurpfile restore "$E/recovered-at.json" \
  '{status:"PASS",fault:"rabbitmqctl stop_app/start_app",faultAt:$start[0],firingObservedAt:$firing[0],recoveryActionAt:$restore[0],businessPodsUntouched:true}' >"$E/verification.json"
printf 'PASS: real RabbitMQ readiness alert fired and recovered in Alertmanager; Pod unchanged\n'
