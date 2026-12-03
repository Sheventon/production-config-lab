#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"
source "$ROOT/scripts/lib/load.sh"
bind_lab

run_id=${RUN_ID:-smoke-$(date -u +%Y%m%dt%H%M%S)-$(openssl rand -hex 4)}
[[ "$run_id" =~ ^([a-z0-9]|[a-z0-9][a-z0-9-]{0,38}[a-z0-9])$ ]] || fail "RUN_ID must be a lowercase DNS label prefix (1–40 chars)"
evidence="$ROOT/artifacts/$run_id"
mkdir -p "$ROOT/artifacts"
mkdir "$evidence" || fail "Evidence path already exists: $evidence"
printf 'Verifying %s (evidence %s)\n' "$LAB_CONTEXT" "$evidence"
cleanup_verify() {
  load_unlock
  stop_forwards
  rm -f "$STATE/operator-curl-$run_id"
}
trap cleanup_verify EXIT
printf 'header = "Authorization: Bearer %s"\n' "$(cat "$STATE/credentials/operator-api")" >"$STATE/operator-curl-$run_id"
operator_http() { http --config "$STATE/operator-curl-$run_id" "$@"; }
trap 'exit 130' INT
trap 'exit 143' TERM

for repo in gitops-demo config-demo; do
  url=$(repo_url "$repo")
  github_git ls-remote --exit-code "$url" refs/heads/main >"$evidence/$repo-main.txt"
  kube -n argocd exec deploy/argocd-repo-server -- git ls-remote --exit-code "$url" refs/heads/main \
    >"$evidence/$repo-from-docker.txt"
  cmp -s "$evidence/$repo-main.txt" "$evidence/$repo-from-docker.txt" || fail "Host/runtime remote mismatch"
done
argo_head=$(cut -f 1 "$evidence/gitops-demo-main.txt")

argo_ready() {
  kube -n argocd get application production-config-demo -o json >"$evidence/argo-status.json" &&
    jq -e --arg head "$argo_head" '.status.sync.status == "Synced" and .status.health.status == "Healthy" and
      .status.sync.revision == $head' "$evidence/argo-status.json" >/dev/null
}
wait_until 210 "Argo Synced and Healthy (see $evidence/argo-status.json)" argo_ready
kube -n demo --request-timeout=180s rollout status deployment/production-config-demo --timeout=160s \
  >"$evidence/rollout.txt"
kube -n demo get deployments -o json |
  jq -e '[.items[] | {name:.metadata.name, desired:.spec.replicas, ready:.status.readyReplicas,
      image:.spec.template.spec.containers[0].image}] |
    select(length == 1 and .[0].name == "production-config-demo" and .[0].desired == 2 and .[0].ready == 2)' \
  >"$evidence/deployments.json"

