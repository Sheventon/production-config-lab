#!/usr/bin/env bash
# Shared policy Git, HTTP probe and observation functions.
git_local() {
  git_config -C "$repo" -c user.name=config-lab -c user.email=config-lab@example.invalid \
    -c commit.gpgSign=false "$@"
}

metrics() {
  local prefix=$1 name
  for name in "$primary" "$secondary"; do
    http --fail "$(cat "$WORK/$name-$$.url")/actuator/prometheus" |
      awk '/^(demo_config_|demo_status_)/' >"$E/$prefix-$name.prom"
  done
}

probe() {
  local name=$1 label=$2 rev=$3 attempts=$4 expected=$5 low=$6 high=$7 code
  local url id="$RUN_ID-$label"
  url=$(cat "$WORK/$name-$$.url")
  printf '%s\n' "$(clock)" >"$E/$label-start.json"
  code=$(http --max-time 13 -o "$E/$label.json" -w '%{http_code}' "$url/api/demo/payment-status/$id")
  printf '%s\n' "$(clock)" >"$E/$label-end.json"
  printf '%s\n' "$code" >"$E/$label-http.txt"
  if [[ "$expected" == KNOWN ]]; then [[ "$code" == 200 ]]; else [[ "$code" == 202 ]]; fi ||
    fail "$label unexpected HTTP $code"
  jq -e --argjson rev "$rev" --argjson attempts "$attempts" --arg status "$expected" \
    --argjson low "$low" --argjson high "$high" '
      .effectiveRevision==$rev and .attempts==$attempts and .status==$status and
      .elapsedMs>=$low and .elapsedMs<=$high
    ' "$E/$label.json" >/dev/null || fail "Unexpected result from $label"
  wait_until 9 "WireMock journal for $label" journal_matches "$label" "$attempts"
  jq -n --arg name "$name" --arg label "$label" --argjson requests "$attempts" \
    '{pod:$name,probe:$label,requests:$requests}' >"$E/$label-journal.json"
}

journal_matches() {
  local count
  count=$(request_count GET "/provider/status/$RUN_ID-$1")
  [[ "$count" == "$2" ]]
}

pair_probe() {
  probe "$primary" "$1-a" "$2" "$3" "$4" "$5" "$6" &
  local first=$!
  probe "$secondary" "$1-b" "$2" "$3" "$4" "$5" "$6" &
  local second=$!
  wait "$first"
  wait "$second"
}

prepare() {
  local sha
  sha=$(config_head)
  [[ "$sha" =~ ^[a-f0-9]{40}$ ]] || fail "Config repo main missing"
  [[ "$(git -C "$repo" branch --show-current)" == main && -z "$(git -C "$repo" status --porcelain)" ]] || fail "Live config clone must be clean"
  git_config -C "$repo" fetch -q "$git_url" main:refs/remotes/origin/main
  git -C "$repo" merge --ff-only --quiet origin/main
  [[ "$(git_local rev-parse HEAD)" == "$sha" ]] || fail "Config repo moved during clone"
  local fault_code
  fault_code=$(http -o /dev/null -w '%{http_code}' "$wiremock/__admin/mappings/$FAULT")
  [[ "$fault_code" == 404 ]] || fail "WireMock case2 fault is already present"
  capture "$E/before.json"
  jq -e --arg sha "$sha" '
    all(.[]; .effectiveGitSha==$sha and .receivedGitSha==$sha and .lastPolicyError==null and .statusPolicy.maxAttempts==2 and .statusPolicy.readTimeout=="PT4S")
    and (map(.effectiveRevision)|unique|length)==1
  ' "$E/before.json" >/dev/null || fail "Expected converged baseline 4s/2 with one Git SHA"
  local revision
  revision=$(jq -er '.[0].effectiveRevision' "$E/before.json")
  server_version >"$E/config-server-before.json"
  jq -e --arg sha "$sha" --argjson rev "$revision" '.version==$sha and .revision==$rev' \
    "$E/config-server-before.json" >/dev/null
  local unauthorized monitor
  unauthorized=$(http -o /dev/null -w '%{http_code}' -X POST "$config_server/actuator/busrefresh/$APP:**")
  [[ "$unauthorized" == 401 ]] || fail "Bus Refresh must require an operator token"
  monitor=$(http -o /dev/null -w '%{http_code}' -X POST "$config_server/monitor")
  [[ "$monitor" == 404 ]] || fail "Removed monitor endpoint returned HTTP $monitor"
  jq -n --arg unauthorized "$unauthorized" --arg monitor "$monitor" \
    '{unauthorizedRefresh:$unauthorized,removedMonitor:$monitor}' >"$E/management-security.json"
  kube -n platform exec rabbitmq-0 -- rabbitmqctl list_bindings source_name destination_name |
    awk '$1 == "config-lab-bus" {print}' >"$E/rabbit-bindings.txt"
  [[ "$(wc -l <"$E/rabbit-bindings.txt" | tr -d ' ')" -ge 3 ]] || fail "Expected RabbitMQ subscriptions from both clients and server"
  pair_probe healthy "$revision" 1 KNOWN 0 1500
  metrics before
}

