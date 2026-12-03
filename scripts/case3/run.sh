#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
source "$ROOT/scripts/case3/load.sh"
action=${1:-}
case "$action" in demo|prepare|disable|enable|verify|rollback|load|load-wait|window|results|e2e) ;; *) fail 'Unknown case3 action';; esac
if [[ "$action" == prepare || "$action" == e2e || "$action" == demo ]]; then [[ ! -e "$E" ]] || fail 'Use a fresh RUN_ID'
else [[ -s "$E/before.json" ]] || fail 'Run case3-prepare first'; fi
open_lab
lock="$STATE/case3/action.lock"
mkdir "$lock" || fail 'Another case3 action is running'
trap 'cleanup; rmdir "$lock"' EXIT

seed_backlog() {
  local rows=$1 remaining chunk
  [[ "$rows" =~ ^[1-9][0-9]{4,6}$ ]] && (( rows>=10000 && rows<=2000000 )) || fail 'SEED_ROWS must be 10000..2000000'
  # `rows` is a target pending backlog, not an unconditional INSERT count.
  local pending inserted
  pending=$(jq -er '.pending' "$E/database-before-seed.json")
  remaining=$(( rows > pending ? rows - pending : 0 ))
  inserted=$remaining
  while ((remaining>0)); do
    chunk=$((remaining>100000 ? 100000 : remaining))
    kube -n platform exec postgres-0 -- psql -X -U configlab -d configlab -At -v ON_ERROR_STOP=1 -c \
      "SET statement_timeout='30s'; INSERT INTO orders SELECT gen_random_uuid(), (ARRAY['BOOKS','ELECTRONICS','HOME'])[1+(i%3)], 1, 100+(i%100), clock_timestamp(), false FROM generate_series(1,$chunk) AS i;" >>"$E/seed.log"
    remaining=$((remaining-chunk))
  done
  jq -nc --argjson rows "$inserted" --argjson epoch "$(clock)" \
    '{seedRows:$rows,completedAt:$epoch,synthetic:true,source:"bounded preparation SQL, excluded from HTTP committed counter"}' >>"$E/seed-events.ndjson"
  if [[ ! -s "$E/seed.json" ]]; then tail -1 "$E/seed-events.ndjson" >"$E/seed.json"; fi
}

prepare() {
  bash "$ROOT/scripts/demo-orders.sh" pause
  flag_put false prepare-pause
  wait_until 20 'both flag caches OFF before bounded seed' converged false "$(jq -er .revision "$E/prepare-pause-flag.json")"
  wait_until 15 'preparation drain' drained
  database "$E/database-before-seed.json"
  seed_backlog "${SEED_ROWS:-1500000}"
  flag_put true prepare
  verify_flag true prepare
  capture "$E/before.json"
  database "$E/database-prepared.json"
  jq -s '[.[].seedRows]|add' "$E/seed-events.ndjson" >"$E/prepared-seed-row-count.json"
  jq -e '.pending>0' "$E/database-prepared.json" >/dev/null || fail 'Backlog exhausted before measurement'
  kube -n demo get deployment "$APP" -o json >"$E/deployment.json"
  cm=$(jq -er '.spec.template.spec.containers[0].envFrom[0].configMapRef.name' "$E/deployment.json")
  kube -n demo get configmap "$cm" -o json | jq '{name:.metadata.name,data}' >"$E/startup-profile.json"
  printf 'Case3 prepared with real backlog and progress on both JVMs. RUN_ID=%s\n' "$RUN_ID"
}

database_cpu() {
  local node
  node=$(kube -n platform get pod postgres-0 -o jsonpath='{.spec.nodeName}')
  docker exec "$node" crictl stats -o json | jq -e '[.stats[]|select(.attributes.metadata.name=="postgres")|
    {containerId:.attributes.id,timestampNs:.cpu.timestamp,cpuNs:.cpu.usageCoreNanoSeconds.value,
     memoryBytes:.memory.workingSetBytes.value}]|select(length==1)|.[0]' >"$1"
}

