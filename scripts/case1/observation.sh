#!/usr/bin/env bash
# Shared observation and validation for automated and manual Git changes.
render() {
  kubectl kustomize "$LIVE" >"$1.yaml"
  kube -n demo create --dry-run=client -f "$1.yaml" -o json | jq -s '
    if length == 1 and .[0].kind == "List" then .[0].items else . end
    | {deployment:map(select(.kind=="Deployment"))[0],
       configs:map(select(.kind=="ConfigMap"))}
  ' >"$1.json"
  jq -e '
    .deployment.spec.template.spec.containers[] | select(.name == "app")
    | .envFrom[0].configMapRef.name | test("^demo-bootstrap-[a-z0-9]+$")
  ' "$1.json" >/dev/null
}

assert_render_matches() {
  local file=$1 heap=$2 limit=$3
  jq -e --arg heap "$heap" --arg limit "$limit" '
    . as $root |
    .deployment.spec.template.spec.containers[] | select(.name=="app") |
    .resources.limits.memory == $limit and
    ($root.configs | any(.metadata.name == $root.deployment.spec.template.spec.containers[0].envFrom[0].configMapRef.name
        and .data.JAVA_TOOL_OPTIONS == $heap))
  ' "$file" >/dev/null
}

assert_deployment() {
  jq -e '
    .spec.replicas == 2 and
    .spec.strategy.rollingUpdate.maxSurge == 1 and .spec.strategy.rollingUpdate.maxUnavailable == 0 and
    .spec.template.spec.terminationGracePeriodSeconds == 60 and
    any(.spec.template.spec.containers[]; .name=="app" and .startupProbe and .readinessProbe and .livenessProbe)
  ' "$1" >/dev/null
}

assert_pairs_replaced() {
  jq -en --slurpfile before "$1" --slurpfile after "$2" '
    $before[0] as $old | $after[0] as $new | ($old|map(.uid)) as $uids |
    ($old|map(.jvmStartedAt)|max) as $start |
    all($new[]; (.uid as $uid | ($uids|index($uid))==null) and
      .jvmStartedAt > $start and .imageID == $old[0].imageID and
      .replicaSet != $old[0].replicaSet and .configMap != $old[0].configMap)
  ' >/dev/null
}

stable_pair() {
  local ref=$1 mode=$2 dest=$3
  read_cluster "$dest"
  argo_is_synced "$ref" "$dest/argo.json" && assert_deployment "$dest/deployment.json" &&
    jq -e '.items|length==2' "$dest/pods.json" >/dev/null || return 1
  pod_observations "$dest"
  heap_pair "$mode" "$dest/state.json"
}

watch_shutdown() {
  local name
  while IFS= read -r name; do
    kube -n demo --request-timeout=170s logs -f "pod/$name" -c app --timestamps --tail=10       >"$step/drain-$name.log" 2>&1 &
    FORWARD_PIDS+=("$!")
    wait_until 10 "log stream for $name" test -s "$step/drain-$name.log"
  done < <(jq -r '.[].name' "$step/before.json")
}

