#!/usr/bin/env bash
# Shared admission only; the existing case-specific scripts still own the traffic and checks.
load_lock() {
  mkdir "$STATE/load.lock" 2>/dev/null || fail 'Another load command is starting'
  LOAD_LOCK_HELD=true
}
load_unlock() {
  if [[ "${LOAD_LOCK_HELD:-false}" == true ]]; then rmdir "$STATE/load.lock"; LOAD_LOCK_HELD=false; fi
}
register_load() {
  local case_number=$1
  kube -n demo get job "$JOB" -o json | jq --arg case "$case_number" --arg run "$RUN_ID" \
    '{case:$case,runId:$run,job:.metadata.name,uid:.metadata.uid}' >"$STATE/active-load.json.tmp"
  mv "$STATE/active-load.json.tmp" "$STATE/active-load.json"
  load_unlock
}
load_duration() {
  [[ "$1" =~ ^([1-9][0-9]{0,2})(s|m)$ ]] || fail 'DURATION must be 1..999 followed by s or m'
  LOAD_SECONDS=${BASH_REMATCH[1]}
  [[ "${BASH_REMATCH[2]}" != m ]] || LOAD_SECONDS=$((LOAD_SECONDS*60))
}