window() {
  local label=$1 seconds=${WINDOW_SECONDS:-20} begin end deadline
  [[ "$seconds" =~ ^[0-9]{2}$ ]] && ((seconds>=15 && seconds<=60)) || fail 'WINDOW_SECONDS must be 15..60'
  [[ ! -e "$E/window-$label.json" ]] || fail "Window already captured; use a fresh RUN_ID"
  database_cpu "$E/$label-db-cpu-before.json"
  begin=$(clock)
  deadline=$((SECONDS+seconds))
  while ((SECONDS<deadline)); do
    capture "$WORK/window.json"
    jq -nc --arg phase "$label" --argjson epoch "$(clock)" --slurpfile pods "$WORK/window.json" \
      '{phase:$phase,epoch:$epoch,pods:$pods[0]}' >>"$E/windows.ndjson"
    sleep 2
  done
  end=$(clock)
  database_cpu "$E/$label-db-cpu-after.json"
  jq -n --arg phase "$label" --argjson begin "$begin" --argjson end "$end" '{phase:$phase,begin:$begin,end:$end}' >"$E/window-$label.json"
  database "$E/database-$label.json"
  if [[ "$label" != off ]]; then jq -e '.pending>0' "$E/database-$label.json" >/dev/null || fail 'Backlog exhausted in a required ON window'; fi
  local name
  for name in $(jq -r '.[].name' "$WORK/pods.json"); do
    http --fail "$(cat "$WORK/$name-$$.url")/actuator/prometheus" |
      awk '/^(demo_flag_|demo_report_|hikaricp_|process_cpu_usage)/' >"$E/$label-$name.prom"
  done
  local query
  for metric in pending acquire batch orders; do
    case "$metric" in
      orders) query='increase(demo_orders_committed_total{job="demo-app"}[20s])';;
      pending) query='max_over_time(hikaricp_connections_pending{job="demo-app"}[20s])';;
      acquire) query='rate(hikaricp_connections_acquire_seconds_sum{job="demo-app"}[20s])/rate(hikaricp_connections_acquire_seconds_count{job="demo-app"}[20s])';;
      batch) query='rate(demo_report_batch_duration_seconds_sum{job="demo-app"}[20s])/rate(demo_report_batch_duration_seconds_count{job="demo-app"}[20s])';;
    esac
    query=${query//20s/${seconds}s}
    http --fail --get --data-urlencode "query=$query" --data-urlencode "time=$end" "$prometheus/api/v1/query" >"$E/$label-$metric-query.json"
    jq -e '.status=="success"' "$E/$label-$metric-query.json" >/dev/null
  done
}

rollback() {
  flag_put true rollback
  verify_flag true rollback false
}

await_operator_flag() {
  local enabled=$1 label=$2 deadline=$((SECONDS+75)) revision
  local previous="$E/prepare-flag.json"
  [[ "$label" != on ]] || previous="$E/off-flag.json"
  revision=$(jq -er .revision "$previous")
  while :; do
    http --fail --config "$OPERATOR_CURL" "$service/internal/admin/flags/report-generation-enabled" >"$WORK/demo-flag.json"
    if jq -e --argjson desired "$enabled" --argjson prior "$revision" '.enabled==$desired and .revision>$prior' "$WORK/demo-flag.json" >/dev/null; then break; fi
    ((SECONDS<deadline)) || fail 'Timed out waiting for manual flag PUT'
    sleep 1
  done
  cp "$WORK/demo-flag.json" "$E/$label-flag.json"
  jq -n --argjson t0 "$(clock)" '{t0:$t0,t0Meaning:"first observed authoritative flag state; PUT acknowledgement unknown",markerLagSeconds:null}' >"$E/$label-ack.json"
  source "$ROOT/scripts/lib/annotations.sh"
  lab_annotate "$E" case3 "flag_$label" "$(jq -r .t0 "$E/$label-ack.json")" "Flag $enabled observed; exact PUT acknowledgement unknown"
  verify_flag "$enabled" "$label"
  jq '.+{ackLatencyStatus:"NOT RUN",markerLagSeconds:null,observedToAllSeconds:.convergenceSeconds,observedToDrainSeconds:.drainSeconds,convergenceSeconds:null,drainSeconds:null}' "$E/$label-timing.json" >"$E/$label-timing.tmp"
  mv "$E/$label-timing.tmp" "$E/$label-timing.json"
}