pod_inventory() {
  kube -n demo get pods -l app.kubernetes.io/name=production-config-demo -o json |
    jq -e '[.items[] | {name:.metadata.name,uid:.metadata.uid,termination:.metadata.deletionTimestamp,
        ready:any(.status.conditions[]?; .type == "Ready" and .status == "True"),
        imageID:([.status.containerStatuses[]? | select(.name=="app").imageID] | first),
        restartCount:([.status.containerStatuses[]? | select(.name=="app").restartCount] | first)}]
      | sort_by(.name)
      | select(length == 2 and all(.[]; .ready and .termination == null and (.imageID // "") != "")
          and (map(.imageID) | unique | length) == 1)'
}
capture_pods() {
  pod_inventory >"$evidence/pods-before.json"
}
wait_until 90 "exactly two Ready Pods after old Pods terminate" capture_pods
pod_urls=()
while IFS=$'\t' read -r name uid; do
  forward demo "pod/$name" 8080 "$evidence/forward-$name.log"
  pod_urls+=("$FORWARD_URL")
  operator_http --fail "$FORWARD_URL/internal/demo/state" |
    jq -e --arg uid "$uid" --arg name "$name" '
      select(.podUid == $uid and .podName == $name and .maxHeapBytes > 0 and .jvmStartedAt != null
        and .configMode == "config_server" and .effectiveGitSha != null and .lastPolicyError == null
        and (.flagState == "enabled" or .flagState == "disabled") and .flag.revision > 0 and .flag.ageSeconds < 15)
    ' >"$evidence/state-$name.json"
  for probe in health/liveness health/readiness; do
    http --fail "$FORWARD_URL/actuator/$probe" | jq -e 'select(.status == "UP")' \
      >"$evidence/$name-${probe#health/}.json"
  done
  http --fail "$FORWARD_URL/actuator/prometheus" >"$evidence/metrics-$name.txt"
  grep -q '^demo_jvm_max_heap_bytes ' "$evidence/metrics-$name.txt"
  http --fail "$FORWARD_URL/api/demo/payment-status/$run_id" |
    jq -e 'select(.status == "KNOWN" and .attempts == 1)' >"$evidence/status-$name.json"
done < <(jq -r '.[] | [.name,.uid] | @tsv' "$evidence/pods-before.json")

forward platform svc/wiremock 8080 "$evidence/forward-wiremock.log"
wiremock_url=$FORWARD_URL
order_code=$(http -o "$evidence/order-create.json" -w '%{http_code}' -H 'Content-Type: application/json' --data '{"category":"BOOKS","amountMinor":100,"quantity":1}' "${pod_urls[0]}/api/orders")
[[ "$order_code" == 201 ]] || fail "Order create returned HTTP $order_code"
order_id=$(jq -er 'select(.status == "CREATED").orderId' "$evidence/order-create.json")
http --fail "${pod_urls[1]}/api/orders/$order_id" |
  jq -e --arg id "$order_id" 'select(.orderId == $id and .amountMinor == 100 and .category == "BOOKS")' >"$evidence/order-read-other-pod.json"
jq -n --arg url "/provider/status/$run_id" '{method:"GET",urlPath:$url}' |
  http --fail -H 'Content-Type: application/json' --data-binary @- "$wiremock_url/__admin/requests/count" |
  jq -e 'select(.count == 2)' >"$evidence/wiremock-status-count.json"
unauthorized=$(http -o "$evidence/unauthorized.json" -w '%{http_code}' "${pod_urls[0]}/internal/demo/state")
[[ "$unauthorized" == 401 ]] || fail "Diagnostics must require operator authentication"
for repo in gitops-demo config-demo; do
  git -C "$REPOS/$repo" remote get-url origin >"$evidence/$repo-origin.txt"
  [[ "$(cat "$evidence/$repo-origin.txt")" == "$(repo_url "$repo")" ]] || fail "Unexpected origin"
  [[ "$(git -C "$REPOS/$repo" rev-parse HEAD)" == "$(cut -f1 "$evidence/$repo-main.txt")" ]] || fail "Clone differs from live main"
done


argo_account=system:serviceaccount:argocd:argocd-application-controller
prom_account=system:serviceaccount:monitoring:prometheus
{
  kube auth can-i --as="$argo_account" -n demo patch deployments
  if kube auth can-i --as="$argo_account" -n platform patch deployments; then fail "Argo writes in platform"; fi
  kube auth can-i --as="$prom_account" -n demo list pods
  if kube auth can-i --as="$prom_account" -n demo list secrets; then fail "Prometheus can read Secrets"; fi
} >"$evidence/rbac.txt"
for ns in demo platform argocd monitoring; do
  kube -n "$ns" get svc -o json |
    jq -e 'all(.items[]; ((.spec.externalIPs // []) | length) == 0 and
      (.spec.type == "ClusterIP" or (.spec.type == "NodePort" and .metadata.labels["io.config-lab.owner"] == "local-access" and
      (.metadata.name|test("^lab-local-(production-config-demo|grafana|argocd-server|prometheus|alertmanager)$")) and
      all(.spec.ports[]; .nodePort == 30080 or .nodePort == 30300 or .nodePort == 30443 or .nodePort == 30900 or .nodePort == 30903))))' >/dev/null
done

forward monitoring svc/prometheus 9090 "$evidence/forward-prometheus.log"
prom_url=$FORWARD_URL
targets_ready() {
  http --fail "$prom_url/api/v1/targets?state=active" |
    jq -e --slurpfile pods "$evidence/pods-before.json" '
      [.data.activeTargets[] | select(.labels.job == "demo-app") |
        {pod:.labels.pod, health, scrapeUrl}] | sort_by(.pod)
      | select(length == 2 and all(.[]; .health == "up"))
      | select(map(.pod) == ($pods[0] | map(.name)))
    ' >"$evidence/prometheus-targets.json"
}
wait_until 50 "both per-Pod Prometheus targets UP" targets_ready

work_counters() {
  http --fail --get --data-urlencode 'query=sum by (pod) (http_server_requests_seconds_count{job="demo-app",uri="/api/demo/work"})'     "$prom_url/api/v1/query" | jq -e 'select(.status == "success").data.result | map({key:.metric.pod,value:(.value[1]|tonumber)}) | from_entries'
}
work_counters >"$evidence/work-count-before.json"

job="k6-$run_id"
load_lock
kube -n demo get jobs -l app.kubernetes.io/component=load -o json |
  jq -e 'all(.items[];(.status.active//0)==0)' >/dev/null || fail 'Another load is active'
