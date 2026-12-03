#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"

action=${1:-}
case "$action" in prepare|change|verify|rollback) ;; *) fail "Use prepare, change, verify or rollback";; esac

if [[ "$action" == prepare ]]; then
  mkdir -p "$(dirname "$EVIDENCE")" "$WORK"
  mkdir "$EVIDENCE" || fail "Use a fresh RUN_ID"
else
  require_prepared
fi
lock="$STATE/case1/action.lock"
mkdir "$lock" || fail "Another case1 command owns $RUN_ID"
trap 'case_cleanup; rmdir "$lock"' EXIT
step="$EVIDENCE/$action"
mkdir -p "$step"

source "$(dirname "$0")/observation.sh"

connect_repo "$action"
head=$(remote_head)
[[ "$head" =~ ^[a-f0-9]{40}$ ]] || fail "Missing remote main SHA"

if [[ "$action" == prepare ]]; then
  [[ "$(git -C "$LIVE" branch --show-current)" == main && -d "$LIVE/.git" && -z "$(git -C "$LIVE" status --porcelain)" ]] || fail "Live clone must be clean"
  repo_git -C "$LIVE" fetch -q "$git_url" main:refs/remotes/origin/main
  git -C "$LIVE" merge --ff-only --quiet origin/main
  [[ "$(git -C "$LIVE" rev-parse HEAD)" == "$head" ]] || fail "Remote main changed during clone"
  render "$step/render"
  if ! assert_render_matches "$step/render.json" -Xmx256m 512Mi; then
    [[ "${REQUIRE_BASELINE:-0}" != 1 ]] || fail "Case1 is not at baseline. Run make reset explicitly before repeating."
    assert_render_matches "$step/render.json" -Xmx512m 1Gi || fail "Unsupported remote state for baseline prepare"
    sed 's/JAVA_TOOL_OPTIONS=-Xmx512m$/JAVA_TOOL_OPTIONS=-Xmx256m/' "$LIVE/$OVERLAY" >"$WORK/overlay"
    mv "$WORK/overlay" "$LIVE/$OVERLAY"
    sed 's/memory: 1Gi}/memory: 512Mi}/' "$LIVE/$DEPLOYMENT" >"$WORK/deployment"
    mv "$WORK/deployment" "$LIVE/$DEPLOYMENT"
    render "$step/restored"
    assert_render_matches "$step/restored.json" -Xmx256m 512Mi
    git -C "$LIVE" add "$OVERLAY" "$DEPLOYMENT"
    git -C "$LIVE" -c user.name=config-lab -c user.email=config-lab@example.invalid -c commit.gpgSign=false commit -m 'Case 1: prepare baseline'
    repo_git -C "$LIVE" push "$git_url" HEAD:refs/heads/main >"$step/prepare-push.log" 2>&1
    head=$(git -C "$LIVE" rev-parse HEAD)
    cp "$step/restored.json" "$step/render.json"
  fi
  jq '.deployment' "$step/render.json" >"$step/deployment.json"
  assert_deployment "$step/deployment.json" || fail "Unexpected rolling strategy in Git"
  wait_until 150 "baseline Ready Pods at remote SHA" stable_pair "$head" baseline "$step"
  cp "$step/state.json" "$EVIDENCE/before.json"
  jq -n --arg revision "$head" --slurpfile pods "$EVIDENCE/before.json"     '{revision:$revision,pods:$pods[0]}' >"$EVIDENCE/prepare.json"
  printf 'Baseline prepared. RUN_ID=%s\n' "$RUN_ID"
  exit
fi

base=$(jq -er '.revision' "$EVIDENCE/prepare.json")
if [[ "$action" == verify ]]; then
  expected=$(jq -er '.revision' "$EVIDENCE/change/timing.json")
  [[ "$head" == "$expected" ]] || fail "Remote main differs from the change"
  wait_until 30 "changed Ready Pods" stable_pair "$head" increased "$step"
  assert_pairs_replaced "$EVIDENCE/before.json" "$step/state.json" || fail "Replacement identity check failed"
  cmp -s "$step/state.json" "$EVIDENCE/change/after.json" || fail "Pod identity changed after the rollout"
  printf 'Verified both new Ready JVMs and the original imageID.\n'
  exit
