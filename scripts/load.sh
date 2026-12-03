#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"
source "$ROOT/scripts/lib/load.sh"
command=${1:-start}
case "$command" in start|wait|stop) ;; *) fail 'Use start/wait/stop';; esac
if [[ "$command" != stop ]]; then [[ "${CASE:-}" =~ ^[123]$ ]] || fail "Use CASE=1,2,3"; fi
bind_lab
if [[ "$command" == stop ]]; then
  trap 'load_unlock' EXIT
  load_lock
  [[ -s "$STATE/active-load.json" ]] || { printf 'No registered load.\n'; exit 0; }
  run=$(jq -er .runId "$STATE/active-load.json")
  [[ -z "${RUN_ID:-}" || "$RUN_ID" == "$run" ]] || fail 'RUN_ID differs from active load; refusing to stop it'
  case_number=$(jq -er .case "$STATE/active-load.json")
  job=$(jq -er .job "$STATE/active-load.json")
  [[ ( "$job" == "k6-case$case_number-$run" && "$case_number" =~ ^[123]$ ) || ( "$case_number" == 0 && "$job" == "k6-$run" ) ]] || fail 'Unrecognized load ownership'
  E="$ROOT/artifacts/$run/case$case_number"
  [[ "$case_number" != 0 ]] || E="$ROOT/artifacts/$run"
  mkdir -p "$E"
  kube -n demo get job "$job" --ignore-not-found -o json >"$E/stop-job.json"
  [[ -s "$E/stop-job.json" ]] || { printf 'Registered Job already expired; retained evidence unchanged.\n'; exit 0; }
  [[ "$(jq -r .metadata.uid "$E/stop-job.json")" == "$(jq -r .uid "$STATE/active-load.json")" ]] || fail 'Load Job UID changed'
  if jq -e '(.status.active//0)>0' "$E/stop-job.json" >/dev/null; then
    jq -n --argjson t0 "$(jq -n now)" '{requestedAt:$t0,reason:"operator stop",completeComparison:false}' >"$E/load-stop.json"
    # Runner forwards INT to k6; give it the normal request budget to finish in-flight work.
    kube -n demo exec "job/$job" -- kill -INT 1 >"$E/load-stop.log" 2>&1
  fi
  stopped() { kube -n demo get job "$job" -o json >"$E/stop-job.json"; jq -e 'any(.status.conditions[]?;.status=="True" and (.type=="Complete" or .type=="Failed"))' "$E/stop-job.json" >/dev/null; }
  wait_until 45 'load stop and summary' stopped
  kube -n demo logs "job/$job" >"$E/k6-stopped.log"
  python3 "$ROOT/scripts/load-report.py" "$E" "$case_number" "$E/k6-stopped.log"
  printf 'Stopped owned load; evidence retained. Interrupted comparison is not a completed E2E.\n'
  exit
fi
[[ "${CASE:-}" =~ ^[123]$ ]] || fail 'Use CASE=1,2,3'
case "$CASE:$command" in
  1:start) exec "$ROOT/scripts/case1/load.sh" start;;
  1:wait) exec "$ROOT/scripts/case1/load.sh" wait;;
  2:start) exec "$ROOT/scripts/case2/run.sh" load;;
  2:wait) exec "$ROOT/scripts/case2/run.sh" load-wait;;
  3:start) exec "$ROOT/scripts/case3/run.sh" load;;
  3:wait) exec "$ROOT/scripts/case3/run.sh" load-wait;;
esac
