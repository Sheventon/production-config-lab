#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"
bind_lab
[[ "${RUN_ID:-}" =~ ^[a-z0-9-]{1,30}$ ]] || fail 'Set RUN_ID (1..30 lowercase characters)'
mkdir "$STATE/reset.lock" || fail 'Another reset is active'
trap 'rmdir "$STATE/reset.lock"' EXIT
stamp="$(date -u +%Y%m%d%H%M%S)-$$"
R="$ROOT/artifacts/$RUN_ID/reset/$stamp"; mkdir -p "$R"
E="$R"
kube -n platform get pvc -o json >"$E/pvc-before.json"
# Keep the order count stable while checking that reset preserves data.
bash "$ROOT/scripts/demo-orders.sh" pause
# Don't seed orders here. Record every recovery attempt separately.
if ! env -u RUN_ID "$ROOT/scripts/load.sh" stop >"$E/load-stop.log" 2>&1; then
  kube -n demo get jobs -l app.kubernetes.io/component=load -o json |
    jq -e 'all(.items[];(.status.active//0)==0)' >/dev/null || fail 'Load still active; reset aborted'
  printf 'Previous load verification failed; its logs retained, continuing baseline recovery.\n' >>"$E/load-stop.log"
fi
kube -n demo get jobs -l app.kubernetes.io/component=load -o json |
  jq -e 'all(.items[];(.status.active//0)==0)' >/dev/null || fail "Another load is active; baseline unchanged"
kube -n platform exec postgres-0 -- psql -X -U configlab -d configlab -At -v ON_ERROR_STOP=1 -c "SET statement_timeout='8s'; SELECT count(*) FROM orders;" |
  sed '/^SET$/d' >"$R/order-count-before.json"
child="rst-$stamp"
RUN_ID="$child" "$ROOT/scripts/case1/rollout.sh" prepare >"$E/heap.log" 2>&1
RUN_ID="$child" "$ROOT/scripts/reset-policy.sh" >"$E/policy.log" 2>&1
export RUN_ID="$child"
source "$ROOT/scripts/case3/common.sh"
trap 'cleanup; rmdir "$STATE/reset.lock"' EXIT
open_lab
capture "$E/before.json"
capture "$R/reset-before-flag.json"
flag_put true reset
wait_until 20 'both flags ON and fresh' converged true "$(jq -er .revision "$E/reset-flag.json")"
capture "$R/final.json"
kube -n demo get deployment "$APP" -o json >"$R/deployment.json"
cm=$(jq -er '.spec.template.spec.containers[0].envFrom[0].configMapRef.name' "$R/deployment.json")
kube -n demo get configmap "$cm" -o json >"$R/startup.json"
jq -e '.data.SPRING_PROFILES_ACTIVE=="prod" and .data.JAVA_TOOL_OPTIONS=="-Xmx256m"' "$R/startup.json" >/dev/null || fail 'Reset did not restore prod heap startup'
jq -e '.spec.replicas==2 and .spec.template.spec.containers[0].resources.limits.memory=="512Mi"' "$R/deployment.json" >/dev/null || fail 'Reset limits/replicas differ from baseline'
database "$R/database-final.json"
jq -e --slurpfile before "$R/order-count-before.json" ' .orders==$before[0]' "$R/database-final.json" >/dev/null || fail "Order count changed during reset"
kube -n platform get pvc -o json >"$R/pvc-after.json"
jq -n --slurpfile before "$R/pvc-before.json" --slurpfile after "$R/pvc-after.json" \
  '([$before[0].items[].metadata.uid]|sort)==([$after[0].items[].metadata.uid]|sort)' | jq -e . >/dev/null
jq -n --arg child "$child" --slurpfile db "$R/database-final.json" --slurpfile state "$R/final.json" \
  '{status:"PASS",childRunId:$child,dataRetained:true,noSeed:true,database:$db[0],pods:$state[0]}' >"$R/verification.json"
printf 'Reset PASS; evidence: %s\n' "$R"
cleanup
rmdir "$STATE/reset.lock"
trap - EXIT
