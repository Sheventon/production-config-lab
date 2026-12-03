#!/usr/bin/env bash
# Sourced by the phase 03 commands.
set -euo pipefail
umask 077
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
STATE="$ROOT/.lab/config-lab"
REPOS="$ROOT/.lab/repos"
export PATH="$ROOT/.lab/phase-03/bin:$PATH"
LAB_CONTEXT=kind-config-lab
LAB_CLUSTER=config-lab
LAB_KUBECONFIG="$STATE/kubeconfig"
GITOPS_REPO=https://github.com/Sheventon/production-config-gitops.git
CONFIG_REPO=https://github.com/Sheventon/production-config-properties.git
# shellcheck source=../../versions.env
source "$ROOT/versions.env"

fail() {
  printf 'config-lab: %s\n' "$*" >&2
  exit 1
}

kube_fingerprint() {
  jq -ce --arg context "$LAB_CONTEXT" '
    . as $doc |
    select(.["current-context"] == $context) |
    (.contexts[] | select(.name == $context).context.cluster) as $cluster |
    $doc.clusters[] | select(.name == $cluster) |
    .cluster | select(.server | test("^https://127\\.0\\.0\\.1:[0-9]+$")) |
    [.server, .["certificate-authority-data"]] | select(.[1] != null)
  '
}

assert_lab() {
  [[ -s "$LAB_KUBECONFIG" && ! -L "$LAB_KUBECONFIG" ]] || fail "Missing dedicated kubeconfig at $LAB_KUBECONFIG"
  local actual
  actual=$(kubectl --kubeconfig "$LAB_KUBECONFIG" config view --raw -o json | kube_fingerprint) ||
    fail "Invalid dedicated context $LAB_CONTEXT"
  [[ "$actual" == "${LAB_FINGERPRINT:-}" ]] || fail "Kubeconfig identity changed during the operation"
}

bind_lab() {
  [[ -s "$LAB_KUBECONFIG" && ! -L "$LAB_KUBECONFIG" ]] || fail "Run make bootstrap to create the dedicated lab"
  local generated
  generated=$(kind get kubeconfig --name "$LAB_CLUSTER") || fail "Cannot read kubeconfig from kind cluster $LAB_CLUSTER"
  LAB_FINGERPRINT=$(printf '%s\n' "$generated" |
    kubectl --kubeconfig /dev/stdin config view --raw -o json | kube_fingerprint) ||
    fail "The kind cluster does not have the expected loopback endpoint"
  assert_lab
}

kube() {
  assert_lab
  kubectl --kubeconfig "$LAB_KUBECONFIG" --context "$LAB_CONTEXT" --request-timeout=30s "$@"
}

lab_helm() {
  assert_lab
  helm --kubeconfig "$LAB_KUBECONFIG" --kube-context "$LAB_CONTEXT" "$@"
}

wait_until() {
  local seconds=$1 description=$2
  shift 2
  local deadline=$((SECONDS + seconds))
  until "$@"; do
    (( SECONDS < deadline )) || fail "Timed out waiting for $description"
    sleep 1
  done
}

FORWARD_PIDS=()
stop_forwards() {
  local pid
  for pid in "${FORWARD_PIDS[@]+"${FORWARD_PIDS[@]}"}"; do
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
}

forward() {
  local namespace=$1 target=$2 remote=$3 log=$4 port=${5:-}
  assert_lab
  kubectl --kubeconfig "$LAB_KUBECONFIG" --context "$LAB_CONTEXT" -n "$namespace" \
    port-forward --address 127.0.0.1 "$target" "$port:$remote" >"$log" 2>&1 &
  local pid=$! deadline=$((SECONDS + 20))
  FORWARD_PIDS+=("$pid")
  local bound
  while :; do
    bound=$(sed -n 's/^Forwarding from 127\.0\.0\.1:\([0-9]*\) -> .*/\1/p' "$log")
    if [[ -n "$bound" ]]; then
      FORWARD_URL="http://127.0.0.1:$bound"
      return
    fi
    kill -0 "$pid" 2>/dev/null || fail "Port-forward failed for $namespace/$target (see $log)"
    (( SECONDS < deadline )) || fail "Port-forward timed out for $namespace/$target (see $log)"
    sleep 1
  done
}

http() {
  curl -q --noproxy '*' --silent --show-error --connect-timeout 3 --max-time 20 "$@"
}

secret_file() {
  local namespace=$1 name=$2 file=$3 exists
  mkdir -p "$(dirname "$file")"
  exists=$(kube -n "$namespace" get secret "$name" --ignore-not-found -o name)
  if [[ -z "$exists" ]]; then
    printf '%s' "$(openssl rand -hex 24)" >"$file"
    kube -n "$namespace" create secret generic "$name" --from-file="password=$file" >/dev/null
  else
    kube -n "$namespace" get secret "$name" -o json | jq -jer '.data.password | @base64d' >"$file"
  fi
  [[ -s "$file" ]] || fail "Empty Secret password for $namespace/$name"
}

# Token files stay on the host. Public runtime readers receive no write credentials.
github_git() {
  local token="$STATE/credentials/github-token"
  if [[ -s "$token" ]]; then
    GIT_TERMINAL_PROMPT=0 GIT_ASKPASS="$ROOT/scripts/lib/git-askpass.sh" \
      LAB_GIT_USER=x-access-token LAB_GIT_PASSWORD_FILE="$token" \
      python3 "$ROOT/scripts/deadline.py" 90 git -c credential.helper= -c core.hooksPath=/dev/null -c http.followRedirects=false \
        -c http.lowSpeedLimit=1 -c http.lowSpeedTime=15 "$@"
  else
    GIT_TERMINAL_PROMPT=0 python3 "$ROOT/scripts/deadline.py" 90 git -c core.hooksPath=/dev/null -c http.followRedirects=false \
      -c http.lowSpeedLimit=1 -c http.lowSpeedTime=15 "$@"
  fi
}

repo_url() {
  case "$1" in
    gitops-demo) printf '%s\n' "$GITOPS_REPO";;
    config-demo) printf '%s\n' "$CONFIG_REPO";;
    *) fail "Unknown lab repository";;
  esac
}
