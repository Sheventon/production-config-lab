#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"
[[ "${CONFIRM:-}" == config-lab ]] || fail 'Destructive teardown requires CONFIRM=config-lab; nothing changed'
if [[ ! -e "$LAB_KUBECONFIG" ]]; then
  if kind get clusters | grep -Fxq "$LAB_CLUSTER"; then fail 'Cluster exists without dedicated identity; refusing deletion'; fi
  printf 'config-lab already absent; nothing changed.\n'; exit 0
fi
bind_lab
# Deletes only the positively identified lab cluster. Host repositories/evidence remain.
python3 "$ROOT/scripts/deadline.py" 180 kind delete cluster --name "$LAB_CLUSTER" --kubeconfig "$LAB_KUBECONFIG"
[[ ! -e "$LAB_KUBECONFIG" ]] || mv "$LAB_KUBECONFIG" "$STATE/kubeconfig.deleted-$(date -u +%Y%m%d%H%M%S)"
printf 'Deleted config-lab only. Host repositories, credentials and artifacts retained.\n'
