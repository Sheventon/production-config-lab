#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
require_prepared
lock="$STATE/case1/load.lock"
mkdir "$lock" 2>/dev/null || fail "Another case1 load command is active"
trap 'case_cleanup; rmdir "$lock"' EXIT

case "${1:-}" in
start)
  load_lock
  rate=${RATE:-20}
  duration=${DURATION:-4m}
  pre=${PRE_ALLOCATED_VUS:-12}
  max=${MAX_VUS:-40}
  timeout=${REQUEST_TIMEOUT:-2s}
  [[ "$rate" =~ ^[1-9][0-9]?$ && "$pre" =~ ^[1-9][0-9]?$ &&
     "$max" =~ ^[1-9][0-9]?$ && "$timeout" =~ ^[1-5]s$ ]] ||
    fail "RATE and VU inputs must be integers 1–99 and REQUEST_TIMEOUT must be 1s–5s"
  (( pre <= max )) || fail "PRE_ALLOCATED_VUS must not exceed MAX_VUS"
  [[ "$duration" =~ ^([1-9][0-9]{0,2})(s|m)$ ]] || fail "DURATION must be explicit seconds or minutes"
  seconds=${BASH_REMATCH[1]}
  [[ "${BASH_REMATCH[2]}" != m ]] || seconds=$((seconds * 60))
  (( seconds >= 45 && seconds <= 360 && seconds * rate <= 10000 )) ||
    fail "Use 45–360 seconds and at most 10000 offered requests"
  profile="$EVIDENCE/k6-profile.json"
  [[ ! -e "$profile" ]] || fail "A k6 profile already exists for $RUN_ID"
  kube -n demo get jobs -l app.kubernetes.io/component=load -o json |
    jq -e 'all(.items[]; any(.status.conditions[]?; .status == "True" and (.type == "Complete" or .type == "Failed")))' >/dev/null ||
    fail "Another case load is still active"
  jq -n --argjson rate "$rate" --argjson seconds "$seconds" --argjson pre "$pre" --argjson max "$max" --arg timeout "$timeout"     '{rate:$rate,durationSeconds:$seconds,preAllocatedVUs:$pre,maxVUs:$max,requestTimeout:$timeout}' >"$profile"
  name="$JOB-script"
  kube -n demo create configmap "$name" --from-file="case1-rollout.js=$ROOT/load-tests/case1-rollout.js"     --from-file="k6-run.sh=$ROOT/scripts/case1/k6-run.sh" >/dev/null
  cat <<YAML | kube -n demo create -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: $JOB
  labels: {app.kubernetes.io/component: load}
spec:
  backoffLimit: 0
  activeDeadlineSeconds: $((seconds + 75))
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
          configMap:
            name: $name
YAML
  register_load 1
  wait_until 60 "first real k6 request" k6_ready
  load_active || fail "k6 completed before the case could start"
  printf 'k6 is sending %s requests/s (%ss). RUN_ID=%s\n' "$rate" "$seconds" "$RUN_ID"
  ;;
stop|wait)
  if [[ "$1" == stop ]] && load_active; then
    kube -n demo exec "job/$JOB" -- kill -INT 1
  fi
  wait_until 440 "k6 Job completion" wait_for_job
  kube -n demo logs "job/$JOB" >"$EVIDENCE/k6.log"
  jq -Rne '[inputs | fromjson? | .case1Summary // empty] | last' "$EVIDENCE/k6.log" >"$EVIDENCE/k6-summary.json"
  jq -Rc 'fromjson? | select(.type == "Point" and (.metric=="http_req_duration" or .metric=="dropped_iterations"))'     "$EVIDENCE/k6.log" >"$EVIDENCE/k6-points.ndjson"
  [[ -s "$EVIDENCE/change/timing.json" && -s "$EVIDENCE/rollback/timing.json" ]] ||
    fail "Load saved, but a change or rollback timing is missing"
  jq -n -L "$ROOT/scripts/case1" --slurpfile points "$EVIDENCE/k6-points.ndjson"     --slurpfile change "$EVIDENCE/change/timing.json" --slurpfile rollback "$EVIDENCE/rollback/timing.json"     --slurpfile profile "$EVIDENCE/k6-profile.json" --slurpfile summary "$EVIDENCE/k6-summary.json"     'include "load-results"; summarize' >"$EVIDENCE/load-results.json"
  jq -e '.status.succeeded == 1' "$EVIDENCE/k6-job.json" >/dev/null || fail "k6 Job failed (see k6.log and load-results.json)"
  jq -e '.pass' "$EVIDENCE/load-results.json" >/dev/null || fail "Load evidence incomplete or smoke targets missed (see load-results.json)"
  python3 "$ROOT/scripts/load-report.py" "$EVIDENCE" 1 "$EVIDENCE/k6.log"
  cat "$EVIDENCE/load-results.json"
  ;;
*) fail "Use load.sh start, wait or stop" ;;
esac