observe_rollout() {
  local target=$1 limit=$2 map=$3 sha=$4 t0=$5 t1=null t2=null t3=null sample ready_new
  local deadline=$((SECONDS + 150))
  local observation="$step/observation"
  mkdir -p "$observation"
  : >"$step/timeline.ndjson"
  while (( SECONDS < deadline )); do
    read_cluster "$observation"
    pod_observations "$observation"
    sample=$(clock)
    if [[ "$t1" == null ]] && jq -e --arg cm "$map"       '.spec.template.spec.containers[0].envFrom[0].configMapRef.name == $cm'       "$observation/deployment.json" >/dev/null; then t1=$sample; fi
    ready_new=$(jq --arg map "$map" --arg limit "$limit" --slurpfile old "$step/before.json" --arg mode "$target" '
      (if $mode=="baseline" then 268435456 else 536870912 end) as $heap |
      [.[] | select(.ready and .configMap==$map and .memoryLimit==$limit and .imageID==$old[0][0].imageID and
       .maxHeapBytes >= ($heap * 0.95) and .maxHeapBytes <= ($heap * 1.05))]
    ' "$observation/state.json")
    if [[ "$t2" == null && "$ready_new" != '[]' ]]; then t2=$sample; fi
    jq -nc --argjson epoch "$sample" --slurpfile app "$observation/argo.json"       --slurpfile deploy "$observation/deployment.json" --slurpfile pods "$observation/pods.json"       --slurpfile runtime "$observation/state.json" '
      {epoch:$epoch,argo:{revision:$app[0].status.sync.revision,sync:$app[0].status.sync.status,health:$app[0].status.health.status},
       deployment:{ready:($deploy[0].status.readyReplicas // 0), available:($deploy[0].status.availableReplicas // 0),
                   updated:($deploy[0].status.updatedReplicas // 0)},
       pods:[$pods[0].items[]|{name:.metadata.name,uid:.metadata.uid,deleting:(.metadata.deletionTimestamp!=null),
         ready:any(.status.conditions[]?; .type=="Ready" and .status=="True")}],runtime:$runtime[0]}
    ' >>"$step/timeline.ndjson"
    if [[ "$t3" == null ]] && heap_pair "$target" <(printf '%s\n' "$ready_new") &&
      assert_pairs_replaced "$step/before.json" <(printf '%s\n' "$ready_new"); then
      t3=$sample
    fi
    if [[ "$t3" != null ]] && jq -e '.items|length==2' "$observation/pods.json" >/dev/null &&
      heap_pair "$target" "$observation/state.json" &&
      jq -e --arg cm "$map" 'all(.[];.configMap==$cm)' "$observation/state.json" >/dev/null &&
      assert_pairs_replaced "$step/before.json" "$observation/state.json" &&
      argo_is_synced "$sha" "$observation/argo.json" &&
      jq -e --arg rev "$sha" '
        .status.operationState.operation.initiatedBy.automated == true and
        .status.operationState.phase == "Succeeded" and .status.operationState.syncResult.revision == $rev
      ' "$observation/argo.json" >/dev/null; then
      kube -n demo get configmaps -o json >"$step/configmaps-after.json"
      jq -e --arg cm "$map" --slurpfile old "$step/before.json" --slurpfile pods "$observation/pods.json" '
        [.items[].metadata.name] as $names |
        ($names|index($cm)) != null and
        all($old[0][]; .configMap as $oldMap | ($names|index($oldMap)) == null) and
        all($pods[0].items[].spec.containers[].envFrom[]?.configMapRef.name; . as $name | ($names|index($name)) != null)
      ' "$step/configmaps-after.json" >/dev/null || fail "A Pod references a pruned ConfigMap"
      cp "$observation/state.json" "$step/after.json"
      cp "$observation/argo.json" "$step/argo-after.json"
      cp "$observation/deployment.json" "$step/deployment-after.json"
      jq -n --arg sha "$sha" --argjson t0 "$t0" --argjson t1 "$t1" --argjson t2 "$t2" --argjson t3 "$t3" --argjson verifiedAt "$sample" '
        {revision:$sha,t0:$t0,t1:$t1,t2:$t2,t3:$t3,verifiedAt:$verifiedAt,utcT0:($t0|todateiso8601),
         firstSeconds:($t2-$t0),convergenceSeconds:($t3-$t0),withinTarget:($t3-$t0<=120)}
      ' >"$step/timing.json"
      while IFS= read -r name; do
        grep -q 'Commencing graceful shutdown' "$step/drain-$name.log" &&
          grep -q 'Graceful shutdown complete' "$step/drain-$name.log" ||
          fail "Shutdown completion missing for $name (see $step/drain-$name.log)"
      done < <(jq -r '.[].name' "$step/before.json")
      load_active || fail "k6 did not stay active through $action"
      cat "$step/timing.json"
      return
    fi
    sleep 1
  done
  fail "Rollout timed out (see $step/timeline.ndjson)"
}

assert_only_case_change() {
jq -en --slurpfile a "$step/render-before.json" --slurpfile b "$step/render-after.json" '
  def without_case_change:
    del(.deployment.spec.template.spec.containers[0].envFrom[0].configMapRef.name,
        .deployment.spec.template.spec.containers[0].resources.limits.memory)
    | .configs |= map(del(.metadata.name, .data.JAVA_TOOL_OPTIONS));
  ($a[0].deployment.spec.template.spec.containers[0].envFrom[0].configMapRef.name !=
    $b[0].deployment.spec.template.spec.containers[0].envFrom[0].configMapRef.name) and
  ($a[0]|without_case_change) == ($b[0]|without_case_change)
' >/dev/null || fail "Rendered image or unrelated deployment settings changed"
}
