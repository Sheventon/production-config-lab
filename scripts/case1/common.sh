#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lab.sh"
source "$ROOT/scripts/lib/load.sh"

[[ "${RUN_ID:-}" =~ ^([a-z0-9]|[a-z0-9][a-z0-9-]{0,38}[a-z0-9])$ ]] ||
  fail "Set RUN_ID to a fresh lowercase DNS label (up to 40 characters)"
EVIDENCE="$ROOT/artifacts/$RUN_ID/case1"
WORK="$STATE/case1/$RUN_ID"
LIVE="$REPOS/gitops-demo"
JOB="k6-case1-$RUN_ID"
APP=production-config-demo
LABEL="app.kubernetes.io/name=$APP"
KIND_GITOPS_REPO="$GITOPS_REPO"
OVERLAY=overlays/prod/kustomization.yaml
DEPLOYMENT=base/deployment.yaml
case_cleanup() {
  load_unlock
  stop_forwards
  [[ -z "${OPERATOR_CURL:-}" ]] || rm -f "$OPERATOR_CURL"
}
trap case_cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
bind_lab
mkdir -p "$WORK"
OPERATOR_CURL="$WORK/operator-curl-$$"
printf 'header = "Authorization: Bearer %s"\n' "$(cat "$STATE/credentials/operator-api")" >"$OPERATOR_CURL"

clock() { jq -n now; }

require_prepared() {
  [[ -s "$EVIDENCE/prepare.json" ]] || fail "Run make demo CASE=1 (or the automated E2E preparation)"
}

k6_ready() {
  kube -n demo logs "job/$JOB" --tail=100 2>/dev/null |
    jq -Rne '[inputs | fromjson? | select(.type == "Point" and .metric == "http_req_duration")] | length > 0' >/dev/null
}

load_active() {
  kube -n demo get job "$JOB" -o json |
    jq -e '(.status.active // 0) == 1 and (.status.succeeded // 0) == 0 and (.status.failed // 0) == 0' >/dev/null
}

connect_repo() { git_url="$GITOPS_REPO"; }

repo_git() { github_git "$@"; }

remote_head() {
  repo_git ls-remote --exit-code "$git_url" refs/heads/main | cut -f 1
}

read_cluster() {
  kube -n demo get deployment "$APP" -o json >"$1/deployment.json"
  kube -n demo get pods -l "$LABEL" -o json >"$1/pods.json"
  kube -n argocd get application "$APP" -o json >"$1/argo.json"
}

collect_pod() {
  local name=$1 dest=$2 url forward_log="$step/forward-$1.log"
  if [[ ! -s "$step/url-$name-$$" ]]; then
    forward demo "pod/$name" 8080 "$forward_log"
    printf '%s\n' "$FORWARD_URL" >"$step/url-$name-$$"
  fi
  url=$(cat "$step/url-$name-$$")
  http --config "$OPERATOR_CURL" --max-time 2 --fail "$url/internal/demo/state" >"$dest" &&
    jq -e '(.podUid | length) > 0 and .jvmStartedAt != null and .maxHeapBytes > 0' "$dest" >/dev/null
}

pod_observations() {
  local dir=$1 name uid ready image limit cm template owner
  mkdir -p "$dir/state"
  >"$dir/state.ndjson"
  while IFS=$'\t' read -r name uid ready image limit cm owner; do
    if [[ "$ready" == true ]] && collect_pod "$name" "$dir/state/$name.json"; then
      jq -c --arg uid "$uid" --arg image "$image" --arg limit "$limit" --arg cm "$cm" --arg rs "$owner" '
        select(.podUid == $uid) |
        {name:.podName, uid:.podUid, jvmStartedAt, maxHeapBytes, imageID:$image, memoryLimit:$limit,
         configMap:$cm, replicaSet:$rs, ready:true}
      ' "$dir/state/$name.json" >>"$dir/state.ndjson"
    fi
  done < <(jq -r '.items[] | select(.metadata.deletionTimestamp == null) |
    (.spec.containers[] | select(.name == "app")) as $container |
    [.metadata.name, .metadata.uid, any(.status.conditions[]?; .type == "Ready" and .status == "True"),
     ([.status.containerStatuses[]? | select(.name=="app").imageID][0] // "-"),
     $container.resources.limits.memory, $container.envFrom[0].configMapRef.name,
     .metadata.ownerReferences[0].name] | @tsv' "$dir/pods.json")
  jq -s 'sort_by(.name)' "$dir/state.ndjson" >"$dir/state.json"
}

argo_is_synced() {
  jq -e --arg rev "$1" --arg repo "$KIND_GITOPS_REPO" '
    .spec.source.repoURL == $repo and .spec.source.targetRevision == "main" and
    .spec.destination.namespace == "demo" and
    .spec.syncPolicy.automated != null and .spec.syncPolicy.automated.enabled != false and
    .spec.syncPolicy.automated.selfHeal == true and
    (.spec.syncPolicy.syncOptions | index("PruneLast=true")) != null and
    .status.sync.revision == $rev and .status.sync.status == "Synced" and .status.health.status == "Healthy"
  ' "$2" >/dev/null
}

heap_pair() {
  local mode=$1 snapshot=$2 expected limit
  if [[ "$mode" == baseline ]]; then expected=268435456; limit=512Mi; else expected=536870912; limit=1Gi; fi
  jq -e --argjson heap "$expected" --arg limit "$limit" '
    length == 2 and (map(.uid)|unique|length)==2 and
    (map(.imageID)|unique|length)==1 and (map(.configMap)|unique|length)==1 and
    all(.[]; .imageID != "-" and .memoryLimit == $limit and
      .maxHeapBytes >= ($heap * 0.95) and .maxHeapBytes <= ($heap * 1.05))
  ' "$snapshot" >/dev/null
}

wait_for_job() {
  kube -n demo get job "$JOB" -o json >"$EVIDENCE/k6-job.json" &&
    jq -e 'any(.status.conditions[]?; (.type == "Complete" or .type == "Failed") and .status == "True")'       "$EVIDENCE/k6-job.json" >/dev/null
}
