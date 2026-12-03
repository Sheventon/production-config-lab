#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
source "$ROOT/scripts/case2/load.sh"
action=${1:-}
case "$action" in demo|e2e|prepare|fault|change|refresh|verify|fault-off|rollback|load|load-wait|invalid|recovery) ;; *) fail "Unknown case2 action";; esac
if [[ "$action" == e2e || "$action" == prepare || "$action" == demo ]]; then
  [[ ! -e "$E" ]] || fail "Use a fresh RUN_ID"
else
  [[ -s "$E/before.json" ]] || fail "First run case2-prepare"
fi
open_lab
lock="$STATE/case2/action.lock"
mkdir "$lock" || fail "Another action owns $RUN_ID"
cleanup() {
  local rc=$?
  set +e
  if "$server_down"; then kube -n platform scale deploy/config-server --replicas=1 >/dev/null; fi
  if "$fault_active" && [[ "$action" == e2e || "$action" == demo || "$rc" != 0 ]]; then fault_off || rc=1; fi
  load_unlock
  stop_forwards
  rm -f "$OPERATOR_CURL"
  rmdir "$lock"
  return "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

[[ -s "$E/before.json" ]] || touch "$E/before.json"
primary=$(jq -r '.[0].name' "$WORK/pod-list.json")
secondary=$(jq -r '.[1].name' "$WORK/pod-list.json")
repo="$REPOS/config-demo"

source "$ROOT/scripts/case2/annotate.sh"
source "$ROOT/scripts/case2/flow.sh"

case "$action" in
  demo) source "$ROOT/scripts/case2/demo.sh"; interactive_demo;;
  e2e) e2e;;
  prepare) prepare;;
  fault) fault_on;;
  change) change;;
  refresh) refresh_change;;
  verify) verify_change;;
  fault-off) fault_off;;
  rollback) rollback_policy;;
  recovery)
    capture "$E/recovery-before.json"
    revision=$(jq -er '.[0].effectiveRevision+1' "$E/recovery-before.json")
    stage_policy "$revision" 4s 2 INFO recovery
    push_policy recovery
    unchanged_after_push recovery "$E/recovery-before.json"
    refresh_policy recovery
    observe recovery "$revision" 2 apply "$E/recovery-before.json"
    verify_delivery recovery
    pair_probe recovery "$revision" 1 KNOWN 0 1500
    ;;
  invalid)
    capture "$E/pre-invalid.json"
    current=$(jq -er '.[0].effectiveRevision' "$E/pre-invalid.json")
    commit_and_check invalid "$((current+1))" -1s 1 INFO reject "$E/pre-invalid.json"
    commit_and_check correction "$((current+2))" 4s 2 INFO apply "$E/after-invalid.json"
    ;;
  load) case2_load_start;;
  load-wait) case2_load_collect;;
esac
