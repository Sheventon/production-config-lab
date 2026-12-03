#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
require_prepared
mode=${1:-observe}
if [[ "$mode" == mark ]]; then
  [[ -s "$WORK/observer-action" ]] || fail "Start case1-observe before push"
  action=$(cat "$WORK/observer-action")
  [[ "$action" == change || "$action" == rollback ]] || fail "Invalid observer action"
  connect_repo mark
  sha=$(remote_head)
  jq -n --arg sha "$sha" --argjson t0 "$(clock)"     '{revision:$sha,t0:$t0,t0Meaning:"operator marker after Git push acknowledgement",markerLagSeconds:null}'     >"$EVIDENCE/$action/push-ack.json.tmp"
  mv "$EVIDENCE/$action/push-ack.json.tmp" "$EVIDENCE/$action/push-ack.json"
  source "$ROOT/scripts/lib/annotations.sh"
  lab_annotate "$EVIDENCE" case1 git_push "$(jq -r .t0 "$EVIDENCE/$action/push-ack.json")" "Case 1 $action — manual marker after Git push; lag unknown"
  exit
fi
[[ "$mode" == observe ]] || fail "Use observe or mark"
action=${EVENT:-change}
[[ "$action" == change || "$action" == rollback ]] || fail "EVENT must be change or rollback"
source "$(dirname "$0")/observation.sh"
lock="$STATE/case1/action.lock"
mkdir "$lock" || fail "Another case1 action is active"
cleanup_manual() {
  case_cleanup
  rm -f "$WORK/observer-action"
  rmdir "$lock"
}
trap cleanup_manual EXIT
step="$EVIDENCE/$action"
[[ ! -e "$step/push-ack.json" ]] || fail "Use a fresh run/action"
mkdir -p "$step"
connect_repo observe
expected=$(jq -er '.revision' "$EVIDENCE/prepare.json")
old_mode=baseline
target=increased
heap=-Xmx512m
limit=1Gi
reference="$EVIDENCE/before.json"
if [[ "$action" == rollback ]]; then
  expected=$(jq -er '.revision' "$EVIDENCE/change/timing.json")
  old_mode=increased
  target=baseline
  heap=-Xmx256m
  limit=512Mi
  reference="$EVIDENCE/change/after.json"
fi
[[ "$(remote_head)" == "$expected" ]] || fail "Remote moved before observation"
load_active && k6_ready || fail "Start load first"
wait_until 30 "unchanged initial pair" stable_pair "$expected" "$old_mode" "$step"
cmp -s "$reference" "$step/state.json" || fail "Unexpected Pod replacement before observation"
cp "$step/state.json" "$step/before.json"
render "$step/render-before"
watch_shutdown
printf '%s\n' "$action" >"$WORK/observer-action"
printf 'Observer ready. Edit/commit/push %s, then make case1-mark with the same RUN_ID.\n' "$LIVE"
deadline=$((SECONDS+120))
last_old=$(clock)
first_new=null
while [[ ! -f "$step/push-ack.json" ]]; do
  now=$(clock)
  head=$(remote_head)
  if [[ "$head" == "$expected" ]]; then last_old=$now; elif [[ "$first_new" == null ]]; then first_new=$now; fi
  (( SECONDS < deadline )) || fail "Manual push/marker timed out"
  sleep 1
done
sha=$(jq -er '.revision' "$step/push-ack.json")
t0=$(jq -er '.t0' "$step/push-ack.json")
[[ "$sha" != "$expected" && "$(remote_head)" == "$sha" &&
   "$(git -C "$LIVE" rev-parse HEAD)" == "$sha" && -z "$(git -C "$LIVE" status --porcelain)" ]] ||
  fail "Manual push must match clean live HEAD and change remote main"
git -C "$LIVE" diff --check "$expected" "$sha"
git -C "$LIVE" diff "$expected" "$sha" >"$step/git.diff"
render "$step/render-after"
assert_render_matches "$step/render-after.json" "$heap" "$limit"
assert_only_case_change
kube -n demo apply --dry-run=server --validate=strict -f "$step/render-after.yaml" >"$step/server-dry-run.log"
jq -n --argjson lastOld "$last_old" --argjson firstNew "$first_new"   '{lastObservedOldRevision:$lastOld,firstObservedNewRevision:$firstNew,markerLagSeconds:null}' >"$step/manual-observation-bounds.json"
map=$(jq -er '.deployment.spec.template.spec.containers[0].envFrom[0].configMapRef.name' "$step/render-after.json")
observe_rollout "$target" "$limit" "$map" "$sha" "$t0"

jq '.+{timingOrigin:"manual marker after Git acknowledgement",ackLatencyStatus:"NOT RUN",markerLagSeconds:null}' "$step/timing.json" >"$step/timing.json.tmp"
mv "$step/timing.json.tmp" "$step/timing.json"
