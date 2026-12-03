#!/usr/bin/env bash
# Sourced by run.sh after binding the dedicated kubecontext.
case3_load_start() {
  load_lock
  local rate=${RATE:-80} duration=${DURATION:-180s} pre=${PRE_ALLOCATED_VUS:-64} max=${MAX_VUS:-128}
  [[ "$rate" =~ ^[0-9]{1,3}$ && "$duration" =~ ^[1-9][0-9]{0,2}[sm]$ && "$pre" =~ ^[0-9]{1,3}$ && "$max" =~ ^[0-9]{1,3}$ ]] || fail "Invalid load parameters"
  load_duration "$duration"
  local timeout=${REQUEST_TIMEOUT:-6s}
  [[ "$timeout" =~ ^([6-9]|10)s$ ]] || fail "Invalid request timeout budget"
  local seconds=$LOAD_SECONDS
  (( rate>=1 && rate<=400 && seconds>=60 && seconds<=600 && pre>=1 && pre<=max && max<=256 && rate*seconds<=30000 )) || fail "Invalid case3 load budget"
  kube -n demo get jobs -l app.kubernetes.io/component=load -o json |
    jq -e 'all(.items[]; any(.status.conditions[]?; .status=="True" and (.type=="Complete" or .type=="Failed")))' >/dev/null ||
    fail "Another case load is active"
  kube -n demo create configmap "$JOB-script" --from-file="case3-orders.js=$ROOT/load-tests/case3-orders.js" \
    --from-file="k6-run.sh=$ROOT/scripts/case3/k6-run.sh" >/dev/null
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
  register_load 3
  wait_until 45 "first status requests in k6" case3_load_ready
}

case3_load_ready() {
  kube -n demo logs "job/$JOB" --tail=50 2>/dev/null |
    jq -Rne '[inputs | fromjson? | select(.type=="Point" and .metric=="http_req_duration")] | length>0' >/dev/null
}

case3_load_collect() {
  wait_until 660 "k6 termination" case3_load_done
  kube -n demo logs "job/$JOB" >"$E/k6.log"
  jq -Rne '[inputs | fromjson? | .case3Summary // empty] | last' "$E/k6.log" >"$E/k6-summary.json"
  jq -Rc 'fromjson? | select(.type=="Point" and (.metric=="http_req_duration" or .metric=="dropped_iterations"))' \
    "$E/k6.log" >"$E/k6-points.ndjson"
  jq -e '.status.succeeded==1' "$E/k6-job.json" >/dev/null || fail "Case3 k6 failed"
  python3 "$ROOT/scripts/load-report.py" "$E" 3 "$E/k6.log"
}

case3_load_done() {
  kube -n demo get job "$JOB" -o json >"$E/k6-job.json" &&
    jq -e 'any(.status.conditions[]?; .status=="True" and (.type=="Complete" or .type=="Failed"))' \
      "$E/k6-job.json" >/dev/null
}
