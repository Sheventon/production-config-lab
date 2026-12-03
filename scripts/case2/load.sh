#!/usr/bin/env bash
# Sourced by run.sh after binding the dedicated kubecontext.
case2_load_start() {
  load_lock
  local rate=${RATE:-4} duration=${DURATION:-180s} pre=${PRE_ALLOCATED_VUS:-100} max=${MAX_VUS:-128}
  [[ "$rate" =~ ^[1-8]$ && "$duration" =~ ^[1-9][0-9]{0,2}[sm]$ &&
     "$pre" =~ ^[1-9][0-9]{0,2}$ && "$max" =~ ^[1-9][0-9]{0,2}$ ]] ||
    fail "Use RATE=1–8, DURATION in seconds and VUs in 1–256"
  load_duration "$duration"
  local timeout=${REQUEST_TIMEOUT:-12s}
  [[ "$timeout" =~ ^(1[2-9]|20)s$ ]] || fail "Invalid request timeout budget"
  local seconds=$LOAD_SECONDS
  (( seconds >= 60 && seconds <= 360 && pre <= max && pre >= rate*10 && max <= 256 )) || fail "Invalid case2 load budget"
  kube -n demo get jobs -l app.kubernetes.io/component=load -o json |
    jq -e 'all(.items[]; any(.status.conditions[]?; .status=="True" and (.type=="Complete" or .type=="Failed")))' >/dev/null ||
    fail "Another case load is active"
  kube -n demo create configmap "$JOB-script" --from-file="case2-refresh.js=$ROOT/load-tests/case2-refresh.js" \
    --from-file="k6-run.sh=$ROOT/scripts/case2/k6-run.sh" >/dev/null
  jq -n --argjson rate "$rate" --argjson seconds "$seconds" --argjson pre "$pre" --argjson max "$max" --arg timeout "$timeout" \
    '{rate:$rate,durationSeconds:$seconds,preAllocatedVUs:$pre,maxVUs:$max,timeoutSeconds:($timeout|rtrimstr("s")|tonumber)}' >"$E/k6-profile.json"
  cat <<YAML | kube -n demo create -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: $JOB
  labels: {app.kubernetes.io/component: load}
spec:
  backoffLimit: 0
  activeDeadlineSeconds: $((seconds + 65))
  ttlSecondsAfterFinished: 3600
  template:
    spec:
      automountServiceAccountToken: false
      restartPolicy: Never
      containers:
        - name: k6
          image: $K6_IMAGE
          command: [/bin/sh, /scripts/k6-run.sh]
          env:
            - {name: BASE_URL, value: "http://production-config-demo.demo.svc.cluster.local:8080"}
            - {name: RATE, value: "$rate"}
            - {name: DURATION, value: "${seconds}s"}
            - {name: PRE_ALLOCATED_VUS, value: "$pre"}
            - {name: MAX_VUS, value: "$max"}
            - {name: REQUEST_TIMEOUT, value: "$timeout"}
            - {name: RUN_ID, value: "$RUN_ID"}
          resources:
            requests: {cpu: 100m, memory: 64Mi}
            limits: {cpu: "1", memory: 256Mi}
          volumeMounts:
            - {name: script, mountPath: /scripts, readOnly: true}
      volumes:
        - name: script
          configMap: {name: "$JOB-script"}
YAML
  register_load 2
  wait_until 45 "first status requests in k6" case2_load_ready
}

case2_load_ready() {
  kube -n demo logs "job/$JOB" --tail=50 2>/dev/null |
    jq -Rne '[inputs | fromjson? | select(.type=="Point" and .metric=="http_req_duration")] | length>0' >/dev/null
}

case2_load_collect() {
  wait_until 435 "k6 termination" case2_load_done
  kube -n demo logs "job/$JOB" >"$E/k6.log"
  jq -Rne '[inputs | fromjson? | .case2Summary // empty] | last' "$E/k6.log" >"$E/k6-summary.json"
  jq -Rc 'fromjson? | select(.type=="Point" and (.metric=="http_req_duration" or .metric=="dropped_iterations"))' \
    "$E/k6.log" >"$E/k6-points.ndjson"
  jq -e '.status.succeeded==1' "$E/k6-job.json" >/dev/null || fail "Case2 k6 failed"
  python3 "$ROOT/scripts/load-report.py" "$E" 2 "$E/k6.log"
  jq -n --arg pattern "/provider/status/$RUN_ID-[0-9]+" '{method:"GET",urlPathPattern:$pattern}' |
    http --fail -H 'Content-Type: application/json' --data-binary @- "$wiremock/__admin/requests/find" >"$E/k6-journal.json"
  kube -n demo get pods -l "$LABEL" -o json >"$E/traffic-pods.json"
  jq -n --slurpfile expected "$WORK/pod-list.json" --slurpfile pods "$E/traffic-pods.json" --slurpfile journal "$E/k6-journal.json" '
    [$expected[0][] as $p | $pods[0].items[]|select(.metadata.uid==$p.uid)|.status.podIP as $ip|
      {pod:$p.name,uid:$p.uid,ip:$ip,requests:([$journal[0].requests[]|select(.clientIp==$ip)]|length)}]|
      select(length==2 and all(.[];.requests>0))' >"$E/k6-pod-coverage.json" || fail 'k6 WireMock journal does not prove traffic from both expected Pods'
  if [[ -s "$E/change-timing.json" && -s "$E/changed-a-end.json" ]]; then
    python3 "$ROOT/scripts/case2/summarize.py" "$E"
  fi
  python3 "$ROOT/scripts/load-report.py" "$E" 2 "$E/k6.log"

}

case2_load_done() {
  kube -n demo get job "$JOB" -o json >"$E/k6-job.json" &&
    jq -e 'any(.status.conditions[]?; .status=="True" and (.type=="Complete" or .type=="Failed"))' \
      "$E/k6-job.json" >/dev/null
}