fault_on() {
  jq --arg id "$FAULT" '.id=$id' "$ROOT/infra/wiremock/faults/status-delay.json" |
    http --fail -H 'Content-Type: application/json' --data-binary @- "$wiremock/__admin/mappings" >/dev/null
  fault_active=true
  source "$ROOT/scripts/lib/annotations.sh"
  lab_annotate "$E" case2 fault "$(clock)" "WireMock delay 6000ms — API acknowledgement"
  local time
  time=$(http --fail --max-time 12 -o "$E/fault-direct.json" -w '%{time_total}' \
    "$wiremock/provider/status/$RUN_ID-fault-direct")
  jq -en --argjson seconds "$time" '$seconds>=5.8 and $seconds<=9' >/dev/null ||
    fail "Fault did not delay direct WireMock request by about 6000ms"
  jq -n --argjson start "$(clock)" --argjson seconds "$time" '{observedAt:$start,directSeconds:$seconds}' >"$E/fault.json"
}

stage_policy() {
  local revision=$1 timeout=$2 attempts=$3 log_level=$4 step=$5 head
  [[ -d "$repo/.git" ]] || fail "Missing prepared config checkout"
  git_local fetch -q "$git_url" main:refs/remotes/origin/main
  head=$(git_local rev-parse HEAD)
  [[ "$(git_local rev-parse origin/main)" == "$head" && -z "$(git_local status --porcelain)" ]] ||
    fail "Config repo main changed outside this run"
  sed -E -e "s/^    revision: [0-9]+$/    revision: $revision/" \
    -e "s/^    read-timeout: .*$/    read-timeout: $timeout/" \
    -e "s/^    max-attempts: [0-9]+.*$/    max-attempts: $attempts/" \
    -e "s/^    com.example.configdemo.status: [A-Z]+$/    com.example.configdemo.status: $log_level/" \
    "$repo/$CONFIG_FILE" >"$WORK/policy"
  mv "$WORK/policy" "$repo/$CONFIG_FILE"
  git_local add "$CONFIG_FILE"
  git_local diff --cached --check
  git_local commit -qm "Case 2 revision $revision ($step)"
  git_local diff "$head" HEAD >"$E/$step.diff"
}

push_policy() {
  local step=$1
  sha=$(git_local rev-parse HEAD)
  assert_lab
  git_local push "$git_url" HEAD:refs/heads/main >"$E/$step-push.log" 2>&1 ||
    fail "Config push failed; see $E/$step-push.log"
  t0=$(clock)
  jq -n --arg gitSha "$sha" --argjson t0 "$t0" '{gitSha:$gitSha,t0:$t0}' >"$E/$step-ack.json"
  annotate git_push "$t0" "$step"
}

