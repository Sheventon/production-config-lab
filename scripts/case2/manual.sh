#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
[[ -s "$E/before.json" ]] || fail "Run case2-prepare first"
case "${1:-mark}" in
  observe|auto) exec "$ROOT/scripts/case2/observe.sh" "$1";;
esac
[[ -s "$WORK/observer-ready" ]] || fail "Start make observe CASE=2 before manual Git edit"
[[ "${1:-mark}" == mark ]] || fail "After IDE edit/commit/push run case2-mark, then case2-refresh"
open_lab
lock="$STATE/case2/action.lock"
mkdir "$lock" || fail "Another case2 action is active"
trap 'cleanup_connections; rmdir "$lock"' EXIT
source "$ROOT/scripts/case2/annotate.sh"
source "$ROOT/scripts/case2/flow.sh"
repo="$REPOS/config-demo"
sha=$(config_head)
old=$(jq -er '.[0].effectiveGitSha' "$E/before.json")
[[ ! -e "$E/change-ack.json" && "$sha" != "$old" && "$(git_local rev-parse HEAD)" == "$sha" && -z "$(git_local status --porcelain)" ]] ||
  fail "Expected new remote SHA matching the clean live clone"
git_local diff "$old" "$sha" >"$E/change.diff"
t0=$(clock)
meaning="operator marker after push acknowledgement"
if [[ "${2:-}" == auto ]]; then meaning="local watcher marker after observing the new remote HEAD"; fi
jq -n --arg sha "$sha" --argjson t0 "$t0" --arg meaning "$meaning" \
  '{gitSha:$sha,t0:$t0,t0Meaning:$meaning,markerLagSeconds:null}' >"$E/change-ack.json"
annotate git_push "$t0" change
unchanged_after_push change "$E/before.json"
if [[ "${2:-}" == auto ]]; then
  printf 'Push marked by the automatic watcher.\n'
else
  printf 'Push marked. Run make case2-refresh RUN_ID=%s\n' "$RUN_ID"
fi