interactive_demo() {
  prepare
  case3_load_start
  printf 'Dashboard: http://127.0.0.1:13000/d/lab-flags\nCollecting ON baseline; do not toggle yet.\n'
  window on-before
  printf 'Now disable the flag using http/case3-flags.http.\n'
  await_operator_flag false off
  window off
  printf 'OFF verified and drained. Now enable the flag using http/case3-flags.http.\n'
  await_operator_flag true on
  window on-after
  capture "$E/demo-final.json"
  database "$E/demo-database-final.json"
  kube -n demo get job "$JOB" -o json | jq -e '(.status.active//0)==1' >/dev/null || fail 'Load expired before demo completed'
  printf 'ON/OFF/ON functional checks complete. Compare measured windows and Grafana; improvement is not assumed.\n'
}

case "$action" in
 demo) interactive_demo;;
 prepare) prepare;;
 disable) flag_put false off;;
 enable) flag_put true on;;
 verify)
   [[ "${ENABLED:-}" == true || "${ENABLED:-}" == false ]] || fail 'Set ENABLED=true|false'
   if [[ "$ENABLED" == true ]]; then label=on; else label=off; fi
   if [[ "${MANUAL:-0}" == 1 ]]; then
     http --fail --config "$OPERATOR_CURL" "$service/internal/admin/flags/report-generation-enabled" >"$E/$label-flag.json"
     jq -n --argjson t0 "$(clock)" '{t0:$t0,t0Meaning:"verification marker after manual PUT; actual ack time unknown"}' >"$E/$label-ack.json"
     source "$ROOT/scripts/lib/annotations.sh"
     event=flag_off; [[ "$ENABLED" == false ]] || event=flag_on
     lab_annotate "$E" case3 "$event" "$(jq -r .t0 "$E/$label-ack.json")" "Manual flag marker after PUT; acknowledgement lag unknown"
   fi
   if [[ -s "$E/$label-timing.json" && "${MANUAL:-0}" != 1 ]]; then
     wait_until 5 'already verified effective state' converged "$ENABLED" "$(jq -er .revision "$E/$label-flag.json")"
     if [[ "$ENABLED" == false ]]; then
       drained || fail 'Work still in flight'
       jq -e --slurpfile old "$E/$label-drained.json" 'map(.reportJob.started)==($old[0]|map(.reportJob.started))' "$WORK/drain.json" >/dev/null || fail 'Work started after verified drain'
     fi
   else verify_flag "$ENABLED" "$label"; fi
   database "$E/database-verify-$label.json";;
 rollback) rollback;;
 load) case3_load_start;;
 load-wait) case3_load_collect;;
 window)
   case "${PHASE:-}" in on-before|off|on-after) window "$PHASE";; *) fail 'Use PHASE=on-before|off|on-after';; esac;;
 results)
   case3_load_collect
   database "$E/database-final.json"
   capture "$E/final.json"
   python3 "$ROOT/scripts/case3/summarize.py" "$E"
   python3 "$ROOT/scripts/load-report.py" "$E" 3 "$E/k6.log";;
 e2e)
   prepare
   case3_load_start
   window on-before
   flag_put false off
   verify_flag false off
   window off
   flag_put true on
   verify_flag true on
   window on-after
   rollback
   case3_load_collect
   database "$E/database-final.json"
   capture "$E/final.json"
   python3 "$ROOT/scripts/case3/summarize.py" "$E"
   python3 "$ROOT/scripts/load-report.py" "$E" 3 "$E/k6.log"
   ;;
esac
