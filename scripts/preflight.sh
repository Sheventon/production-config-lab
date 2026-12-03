#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"

for tool in docker kind kubectl helm git curl jq openssl shasum awk bash make python3 lsof; do
  command -v "$tool" >/dev/null || fail "Missing executable: $tool"
done
for image in "$POSTGRES_IMAGE" "$WIREMOCK_IMAGE" "$PROMETHEUS_IMAGE" "$K6_IMAGE" "$KIND_NODE_IMAGE" "$GRAFANA_IMAGE" "$KSM_IMAGE" "$ALERTMANAGER_IMAGE" "$RABBITMQ_IMAGE"; do
  [[ "$image" =~ @sha256:[a-f0-9]{64}$ ]] || fail "An infrastructure image is missing its pinned digest"
done
[[ "$(kind version)" == "kind $KIND_VERSION "* ]] || fail "Expected kind $KIND_VERSION"
[[ "$(helm version --short)" == "$HELM_VERSION"+* ]] || fail "Expected Helm $HELM_VERSION"
if [[ "${SKIP_JAVA:-0}" != 1 ]]; then
java_command=java
if [[ -n "${JAVA_HOME:-}" ]]; then
  java_command="$JAVA_HOME/bin/java"
fi
java_version=$("$java_command" -version 2>&1) || fail "Java is unavailable at $java_command"
[[ "$java_version" == *'version "25"'* || "$java_version" == *'version "25.'* ]] ||
  fail "Select Java 25 using JAVA_HOME or PATH"
fi
client_minor=$(kubectl version --client -o json | jq -er '.clientVersion | select(.major == "1") | .minor | tonumber') ||
  fail "Could not identify the kubectl client version"
node_version=${KIND_NODE_IMAGE#*:v}
node_version=${node_version#*.}
node_minor=${node_version%%.*}
(( client_minor >= node_minor - 1 && client_minor <= node_minor + 1 )) ||
  fail "kubectl must be within one minor version of the pinned kind node"
docker_info=$(docker info --format '{{.OSType}} {{.Architecture}} {{.NCPU}} {{.MemTotal}}') ||
  fail "Docker daemon unavailable"
read -r os arch cpus bytes <<<"$docker_info"
[[ "$os" == linux && "$arch" =~ ^(aarch64|arm64|amd64|x86_64)$ ]] || fail "Expected a Linux ARM64/AMD64 Docker engine"
(( cpus >= 4 && bytes >= 5368709120 )) || fail "Phase 03 needs at least 4 Docker CPUs and 5 GiB RAM"
(( bytes >= 12884901888 )) || printf 'config-lab: using the single-node baseline with %s bytes of Docker RAM\n' "$bytes"
free_kib=$(df -Pk "$ROOT" | awk 'END {print $4}')
(( free_kib >= 5242880 )) || fail "At least 5 GiB of free workspace disk is needed"
if [[ -e "$LAB_KUBECONFIG" ]]; then
  bind_lab
else
  clusters=$(kind get clusters)
  if grep -Fxq "$LAB_CLUSTER" <<<"$clusters"; then
    fail "Refusing to reuse a cluster named $LAB_CLUSTER without the dedicated kubeconfig"
  fi
fi
printf 'PASS: Docker %s, kind %s, Helm %s, preflight completed. Local access uses fixed loopback ports.\n'   "$docker_info" "$KIND_VERSION" "$HELM_VERSION"
