#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
require_prepared
[[ "${1:-observe}" == observe ]] || fail 'Use observe'
action=change
source "$(dirname "$0")/observation.sh"
lock="$STATE/case1/action.lock"
mkdir "$lock" || fail "Another case1 action is active"
cleanup_manual() {
  case_cleanup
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
[[ "$(remote_head)" == "$expected" ]] || fail "Remote moved before observation"
load_active && k6_ready || fail "Start load first"
wait_until 30 "unchanged initial pair" stable_pair "$expected" "$old_mode" "$step"
cmp -s "$reference" "$step/state.json" || fail "Unexpected Pod replacement before observation"
cp "$step/state.json" "$step/before.json"
render "$step/render-before"
watch_shutdown
printf 'Ready: edit %s (heap 512m, memory limit 1Gi), commit and push. No marker command needed.\n' "$LIVE"
deadline=$((SECONDS+120))
last_old=$(clock)
first_new=null
while [[ ! -f "$step/push-ack.json" ]]; do
  now=$(clock)
  head=$(remote_head)
  if [[ "$head" == "$expected" ]]; then
    last_old=$now
  elif [[ "$first_new" == null ]]; then
    first_new=$(clock)
    jq -n --arg sha "$head" --argjson t0 "$first_new" '{revision:$sha,t0:$t0,t0Meaning:"first observed remote HEAD (not push acknowledgement)",markerLagSeconds:null}' >"$step/push-ack.json.tmp"
    mv "$step/push-ack.json.tmp" "$step/push-ack.json"
    source "$ROOT/scripts/lib/annotations.sh"
    lab_annotate "$EVIDENCE" case1 git_push "$first_new" 'GitOps commit first observed; push acknowledgement time unknown'
    break
  fi
  (( SECONDS < deadline )) || fail "Manual push timed out"
  sleep 2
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

jq --arg origin "$(jq -r .t0Meaning "$step/push-ack.json")" '.+{timingOrigin:$origin,ackLatencyStatus:"NOT RUN",markerLagSeconds:null,observedToAllSeconds:.convergenceSeconds,convergenceSeconds:null,withinTarget:null}' "$step/timing.json" >"$step/timing.json.tmp"
mv "$step/timing.json.tmp" "$step/timing.json"
