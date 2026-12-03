#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
[[ -s "$E/before.json" ]] || fail 'Run case3-prepare first'
event=${EVENT:-disable}
case "$event" in disable) enabled=false; label=off;; enable) enabled=true; label=on;; *) fail 'Use EVENT=disable|enable';; esac
open_lab
marker="$WORK/manual-$event-marker.json"
case "${1:-}" in
 observe)
  mkdir "$WORK/observer.lock" || fail 'Another flag observer is active'
  trap 'cleanup; rm -f "$WORK/observer-ready"; rmdir "$WORK/observer.lock"' EXIT
  [[ ! -e "$marker" ]] || fail 'Marker already exists; use a fresh RUN_ID'
  capture "$E/manual-$event-before.json"
  printf '%s\n' "$event" >"$WORK/observer-ready"
  printf 'Observer ready; authorized PUT enabled=%s, then make mark CASE=3 EVENT=%s.\n' "$enabled" "$event"
  deadline=$((SECONDS+120))
  while [[ ! -s "$marker" ]]; do
    capture "$WORK/manual-$$.json"
    jq -nc --argjson epoch "$(clock)" --slurpfile pods "$WORK/manual-$$.json" '{epoch:$epoch,pods:$pods[0]}' >>"$E/manual-$event-timeline.ndjson"
    ((SECONDS<deadline)) || fail 'Manual flag marker timeout'
    sleep 1
  done
  verify_flag "$enabled" "$label"
  python3 - "$E" "$event" "$label" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1]);event,label=sys.argv[2:];rev=json.loads((p/f'{label}-flag.json').read_text())['revision']
samples=[json.loads(x) for x in (p/f'manual-{event}-timeline.ndjson').read_text().splitlines()]
samples += [json.loads(x) for x in (p/f'{label}-timeline.ndjson').read_text().splitlines()]
samples.sort(key=lambda x:x['epoch'])
matching=lambda s:s['flag']['revision']==rev and s['flag']['effectiveEnabled']==(event=='enable')
first=next((x['epoch'] for x in samples if any(matching(s) for s in x['pods'])),None)
all_at=next((x['epoch'] for x in samples if len(x['pods'])==2 and all(matching(s) for s in x['pods'])),None)
assert first is not None and all_at is not None
path=p/f'{label}-timing.json';t=json.loads(path.read_text());t.update(t2=first,t3=all_at,convergenceSeconds=None,markerToAllSeconds=all_at-t['t0'],markerLagSeconds=None,ackLatencyStatus='NOT RUN',uncertainty='T0 is operator marker after PUT acknowledgement; actual ack not captured by marker. Earliest effective observations may precede it.');path.write_text(json.dumps(t,indent=2))
PY
  ;;
 mark)
  [[ -s "$WORK/observer-ready" && "$(cat "$WORK/observer-ready")" == "$event" && ! -e "$marker" ]] || fail 'Start matching observer before manual PUT'
  capture "$WORK/manual-mark-$$.json"
  http --fail --config "$OPERATOR_CURL" "$service/internal/admin/flags/report-generation-enabled" >"$E/$label-flag.json"
  jq -e --argjson enabled "$enabled" '.enabled==$enabled' "$E/$label-flag.json" >/dev/null || fail 'Authoritative flag does not match marker'
  t0=$(clock)
  jq -n --argjson t0 "$t0" '{t0:$t0,t0Meaning:"operator marker after manual PUT acknowledgement",markerLagSeconds:null}' >"$E/$label-ack.json"
  source "$ROOT/scripts/lib/annotations.sh"
  lab_annotate "$E" case3 "flag_$label" "$t0" "Manual flag $enabled marker; acknowledgement lag unknown"
  cp "$E/$label-ack.json" "$marker.tmp"; mv "$marker.tmp" "$marker"
  ;;
 *) fail 'Use observe/mark';;
esac
