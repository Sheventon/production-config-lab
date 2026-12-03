#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
mode=${1:-observe}
[[ -s "$E/before.json" && ! -e "$E/change-ack.json" ]] || fail 'Prepare a fresh case2 first'
open_lab
mkdir "$WORK/observer.lock" || fail 'Another manual observer is active'
trap 'cleanup_connections; rm -f "$WORK/observer-ready"; rmdir "$WORK/observer.lock"' EXIT
capture "$E/manual-before.json"
printf '%s\n' ready >"$WORK/observer-ready"
if [[ "$mode" == auto ]]; then
  baseline_sha=$(jq -er '.[0].effectiveGitSha' "$E/before.json")
  expected_revision=$(jq -er '.[0].effectiveRevision + 1' "$E/before.json")
  repo="$REPOS/config-demo"
  next_git_check=$SECONDS
  printf 'Auto refresh ready; edit/commit/push the Case 2 YAML from config-demo.\n'
else
  printf 'Observer ready; edit/commit/push config-demo, then make mark CASE=2.\n'
fi
deadline=$((SECONDS+120))
while [[ ! -s "$E/change-ack.json" ]]; do
  if (( SECONDS >= deadline )); then
    [[ "$mode" != auto ]] || fail 'Timed out waiting for a matching push to config-demo main'
    fail 'Manual Git marker timeout'
  fi
  capture "$WORK/manual-$$.json"
  jq -nc --argjson epoch "$(clock)" --slurpfile pods "$WORK/manual-$$.json" '{epoch:$epoch,pods:$pods[0]}' >>"$E/manual-timeline.ndjson"
  if [[ "$mode" == auto ]] && (( SECONDS >= next_git_check )); then
    next_git_check=$((SECONDS+5))
    if sha=$(GIT_TERMINAL_PROMPT=0 python3 "$ROOT/scripts/deadline.py" 8 git -c credential.helper= \
        ls-remote --exit-code "$git_url" refs/heads/main | cut -f 1) &&
       [[ "$sha" =~ ^[a-f0-9]{40}$ && "$sha" != "$baseline_sha" &&
          "$(git -C "$repo" rev-parse HEAD)" == "$sha" && -z "$(git -C "$repo" status --porcelain)" ]]; then
      [[ "$(git -C "$repo" diff --name-only "$baseline_sha" "$sha")" == "$CONFIG_FILE" ]] ||
        fail 'Automatic Case 2 refresh expects a change only to the status policy YAML'
      http --fail "$config_server/$APP/prod/main" |
        jq -e --arg sha "$sha" --argjson revision "$expected_revision" '
          .version == $sha and any(.propertySources[].source;
            (.["demo.status-policy.revision"] | tonumber? // -1) == $revision and
            (.["demo.status-policy.max-attempts"] | tonumber? // -1) == 1 and
            (.["demo.status-policy.read-timeout"] | IN("1s", "1000ms")))' >/dev/null ||
        fail 'Config Server must serve the pushed SHA with the next revision and 1s/1 policy before refresh'
      "$ROOT/scripts/case2/manual.sh" mark auto
      "$ROOT/scripts/case2/run.sh" refresh
      "$ROOT/scripts/case2/run.sh" verify
      printf 'Automatic Case 2 refresh verified on both JVMs.\n'
      exit
    fi
  fi
  sleep 1
done
printf 'Push marker recorded; next case2-refresh, then case2-verify.\n'
