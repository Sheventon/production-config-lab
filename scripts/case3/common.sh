#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lab.sh"
source "$ROOT/scripts/lib/load.sh"
[[ "${RUN_ID:-}" =~ ^([a-z0-9]|[a-z0-9][a-z0-9-]{0,38}[a-z0-9])$ ]] || fail 'Set a fresh lowercase RUN_ID (1..40 chars)'
E="$ROOT/artifacts/$RUN_ID/case3"
WORK="$STATE/case3/$RUN_ID"
JOB="k6-case3-$RUN_ID"
APP=production-config-demo
LABEL="app.kubernetes.io/name=$APP"
clock() { jq -n now; }
open_lab() {
  bind_lab
  mkdir -p "$E/logs" "$WORK"
  OPERATOR_CURL="$WORK/operator-curl-$$"
  printf 'header = "Authorization: Bearer %s"\n' "$(cat "$STATE/credentials/operator-api")" >"$OPERATOR_CURL"
  kube -n demo get pods -l "$LABEL" -o json | jq -e '[.items[]|select(.metadata.deletionTimestamp==null)|
    {name:.metadata.name,uid:.metadata.uid,imageID:.status.containerStatuses[0].imageID,
     ready:any(.status.conditions[]?;.type=="Ready" and .status=="True")}]|sort_by(.name)|
    select(length==2 and all(.[];.ready) and (map(.imageID)|unique|length)==1)' >"$WORK/pods-$$.json"
  mv "$WORK/pods-$$.json" "$WORK/pods.json"
  while read -r name; do
    forward demo "pod/$name" 8080 "$E/logs/forward-$name.log"
    printf '%s\n' "$FORWARD_URL" >"$WORK/$name-$$.url"
  done < <(jq -r '.[].name' "$WORK/pods.json")
  forward demo svc/production-config-demo 8080 "$E/logs/forward-service.log"
  service=$FORWARD_URL
  forward monitoring svc/prometheus 9090 "$E/logs/forward-prometheus.log"
  prometheus=$FORWARD_URL
}
cleanup() {
  load_unlock
  stop_forwards; [[ -z "${OPERATOR_CURL:-}" ]] || rm -f "$OPERATOR_CURL"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

capture() {
  local into=$1 name image
  kube -n demo get pods -l "$LABEL" -o json | jq -e --slurpfile expected "$WORK/pods.json" '
    [.items[]|select(.metadata.deletionTimestamp==null and any(.status.conditions[]?;.type=="Ready" and .status=="True"))|.metadata.uid]|sort
    == ($expected[0]|map(.uid)|sort)' >/dev/null || fail 'Business Pod replaced or unavailable'
  : >"$WORK/state-$$.ndjson"
  while IFS=$'\t' read -r name image; do
    http --fail --config "$OPERATOR_CURL" "$(cat "$WORK/$name-$$.url")/internal/demo/state" |
      jq -c --arg image "$image" '.+{imageID:$image}' >>"$WORK/state-$$.ndjson"
  done < <(jq -r '.[]|[.name,.imageID]|@tsv' "$WORK/pods.json")
  jq -s 'sort_by(.podName)' "$WORK/state-$$.ndjson" >"$into"
  if [[ -s "$E/before.json" && "$into" != "$E/before.json" ]]; then
    jq -e --slurpfile before "$E/before.json" '
      def invariant:map({podUid,jvmStartedAt,imageID,refreshGeneration,effectiveRevision,lastPolicyApply});
      invariant==($before[0]|invariant)' "$into" >/dev/null || fail 'Unexpected JVM restart, image or Spring refresh'
  fi
}

flag_put() {
  local enabled=$1 label=$2 begin ack
  [[ "$enabled" == true || "$enabled" == false ]] || fail 'Flag must be true or false'
  begin=$(clock)
  printf '{"enabled":%s}\n' "$enabled" | http --fail --config "$OPERATOR_CURL" -H 'Content-Type: application/json' \
    -X PUT --data-binary @- "$service/internal/admin/flags/report-generation-enabled" >"$E/$label-flag.json"
  ack=$(clock)
  source "$ROOT/scripts/lib/annotations.sh"
  local event=flag_off
  [[ "$enabled" == false ]] || event=flag_on
  lab_annotate "$E" case3 "$event" "$ack" "Case 3 $label — flag $enabled, API acknowledgement"
  if [[ "$label" == rollback ]]; then lab_annotate "$E" case3 rollback "$ack" "Case 3 rollback"; fi
  jq -n --argjson begin "$begin" --argjson t0 "$ack" --slurpfile flag "$E/$label-flag.json" \
    '{requestStarted:$begin,t0:$t0,flag:$flag[0]}' >"$E/$label-ack.json"
}

converged() {
  local enabled=$1 revision=$2
  capture "$WORK/convergence.json"
  jq -e --argjson enabled "$enabled" --argjson revision "$revision" '
    length==2 and all(.[];.flag.desiredEnabled==$enabled and .flag.effectiveEnabled==$enabled and
      .flag.revision==$revision and .flag.ageSeconds!=null and .flag.ageSeconds<15 and
      .flag.reason==(if $enabled then "enabled" else "disabled" end))' "$WORK/convergence.json" >/dev/null
}

verify_flag() {
  local enabled=$1 label=$2 revision t0 t2=null t3=null t4=null epoch
  revision=$(jq -er .revision "$E/$label-flag.json")
  t0=$(jq -er .t0 "$E/$label-ack.json")
  local deadline=$((SECONDS+25))
  while (( SECONDS<deadline )); do
    capture "$WORK/observe.json"
    epoch=$(clock)
    jq -nc --argjson epoch "$epoch" --slurpfile pods "$WORK/observe.json" '{epoch:$epoch,pods:$pods[0]}' >>"$E/$label-timeline.ndjson"
    if [[ "$t2" == null ]] && jq -e --argjson enabled "$enabled" --argjson rev "$revision" \
      'any(.[];.flag.effectiveEnabled==$enabled and .flag.revision==$rev)' "$WORK/observe.json" >/dev/null; then t2=$epoch; fi
    if converged "$enabled" "$revision"; then
      t3=$(clock)
      [[ "$t2" != null ]] || t2=$t3
      jq -nc --argjson epoch "$t3" --slurpfile pods "$WORK/convergence.json" '{epoch:$epoch,pods:$pods[0]}' >>"$E/$label-timeline.ndjson"
      break
    fi
    sleep 1
  done
  [[ "$t3" != null ]] || fail 'Flag did not converge on both JVMs'
  cp "$WORK/convergence.json" "$E/$label-converged.json"
  if [[ "$enabled" == false ]]; then
    wait_until 15 'admitted report batches drained' drained
    t4=$(clock)
    capture "$E/$label-drained.json"
    database "$E/database-$label-drained.json"
    local initial="$E/$label-drained.json" i
    for i in 1 2 3 4; do
      sleep 2
      capture "$E/$label-stable-$i.json"
      jq -e --slurpfile before "$initial" '
        map({podUid,started:.reportJob.started,rows:.reportJob.rowsProcessed,inFlight:.reportJob.inFlight}) ==
        ($before[0]|map({podUid,started:.reportJob.started,rows:.reportJob.rowsProcessed,inFlight:.reportJob.inFlight}))' \
        "$E/$label-stable-$i.json" >/dev/null || fail 'Batch started after OFF convergence and drain'
    done
  elif [[ "${3:-true}" == true ]]; then
    capture "$E/$label-progress-before.json"
    wait_until 20 'actual committed report rows from both JVMs' progressed "$E/$label-progress-before.json"
    capture "$E/$label-progress-after.json"
  fi
  jq -n --argjson t0 "$t0" --argjson t2 "$t2" --argjson t3 "$t3" --argjson t4 "$t4" --slurpfile ack "$E/$label-ack.json" \
    '{t0Meaning:($ack[0].t0Meaning // "operator API acknowledgement"),observationBased:true,t0:$t0,t2:$t2,t3:$t3,t4:$t4,convergenceSeconds:($t3-$t0),drainSeconds:(if $t4==null then null else $t4-$t0 end)}' >"$E/$label-timing.json"
}

drained() { capture "$WORK/drain.json"; jq -e 'all(.[];.reportJob.inFlight==0)' "$WORK/drain.json" >/dev/null; }
progressed() {
  capture "$WORK/progress.json"
  jq -e --slurpfile before "$1" '. as $pods|all(.[];. as $p|any($before[0][];
    .podUid==$p.podUid and $p.reportJob.rowsProcessed>.reportJob.rowsProcessed))' "$WORK/progress.json" >/dev/null
}

database() {
  kube -n platform exec -i postgres-0 -- psql -X -U configlab -d configlab -At -v ON_ERROR_STOP=1 \
    <"$ROOT/scripts/case3/reconcile.sql" |
    sed '/^SET$/d' >"$1"
  jq -e '.driftGroups==0 and .orders==(.processed+.pending)' "$1" >/dev/null || fail 'SQL reconciliation failed'
}
