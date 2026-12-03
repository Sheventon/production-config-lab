#!/usr/bin/env bash
# Append truthful event times to evidence; also publish native Grafana annotations when configured.
annotate() {
  local kind=$1 epoch=$2 step=$3
  local payload="$WORK/annotation-$step-$kind.json" label
  case "$kind" in git_push) label="Git push";; bus_refresh) label="Bus Refresh";; *) fail "Unknown annotation event";; esac
  jq -nc --arg event "$kind" --arg step "$step" --arg sha "$sha" --argjson epoch "$epoch" \
    '{event:$event,step:$step,gitSha:$sha,epoch:$epoch}' >>"$E/events.ndjson"
  source "$ROOT/scripts/lib/annotations.sh"
  lab_annotate "$E" case2 "$kind" "$epoch" "Case 2 $step — $label"
  if [[ "$step" == rollback && "$kind" == bus_refresh ]]; then lab_annotate "$E" case2 rollback "$epoch" "Case 2 rollback — Bus Refresh requested"; fi
}