observe() {
  local step=$1 revision=$2 expected=$3 mode=$4 old="$5" t1=null t2=null t3=null
  local deadline=$((SECONDS+30)) sample="$WORK/sample.json" epoch count
  while (( SECONDS < deadline )); do
    capture "$sample"
    epoch=$(clock)
    if [[ "$t1" == null ]] && jq -e --arg sha "$sha" 'any(.[];.receivedGitSha==$sha)' "$sample" >/dev/null; then t1=$epoch; fi
    jq -nc --argjson time "$epoch" --slurpfile pods "$sample" '{epoch:$time,pods:$pods[0]}' >>"$E/$step-timeline.ndjson"
    count=$(jq --arg sha "$sha" --argjson rev "$revision" --argjson expected "$expected" --arg mode "$mode" \
      --slurpfile old "$old" '
      [.[] | . as $pod | ($old[0][]|select(.podUid==$pod.podUid)) as $prior |
        select(.receivedGitSha==$sha and .receivedRevision==$rev) |
        select(
          if $mode=="reject" then
            .lastPolicyError == "INVALID_POLICY" and .effectiveGitSha==$prior.effectiveGitSha and
            .statusPolicy==$prior.statusPolicy and .refreshGeneration==$prior.refreshGeneration and
            .lastPolicyApply==$prior.lastPolicyApply
          else
            .lastPolicyError==null and .effectiveGitSha==$sha and .effectiveRevision==$rev and
            .statusPolicy.maxAttempts==$expected and .refreshGeneration==($prior.refreshGeneration+1)
          end)] | length
    ' "$sample")
    if [[ "$count" != 0 && "$t2" == null ]]; then t2=$epoch; fi
    if [[ "$count" == 2 ]]; then
      t3=$epoch
      cp "$sample" "$E/after-$step.json"
      jq -n --arg sha "$sha" --argjson t0 "$t0" --argjson t1 "$t1" --argjson t2 "$t2" --argjson t3 "$t3" \
        '{revision:$sha,t0:$t0,t1:$t1,t2:$t2,t3:$t3,firstSeconds:($t2-$t0),
          convergenceSeconds:($t3-$t0),withinTarget:($t3-$t0<=15)}' >"$E/$step-timing.json"
      break
    fi
    sleep 1
  done
  [[ "$t3" != null ]] || fail "$step did not converge (see $E/$step-timeline.ndjson)"
  metrics "$step"
}

refresh_policy() {
  local step=$1
  sha=$(jq -er '.gitSha' "$E/$step-ack.json")
  [[ "$(config_head)" == "$sha" ]] || fail "Remote moved after push"
  t0=$(clock)
  local code
  code=$(http --config "$OPERATOR_CURL" --fail -X POST -o "$E/$step-refresh-body.txt" \
    -w '%{http_code}' "$config_server/actuator/busrefresh/$APP:**")
  [[ "$code" == 204 || "$code" == 200 ]] || fail "Bus Refresh HTTP $code"
  jq -n --arg sha "$sha" --argjson t0 "$t0" --argjson status "$code" \
    '{gitSha:$sha,t0:$t0,httpStatus:$status,target:"production-config-demo:**"}' >"$E/$step-refresh.json"
  annotate bus_refresh "$t0" "$step"
}

verify_delivery() {
  local step=$1 since event name
  since=$(jq -r '.t0|floor|todateiso8601' "$E/$step-refresh.json")
  kube -n platform logs deploy/config-server --since-time="$since" |
    awk '/Config Server refresh eventId=/' >"$E/logs/$step-publisher.log"
  event=$(sed -n 's/.*Config Server refresh eventId=\([^ ]*\) destination=production-config-demo:\*\*$/\1/p' \
    "$E/logs/$step-publisher.log" | tail -1)
  [[ -n "$event" ]] || fail "Config Server did not publish the addressed Bus event"
  for name in "$primary" "$secondary"; do
    kube -n demo logs "pod/$name" --since-time="$since" |
      awk '/Bus refresh received|Status policy (applied|rejected)/' >"$E/logs/$step-$name.log"
    grep -Fq "Bus refresh received eventId=$event destination=production-config-demo:**" "$E/logs/$step-$name.log" ||
      fail "Missing matching Bus event on $name"
  done
  printf '%s\n' "$event" >"$E/$step-event-id.txt"
}

# Push is deliberately separate. Both clients must keep the previous policy until Refresh.
change() {
  [[ ! -e "$E/change-ack.json" ]] || fail "Change already pushed for this RUN_ID"
  capture "$E/pre-push.json"
  local base
  base=$(jq -er '.[0].effectiveRevision' "$E/pre-push.json")
  stage_policy "$((base+1))" 1s 1 INFO change
  push_policy change
  unchanged_after_push change "$E/pre-push.json"
  printf 'Git push complete. JVM policy unchanged. Next: refresh using the authorized API (E2E uses the internal refresh action); RUN_ID=%s\n' "$RUN_ID"
}

unchanged_after_push() {
  local step=$1 old=$2 tick
  for tick in 1 2 3; do
    capture "$E/$step-push-only-$tick.json"
    same_status_policy "$old" "$E/$step-push-only-$tick.json" || fail "Policy changed before explicit Bus Refresh"
    sleep 1
  done
}