fi

[[ ! -e "$step/push.log" ]] || fail "$action already attempted for this RUN_ID"
load_active && k6_ready || fail "Start real k6 load before $action"
target=increased
old_mode=baseline
previous="$EVIDENCE/before.json"
expected=$base
heap=-Xmx512m
limit=1Gi
if [[ "$action" == rollback ]]; then
  expected=$(jq -er '.revision' "$EVIDENCE/change/timing.json")
  target=baseline
  old_mode=increased
  previous="$EVIDENCE/change/after.json"
  heap=-Xmx256m
  limit=512Mi
fi
[[ "$head" == "$expected" ]] || fail "Remote main moved since $old_mode was verified"
wait_until 30 "old Ready Pods for $action" stable_pair "$head" "$old_mode" "$step"
cp "$step/state.json" "$step/before.json"
cmp -s "$previous" "$step/before.json" || fail "Unexpected Pod replacement before $action"

repo_git -C "$LIVE" fetch -q "$git_url" main:refs/remotes/origin/main
[[ "$(git -C "$LIVE" rev-parse HEAD)" == "$head" &&
   "$(git -C "$LIVE" rev-parse origin/main)" == "$head" &&
   -z "$(git -C "$LIVE" status --porcelain)" ]] || fail "Dedicated GitOps checkout diverged"
render "$step/render-before"
git_local() {
  repo_git -C "$LIVE" -c user.name=config-lab -c user.email=config-lab@example.invalid \
    -c commit.gpgSign=false "$@"
}
if [[ "$action" == change ]]; then
  sed 's/JAVA_TOOL_OPTIONS=-Xmx256m$/JAVA_TOOL_OPTIONS=-Xmx512m/' "$LIVE/$OVERLAY" >"$WORK/overlay"
  mv "$WORK/overlay" "$LIVE/$OVERLAY"
  sed 's/memory: 512Mi}/memory: 1Gi}/' "$LIVE/$DEPLOYMENT" >"$WORK/deployment"
  mv "$WORK/deployment" "$LIVE/$DEPLOYMENT"
  git_local add "$OVERLAY" "$DEPLOYMENT"
  git_local commit -qm 'Case 1: increase max heap and memory limit'
else
  git_local revert --no-edit "$expected" >"$step/revert.log"
  git_local diff --exit-code "$base" HEAD >/dev/null || fail "Revert does not restore the baseline tree"
fi
git_local diff --check "$head" HEAD
git_local diff "$head" HEAD >"$step/git.diff"
render "$step/render-after"
assert_render_matches "$step/render-after.json" "$heap" "$limit" || fail "Rendered change does not match case1 goal"
assert_only_case_change
kube -n demo apply --dry-run=server --validate=strict -f "$step/render-after.yaml" >"$step/server-dry-run.log"
map=$(jq -er '.deployment.spec.template.spec.containers[0].envFrom[0].configMapRef.name' "$step/render-after.json")
watch_shutdown
load_active || fail "k6 ended before push"
assert_lab
sha=$(git_local rev-parse HEAD)
repo_git -C "$LIVE" push "$git_url" HEAD:refs/heads/main >"$step/push.log" 2>&1 ||
  fail "Non-forced GitOps push failed (see $step/push.log)"
t0=$(clock)
jq -n --arg sha "$sha" --argjson t0 "$t0" '{revision:$sha,t0:$t0}' >"$step/push-ack.json"
source "$ROOT/scripts/lib/annotations.sh"
lab_annotate "$EVIDENCE" case1 git_push "$t0" "Case 1 $action — Git push"
if [[ "$action" == rollback ]]; then lab_annotate "$EVIDENCE" case1 rollback "$t0" "Case 1 rollback"; fi
observe_rollout "$target" "$limit" "$map" "$sha" "$t0"
