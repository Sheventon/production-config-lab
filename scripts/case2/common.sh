#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lab.sh"
source "$ROOT/scripts/lib/load.sh"
[[ "${RUN_ID:-}" =~ ^([a-z0-9]|[a-z0-9][a-z0-9-]{0,38}[a-z0-9])$ ]] ||
  fail "Set RUN_ID to a lowercase DNS label (up to 40 chars)"
E="$ROOT/artifacts/$RUN_ID/case2"
WORK="$STATE/case2/$RUN_ID"
APP=production-config-demo
CONFIG_FILE=production-config-demo-prod.yml
JOB="k6-case2-$RUN_ID"
FAULT=66494be7-ef6f-45c2-ab55-e0d7fe59b3ae
LABEL="app.kubernetes.io/name=$APP"
credentials="$STATE/credentials"
fault_active=false
server_down=false
clock() { jq -n now; }
cleanup_connections() {
  load_unlock
  stop_forwards
  [[ -z "${OPERATOR_CURL:-}" ]] || rm -f "$OPERATOR_CURL"
}
trap cleanup_connections EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

open_lab() {
  bind_lab
  mkdir -p "$E/logs" "$WORK"
  OPERATOR_CURL="$WORK/operator-curl-$$"
  printf 'header = "Authorization: Bearer %s"\n' "$(cat "$credentials/operator-api")" >"$OPERATOR_CURL"
  git_url="$CONFIG_REPO"
  forward platform svc/wiremock 8080 "$E/logs/forward-wiremock.log"
  wiremock=$FORWARD_URL
  forward_config_server
  kube -n demo get pods -l "$LABEL" -o json |
    jq -e '[.items[] | {name:.metadata.name,uid:.metadata.uid,terminating:.metadata.deletionTimestamp,
      imageID:(.status.containerStatuses[]? | select(.name=="app").imageID),
      ready:any(.status.conditions[]?;.type=="Ready" and .status=="True")}] |
      sort_by(.name)|select(length==2 and all(.[];.ready and .terminating==null and (.imageID|length)>0)
        and (map(.imageID)|unique|length)==1)' >"$WORK/pod-list-$$.json"
  mv "$WORK/pod-list-$$.json" "$WORK/pod-list.json"
  while IFS=$'\t' read -r name uid; do
    forward demo "pod/$name" 8080 "$E/logs/forward-$name.log"
    printf '%s\n' "$FORWARD_URL" >"$WORK/$name-$$.url"
  done < <(jq -r '.[]|[.name,.uid]|@tsv' "$WORK/pod-list.json")
}

forward_config_server() {
  forward platform svc/config-server 8888 "$E/logs/forward-config-server.log"
  config_server=$FORWARD_URL
}

git_config() { github_git "$@"; }

config_head() {
  git_config ls-remote --exit-code "$git_url" refs/heads/main | cut -f 1
}

capture() {
  local into=$1 name uid image out="$WORK/state-$$.ndjson"
  kube -n demo get pods -l "$LABEL" -o json |
    jq -e --slurpfile old "$WORK/pod-list.json" '
      ([.items[] | select(.metadata.deletionTimestamp==null and
         any(.status.conditions[]?;.type=="Ready" and .status=="True")) |
         {uid:.metadata.uid, imageID:(.status.containerStatuses[]? | select(.name=="app").imageID)}] | sort_by(.uid))
      == ($old[0]|map({uid,imageID})|sort_by(.uid))' >/dev/null ||
    fail "Unexpected replacement or unavailable business Pod"
  : >"$out"
  while IFS=$'\t' read -r name uid image; do
    http --config "$OPERATOR_CURL" --fail "$(cat "$WORK/$name-$$.url")/internal/demo/state" |
      jq -ce --arg uid "$uid" --arg image "$image" '
        select(.podUid==$uid and .configMode=="config_server") | . + {imageID:$image}
      ' >>"$out" || fail "Cannot read effective policy from $name"
  done < <(jq -r '.[]|[.name,.uid,.imageID]|@tsv' "$WORK/pod-list.json")
  jq -s 'sort_by(.podName)' "$out" >"$into"
  if [[ -s "$E/before.json" && "$into" != "$E/before.json" ]]; then
    jq -e --slurpfile start "$E/before.json" '
      def identity: map({podUid,jvmStartedAt,imageID});
      identity == ($start[0]|identity)
    ' "$into" >/dev/null || fail "JVM identity changed during case2"
  fi
}

server_version() {
  http --fail "$config_server/$APP/prod/main" |
    jq -e '{version,revision:[.propertySources[].source["demo.status-policy.revision"]|select(.!=null)][0]}'
}

request_count() {
  local method=$1 path=$2
  jq -n --arg method "$method" --arg path "$path" '{method:$method,urlPath:$path}' |
    http --fail -H 'Content-Type: application/json' --data-binary @- "$wiremock/__admin/requests/count" |
    jq -er .count
}

fault_off() {
  local code
  code=$(http -X DELETE -o /dev/null -w '%{http_code}' "$wiremock/__admin/mappings/$FAULT")
  [[ "$code" == 200 || "$code" == 204 || "$code" == 404 ]] || fail "WireMock fault cleanup HTTP $code"
  source "$ROOT/scripts/lib/annotations.sh"
  lab_annotate "$E" case2 fault "$(clock)" "WireMock delay removed — API acknowledgement"
  fault_active=false
}

# Flag polling and job counters evolve independently of status policy refresh.
same_status_policy() {
  jq -e -s '
    def policy: map({podUid,jvmStartedAt,imageID,configMode,effectiveRevision,statusPolicy,reportPolicy,
      receivedGitSha,receivedRevision,effectiveGitSha,refreshGeneration,lastPolicyApply,lastPolicyError,
      flag:(if .flag==null then null else (.flag|{desiredEnabled,revision,updatedAt}) end)});
    (.[0]|policy)==(.[1]|policy)' "$1" "$2" >/dev/null
}
