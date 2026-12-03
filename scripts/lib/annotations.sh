#!/usr/bin/env bash
# Actual action/marker time is always retained even if Grafana is unavailable.
lab_annotate() {
  local evidence=$1 case_name=$2 kind=$3 epoch=$4 text=$5
  local url=${LAB_GRAFANA_URL:-http://127.0.0.1:13000}
  local auth=${LAB_GRAFANA_AUTH_FILE:-$STATE/credentials/grafana-annotations-curl}
  local uid payload response code
  case "$case_name" in case1) uid=lab-gitops;; case2) uid=lab-config;; case3) uid=lab-flags;; *) fail 'Invalid annotation case';; esac
  mkdir -p "$evidence"
  payload=$(jq -nc --arg case "$case_name" --arg event "$kind" --arg text "$text" --arg uid "$uid" --argjson epoch "$epoch" \
    '{dashboardUID:$uid,time:($epoch*1000|floor),tags:["config-lab",$case,$event],text:$text}')
  printf '%s\n' "$payload" >>"$evidence/annotation-timeline.ndjson"
  [[ "$url" =~ ^http://127\.0\.0\.1:[0-9]+$ ]] || fail 'Grafana must use a loopback URL'
  if [[ ! -s "$auth" ]]; then
    printf '%s\n' 'BLOCKED: annotation credential absent; actual event retained in annotation-timeline.ndjson' >>"$evidence/annotations-status.txt"
    return 0
  fi
  response=$(mktemp "$STATE/annotation-response.XXXXXX")
  if code=$(http --max-time 3 --config "$auth" -o "$response" -w '%{http_code}' -H 'Content-Type: application/json' --data-binary "$payload" "$url/api/annotations" 2>>"$evidence/annotations-status.txt") && [[ "$code" == 200 ]]; then
    jq -c --arg event "$kind" '{event:$event,id}' "$response" >>"$evidence/grafana-annotations.ndjson"
  else
    printf 'BLOCKED: annotation API HTTP %s; event retained in timeline\n' "${code:-unavailable}" >>"$evidence/annotations-status.txt"
  fi
  rm -f "$response"
}