smoke_rate=${SMOKE_RATE:-4}; smoke_duration=${SMOKE_DURATION_SECONDS:-8}
[[ "$smoke_rate" =~ ^[0-9]{1,2}$ && "$smoke_duration" =~ ^[0-9]{1,2}$ ]] &&
  ((smoke_rate>=4 && smoke_rate<=20 && smoke_duration>=8 && smoke_duration<=30)) || fail 'Invalid smoke budget'
jq -n --argjson rate "$smoke_rate" --argjson seconds "$smoke_duration" '{rate:$rate,durationSeconds:$seconds}' >"$evidence/k6-profile.json"
kube -n demo create configmap lab-k6-smoke --from-file="smoke.js=$ROOT/load-tests/smoke.js" \
  --dry-run=client -o yaml | kube apply -f -
cat <<YAML | kube -n demo apply -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: $job
  labels: {app.kubernetes.io/component: load}
spec:
  backoffLimit: 0
  activeDeadlineSeconds: 90
  ttlSecondsAfterFinished: 900
  template:
    spec:
      automountServiceAccountToken: false
      restartPolicy: Never
      containers:
        - name: k6
          image: $K6_IMAGE
          args: [run, /scripts/smoke.js]
          env:
            - {name: RUN_ID, value: "$run_id"}
            - {name: RATE, value: "$smoke_rate"}
            - {name: DURATION, value: "${smoke_duration}s"}
            - {name: PRE_ALLOCATED_VUS, value: "20"}
            - {name: MAX_VUS, value: "32"}
            - {name: REQUEST_TIMEOUT, value: "3s"}
            - {name: BASE_URL, value: "http://production-config-demo.demo.svc.cluster.local:8080"}
          resources:
            requests: {cpu: 50m, memory: 64Mi}
            limits: {cpu: 500m, memory: 192Mi}
          volumeMounts:
            - {name: smoke, mountPath: /scripts, readOnly: true}
      volumes:
        - name: smoke
          configMap:
            name: lab-k6-smoke
YAML

RUN_ID="$run_id" JOB="$job" register_load 0
job_finished() {
  kube -n demo get job "$job" -o json >"$evidence/k6-job.json" &&
    jq -e 'any(.status.conditions[]?; (.type == "Complete" or .type == "Failed") and .status == "True")'       "$evidence/k6-job.json" >/dev/null
}
wait_until 100 "k6 Job termination" job_finished
kube -n demo logs "job/$job" >"$evidence/k6.log"
jq -e '.status.succeeded == 1' "$evidence/k6-job.json" >/dev/null || fail "k6 smoke Job failed"
jq -R -s -e 'split("\n") | map(fromjson? | select(type == "object" and has("metrics"))) | last' \
  "$evidence/k6.log" >"$evidence/k6-summary.json"
jq -e '.metrics.http_reqs.values.count >= 20 and .metrics.http_req_failed.values.rate == 0 and
  .metrics.checks.values.rate == 1' "$evidence/k6-summary.json" >/dev/null || fail "k6 smoke thresholds failed"

both_pods_served_smoke() {
  work_counters >"$evidence/work-count-after.json" &&
    jq -e --slurpfile expected "$evidence/pods-before.json" --slurpfile base "$evidence/work-count-before.json" \
      --slurpfile k6 "$evidence/k6-summary.json" '
      . as $counts |
      [$expected[0][].name as $name | ($counts[$name] // 0) - ($base[0][$name] // 0)] as $deltas |
      all($deltas[]; . > 0) and ($deltas | add) >= $k6[0].metrics.http_reqs.values.count
    ' "$evidence/work-count-after.json" >/dev/null
}
wait_until 35 "a k6 traffic increase for each exact Pod in Prometheus" both_pods_served_smoke
pod_inventory >"$evidence/pods-after.json"
cmp -s "$evidence/pods-before.json" "$evidence/pods-after.json" || fail "A business Pod changed during the baseline smoke"
jq -n --arg runId "$run_id" --arg revision "$argo_head"   --slurpfile pods "$evidence/pods-after.json" --slurpfile k6 "$evidence/k6-summary.json"   '{result:"PASS",mode:"github-prod",runId:$runId,gitopsRevision:$revision,
    pods:$pods[0],k6Requests:$k6[0].metrics.http_reqs.values.count}' >"$evidence/verification.json"
python3 "$ROOT/scripts/load-report.py" "$evidence" 0 "$evidence/k6.log"
printf 'PASS: 2 Ready Pods, Argo Synced/Healthy, GitHub remotes, DB and WireMock, k6 traffic on both Pods.\n'
printf 'Evidence: %s\n' "$evidence"