refresh_change() {
  [[ -s "$E/change-ack.json" && ! -e "$E/change-refresh.json" ]] || fail "Push change once before refresh"
  local base revision inflight
  base=$(jq -er '.[0].effectiveRevision' "$E/before.json")
  revision=$((base+1))
  overlap_probes "$base" &
  inflight=$!
  wait_until 4 "both in-flight probes started" in_flight_started
  refresh_policy change
  observe change "$revision" 1 apply "$E/before.json"
  wait "$inflight"
  python3 "$ROOT/scripts/case2/overlap-check.py" "$E" "$base" "$primary" "$secondary"
  verify_delivery change
}

in_flight_started() { [[ -s "$E/in-flight-a-0-start.json" && -s "$E/in-flight-b-0-start.json" ]]; }

# Five bounded pairs cover remote Git fetch latency with real delayed GET requests.
overlap_probes() {
  local base=$1 tick pid
  local pids=()
  for tick in 0 1 2 3 4; do
    overlap_probe "$primary" "in-flight-a-$tick" "$base" &
    pids+=("$!")
    overlap_probe "$secondary" "in-flight-b-$tick" "$base" &
    pids+=("$!")
    [[ "$tick" == 4 ]] || sleep 2
  done
  for pid in "${pids[@]}"; do wait "$pid" || return 1; done
}

