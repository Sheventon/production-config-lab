#!/usr/bin/env bash
# Internal reset step: reuse the real Git/Bus and read-only status helpers.
source "$(dirname "$0")/case2/common.sh"
open_lab
source "$ROOT/scripts/case2/annotate.sh"
source "$ROOT/scripts/case2/flow.sh"
repo="$REPOS/config-demo"
primary=$(jq -r '.[0].name' "$WORK/pod-list.json"); secondary=$(jq -r '.[1].name' "$WORK/pod-list.json")
capture "$E/before.json"
[[ -z "$(git -C "$repo" status --porcelain)" && "$(git -C "$repo" branch --show-current)" == main ]] || fail 'Reset requires clean config main'
git_local fetch -q "$git_url" main:refs/remotes/origin/main
git -C "$repo" merge --ff-only --quiet origin/main
[[ "$(git_local rev-parse HEAD)" == "$(git_local rev-parse origin/main)" ]] || fail 'Reset will not publish unrelated local commits'
server_version >"$E/server-before.json"
# Clear WireMock faults, retaining request journal and all application data.
http --fail -X POST "$wiremock/__admin/mappings/reset" >/dev/null
sha=$(config_head)
if jq -e --arg sha "$sha" --slurpfile server "$E/server-before.json" 'all(.[];
  .effectiveGitSha==$sha and .lastPolicyError==null and .statusPolicy.readTimeout=="PT4S" and .statusPolicy.maxAttempts==2 and .effectiveRevision==$server[0].revision)' "$E/before.json" >/dev/null; then
  capture "$E/after-reset.json"
else
  revision=$(jq -s '[.[0][].effectiveRevision,.[0][].receivedRevision,.[1].revision]|map(select(type=="number"))|max+1' "$E/before.json" "$E/server-before.json")
  commit_and_check reset "$revision" 4s 2 INFO apply "$E/before.json"
fi
rev=$(jq -er '.[0].effectiveRevision' "$E/after-reset.json")
pair_probe reset-healthy "$rev" 1 KNOWN 0 1500
jq -n --argjson revision "$rev" '{status:"PASS",revision:$revision,readTimeoutSeconds:4,maxAttempts:2,mock:"healthy"}' >"$E/verification.json"
