#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib/lab.sh"
port_healthy() {
  local protocol=$1 port=$2 path=$3
  local options=(--fail --silent --output /dev/null --connect-timeout 1 --max-time 2)
  # Argo uses its existing self-signed certificate on a trusted loopback tunnel.
  [[ "$protocol" != https ]] || options+=(--insecure)
  curl -q --noproxy '*' "${options[@]}" "$protocol://127.0.0.1:$port$path"
}
keep_forward() {
  local namespace=$1 service=$2 remote=$3 port=$4 protocol=$5 path=$6 child= failures grace
  trap - EXIT
  trap '[[ -z "$child" ]] || { kill "$child" 2>/dev/null || true; wait "$child" 2>/dev/null || true; }; exit 0' TERM INT
  # Foreground ports is intentionally long-lived; each kubectl startup is bounded.
  # Reconnect only the failed Service after a rollout/outage, preserving other UI connections.
  while :; do
    assert_lab
    kubectl --kubeconfig "$LAB_KUBECONFIG" --context "$LAB_CONTEXT" -n "$namespace" \
      port-forward --address 127.0.0.1 --pod-running-timeout=15s "svc/$service" "$port:$remote" >>"$STATE/ports/$service.log" 2>&1 &
    child=$!
    failures=0; grace=$((SECONDS+15))
    # kubectl can retain a deleted Pod tunnel until its next request. Exercise it
    # with a safe health GET so the first operator mutation does not discover it.
    while kill -0 "$child" 2>/dev/null; do
      sleep 3
      if port_healthy "$protocol" "$port" "$path"; then
        failures=0; grace=$SECONDS
      else
        failures=$((failures+1))
        if (( failures>=2 && SECONDS>=grace )); then
          kill "$child" 2>/dev/null || true
          break
        fi
      fi
    done
    wait "$child" || true
    sleep 1 & child=$!; wait "$child" || true
  done
}
# Functions are also sourced by the transport regression test.
[[ "${BASH_SOURCE[0]}" == "$0" ]] || return 0
bind_lab
command -v lsof >/dev/null || fail "Missing lsof for listener ownership checks"
lock="$STATE/ports.lock"
if ! mkdir "$lock" 2>/dev/null; then
  if [[ -f "$lock/pid" ]] && kill -0 "$(cat "$lock/pid")" 2>/dev/null; then
    printf 'Port supervisors already running (PID %s). Logs: %s/ports\n' "$(cat "$lock/pid")" "$STATE"; exit 0
  fi
  fail "Stale ports lock at $lock; inspect its PID before removing it"
fi
printf '%s\n' "$$" >"$lock/pid"
mkdir -p "$STATE/ports"
PIDS=()
cleanup_ports() {
  local pid
  for pid in "${PIDS[@]+"${PIDS[@]}"}"; do kill "$pid" 2>/dev/null || true; done
  for pid in "${PIDS[@]+"${PIDS[@]}"}"; do wait "$pid" 2>/dev/null || true; done
  rm -f "$lock/pid" "$STATE/ports.ready"; rmdir "$lock"
}
trap cleanup_ports EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
: >"$STATE/ports/supervisors.tsv"
bound_ports=" "
mode=${LAB_ACCESS_MODE:-forward}
[[ "$mode" == forward || "$mode" == nodeport ]] || fail 'Invalid access mode'
# Config Server is always loopback-forwarded: the management filter requires it.

while read -r namespace service remote port protocol path; do
  [[ "$mode" != nodeport || "$service" == config-server ]] || continue
  [[ "$port" =~ ^[1-9][0-9]{3,4}$ ]] && ((port<=65535)) || fail 'Invalid local port'
  [[ "$bound_ports" != *" $port "* ]] || fail "Duplicate local port"
  bound_ports+="$port "
  if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then fail "Local port $port is already occupied; no foreign listener was stopped"; fi
  keep_forward "$namespace" "$service" "$remote" "$port" "$protocol" "$path" &
  pid=$!; PIDS+=("$pid")
  printf '%s\t%s\t%s\t%s\t%s\n' "$pid" "$service" "$port" "$protocol" "$path" >>"$STATE/ports/supervisors.tsv"
done <<PORTS
argocd argocd-server 443 18443 https /healthz
monitoring prometheus 9090 19090 http /-/healthy
demo production-config-demo 8080 18080 http /actuator/health/liveness
platform config-server 8888 18888 http /actuator/health/liveness
monitoring grafana 3000 13000 http /api/health
monitoring alertmanager 9093 19093 http /-/healthy
PORTS
ports_ready() {
  python3 - "$STATE/ports/supervisors.tsv" <<'PY' || return 1
import socket,sys,subprocess
for line in open(sys.argv[1]):
 supervisor,_,number,_,_=line.split();port=int(number)
 try:
  listeners=subprocess.check_output(['lsof','-t','-nP',f'-iTCP:{port}','-sTCP:LISTEN'],text=True).split()
  assert any(subprocess.check_output(['ps','-p',pid,'-o','ppid='],text=True).strip()==supervisor for pid in listeners)
 except (subprocess.CalledProcessError,AssertionError):sys.exit(1)
 try:
  with socket.create_connection(('127.0.0.1',port),timeout=.2):pass
 except OSError:sys.exit(1)
PY
  while read -r _ _ port protocol path; do
    port_healthy "$protocol" "$port" "$path" || return 1
  done <"$STATE/ports/supervisors.tsv"
}
wait_until 25 'all localhost port forwards' ports_ready
if [[ "$mode" == nodeport ]]; then
  nodeports_ready() {
    port_healthy http 18080 /actuator/health/liveness && port_healthy http 13000 /api/health &&
      port_healthy https 18443 /healthz && port_healthy http 19090 /-/healthy && port_healthy http 19093 /-/healthy
  }
  wait_until 15 'loopback NodePorts' nodeports_ready
fi
printf '%s %s\n' "$$" "$mode" >"$STATE/ports.ready"
printf 'Ready: Argo https://127.0.0.1:%s, app http://127.0.0.1:%s, Config Server http://127.0.0.1:%s\n' "18443" "18080" "18888"
printf 'Grafana http://127.0.0.1:%s, Prometheus http://127.0.0.1:%s, Alertmanager http://127.0.0.1:%s\n' "13000" "19090" "19093"
wait