overlap_probe() {
  local name=$1 label=$2 base=$3 code attempts
  clock >"$E/$label-start.json"
  code=$(http --max-time 13 -o "$E/$label.json" -w '%{http_code}' \
    "$(cat "$WORK/$name-$$.url")/api/demo/payment-status/$RUN_ID-$label")
  clock >"$E/$label-end.json"
  [[ "$code" == 202 ]] || fail "Overlap probe did not return UNKNOWN"
  attempts=$(jq -er --argjson base "$base" '
    select(.status=="UNKNOWN" and ((.effectiveRevision==$base and .attempts==2 and .elapsedMs>=7400 and .elapsedMs<=12000)
      or (.effectiveRevision==($base+1) and .attempts==1 and .elapsedMs>=850 and .elapsedMs<=2500))) | .attempts
    ' "$E/$label.json") || fail "Overlap request mixed policy revisions or exceeded its HTTP bounds"
  wait_until 9 "WireMock journal for $label" journal_matches "$label" "$attempts"
}


verify_change() {
  local revision
  revision=$(jq -er '.[0].effectiveRevision' "$E/after-change.json")
  capture "$E/verified-change.json"
  jq -e --slurpfile expected "$E/after-change.json" '
    map({effectiveRevision,effectiveGitSha,refreshGeneration,statusPolicy}) ==
      ($expected[0]|map({effectiveRevision,effectiveGitSha,refreshGeneration,statusPolicy}))
  ' "$E/verified-change.json" >/dev/null
  pair_probe changed "$revision" 1 UNKNOWN 850 2500
}

commit_and_check() {
  local step=$1 revision=$2 timeout=$3 attempts=$4 level=$5 mode=$6 old=$7
  stage_policy "$revision" "$timeout" "$attempts" "$level" "$step"
  push_policy "$step"
  refresh_policy "$step"
  observe "$step" "$revision" "$attempts" "$mode" "$old"
  verify_delivery "$step"
}

rollback_policy() {
  local revision
  revision=$(jq -er '.[0].effectiveRevision+1' "$E/after-change.json")
  commit_and_check rollback "$revision" 4s 2 INFO apply "$E/after-change.json"
  pair_probe recovered "$revision" 1 KNOWN 0 1500
}

pending_refresh() {
  local revision=$1
  stage_policy "$revision" 4s 2 INFO pending
  push_policy pending
  server_version >"$E/pending-config-server.json"
  jq -e --arg sha "$sha" --argjson rev "$revision" '.version==$sha and .revision==$rev' \
    "$E/pending-config-server.json" >/dev/null
  unchanged_after_push pending "$E/after-correction.json"
  refresh_policy pending
  observe pending "$revision" 2 apply "$E/after-correction.json"
  verify_delivery pending
  # A duplicate standard Bus event must preserve generation, LKG and effective state.
  duplicate_counts >"$E/duplicates-before.json"
  http --config "$OPERATOR_CURL" --fail -X POST "$config_server/actuator/busrefresh/$APP:**" >/dev/null
  wait_until 15 "duplicate refresh counted by both clients" duplicates_received
  capture "$E/after-duplicate.json"
  same_status_policy "$E/after-pending.json" "$E/after-duplicate.json" || fail "Duplicate refresh changed effective state"
}

duplicate_counts() {
  local name count
  for name in "$primary" "$secondary"; do
    count=$(http --fail "$(cat "$WORK/$name-$$.url")/actuator/prometheus" | \
      awk '/^demo_config_duplicates_total[ {]/ {print $NF}')
    [[ -n "$count" ]] || return 1
    jq -n --arg pod "$name" --argjson count "$count" '{pod:$pod,count:$count}'
  done | jq -s 'sort_by(.pod)'
}

duplicates_received() {
  duplicate_counts >"$E/duplicates-after.json" &&
    jq -e --slurpfile old "$E/duplicates-before.json" '
      length==2 and all(.[]; . as $p | any($old[0][]; .pod==$p.pod and $p.count>.count))
    ' "$E/duplicates-after.json" >/dev/null
}

server_unavailable() {
  local revision=$1 name
  kube -n platform scale deploy/config-server --replicas=0
  server_down=true
  wait_until 45 "no ready Config Server endpoints" no_config_endpoints
  wait_until 60 "Config Server process stopped" no_config_pods
  python3 "$ROOT/scripts/case2/startup-check.py" "$ROOT" "$config_server" "$E"
  for name in "$primary" "$secondary"; do
    http --fail "$(cat "$WORK/$name-$$.url")/actuator/health/liveness" |
      jq -e 'select(.status=="UP")' >"$E/outage-liveness-$name.json"
  done
  capture "$E/outage.json"
  same_status_policy "$E/after-pending.json" "$E/outage.json" || fail "Config Server outage changed live policy"
  pair_probe outage "$revision" 1 KNOWN 0 1500
  kube -n platform scale deploy/config-server --replicas=1
  kube -n platform --request-timeout=150s rollout status deploy/config-server --timeout=140s
  server_down=false
  forward_config_server
  server_version >"$E/config-server-recovered.json"
  capture "$E/final.json"
  same_status_policy "$E/outage.json" "$E/final.json" || fail "Config Server restart unexpectedly changed business state"
}

no_config_pods() {
  kube -n platform get pods -l app=config-server -o json | jq -e '.items|length==0' >/dev/null
}

no_config_endpoints() {
  kube -n platform get endpointslices -l kubernetes.io/service-name=config-server -o json |
    jq -e 'all(.items[].endpoints[]?; .conditions.ready != true)' >/dev/null
}

provider_writes() {
  local method
  for method in POST PUT PATCH DELETE; do
    jq -n --arg method "$method" '{method:$method,urlPathPattern:"/provider/.*"}' |
      http --fail -H 'Content-Type: application/json' --data-binary @- "$wiremock/__admin/requests/count" |
      jq -e --arg method "$method" '{method:$method,count:.count}'
  done
}

e2e() {
  local base revision
  provider_writes >"$E/provider-writes-before.ndjson"
  prepare
  base=$(jq -er '.[0].effectiveRevision' "$E/before.json")
  case2_load_start
  fault_on
  change
  refresh_change
  verify_change
  fault_off
  rollback_policy
  commit_and_check invalid "$((base+3))" -1s 1 INFO reject "$E/after-rollback.json"
  pair_probe invalid-lkg "$((base+2))" 1 KNOWN 0 1500
  commit_and_check correction "$((base+4))" 4s 2 INFO apply "$E/after-invalid.json"
  revision=$((base+5))
  pending_refresh "$revision"
  server_unavailable "$revision"
  case2_load_collect
  provider_writes >"$E/provider-writes-after.ndjson"
  cmp -s "$E/provider-writes-before.ndjson" "$E/provider-writes-after.ndjson" || fail "Unexpected provider write during case2"
  jq -n --argjson revision "$revision" --slurpfile k6 "$E/k6-summary.json" --slurpfile after "$E/final.json" '
    {status:"PASS",finalRevision:$revision,pods:$after[0],
      requests:$k6[0].metrics.http_reqs.values.count,p95Ms:$k6[0].metrics.http_req_duration.values["p(95)"],
      known:$k6[0].metrics.case2_known.values.count,unknown:$k6[0].metrics.case2_unknown.values.count,
      droppedIterations:($k6[0].metrics.dropped_iterations.values.count // 0)}
  ' >"$E/verification.json"
  printf 'Case 2 passed. Evidence: %s\n' "$E"
}
